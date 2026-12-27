import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import '../models/calc_history_model.dart';
import '../models/calendar_event_model.dart';
import '../models/counter_model.dart';
import '../models/task_model.dart';
import '../theme/stationery_theme.dart';
import 'security_service.dart';
import 'storage_service.dart';

/// Quick header-only inspection metadata for a `.tooler` / `.tlrbak` envelope.
class BackupEnvelopeInfo {
  final bool isValid;
  final String formatLabel;
  final String cipherLabel;
  final int iterations;
  final int byteLength;
  final String? error;

  const BackupEnvelopeInfo({
    required this.isValid,
    this.formatLabel = '',
    this.cipherLabel = '',
    this.iterations = 0,
    this.byteLength = 0,
    this.error,
  });
}

/// Decrypted & validated backup summary returned before writing to storage.
class BackupPreview {
  final String format;
  final int schemaVersion;
  final int taskCount;
  final int calendarEventCount;
  final int counterCount;
  final int calcHistoryCount;
  final int alarmCount;
  final int worldClockCount;
  final int nfcItemCount;
  final int irRemoteCount;
  final bool hasPreferences;
  final DateTime createdAt;

  const BackupPreview({
    required this.format,
    required this.schemaVersion,
    required this.taskCount,
    required this.calendarEventCount,
    required this.counterCount,
    required this.calcHistoryCount,
    required this.alarmCount,
    required this.worldClockCount,
    required this.nfcItemCount,
    required this.irRemoteCount,
    required this.hasPreferences,
    required this.createdAt,
  });

  int get totalItems =>
      taskCount +
      calendarEventCount +
      counterCount +
      calcHistoryCount +
      alarmCount +
      worldClockCount +
      nfcItemCount +
      irRemoteCount;
}

/// Summary returned after creating or restoring an encrypted Tooler backup.
class BackupSummary {
  final int taskCount;
  final int calendarEventCount;
  final int counterCount;
  final int calcHistoryCount;
  final int alarmCount;
  final int worldClockCount;
  final int nfcItemCount;
  final int irRemoteCount;
  final DateTime createdAt;
  final String? filePath;

  const BackupSummary({
    required this.taskCount,
    required this.calendarEventCount,
    required this.counterCount,
    required this.calcHistoryCount,
    required this.alarmCount,
    required this.worldClockCount,
    this.nfcItemCount = 0,
    this.irRemoteCount = 0,
    required this.createdAt,
    this.filePath,
  });

  int get totalItems =>
      taskCount +
      calendarEventCount +
      counterCount +
      calcHistoryCount +
      alarmCount +
      worldClockCount +
      nfcItemCount +
      irRemoteCount;
}

class BackupException implements Exception {
  final String message;
  const BackupException(this.message);
  @override
  String toString() => message;
}

/// ---------------------------------------------------------------------------
/// LOCAL-FIRST ENCRYPTED BACKUP & RESTORE SERVICE (.tooler / .tlrbak)
/// ---------------------------------------------------------------------------
/// Primary format (V2 `.tooler`):
/// - FIPS 197 AES-256 + NIST SP 800-38D GCM (96-bit nonce, 128-bit auth tag)
/// - RFC 8018 PBKDF2-HMAC-SHA256 (derives 32B AES-256 key)
/// - Authenticated AAD binds format tag + version + salt
///
/// Backward-compatible legacy format (V1 `.tlrbak`):
/// - RFC 8439 ChaCha20 + RFC 2104 HMAC-SHA256 Encrypt-then-MAC
/// - Preserves full decryption compatibility with older backups & test vectors
/// ---------------------------------------------------------------------------
class BackupService {
  static const String formatTagV1 = 'TOOLER-BACKUP-V1';
  static const String formatTagV2 = 'TOOLER-BACKUP-V2';
  static const String formatTag = formatTagV2;
  static const String fileExtension = '.tooler';
  static const int _versionByteV1 = 0x01;
  static const int defaultIterations = 25000;
  static const int _saltLen = 16;
  static const int _nonceLen = 12;

  final StorageService _storage;
  BackupService({StorageService? storage}) : _storage = storage ?? StorageService();

  static String suggestedFileName() {
    final stamp = DateTime.now()
        .toUtc()
        .toIso8601String()
        .replaceAll(':', '-')
        .split('.')
        .first;
    return 'tooler_backup_$stamp$fileExtension';
  }

  /// Scores passphrase strength from 0 (too short) to 4 (very strong).
  static ({int score, String label}) scorePassphrase(String passphrase) {
    final p = passphrase.trim();
    if (p.length < 4) return (score: 0, label: 'Too short');
    int score = 1;
    if (p.length >= 8) score++;
    final hasMixedCase =
        RegExp(r'[a-z]').hasMatch(p) && RegExp(r'[A-Z]').hasMatch(p);
    final hasDigit = RegExp(r'\d').hasMatch(p);
    final hasSymbol = RegExp(r'[^a-zA-Z0-9\s]').hasMatch(p);
    if ((hasMixedCase && hasDigit) || (p.length >= 12 && (hasDigit || hasSymbol))) {
      score++;
    }
    if (p.length >= 12 && hasMixedCase && hasDigit && hasSymbol) {
      score++;
    } else if (p.length >= 16 && (hasMixedCase || hasDigit || hasSymbol)) {
      score++;
    }
    final clamped = score.clamp(1, 4);
    const labels = ['Too short', 'Weak', 'Fair', 'Strong', 'Very strong'];
    return (score: clamped, label: labels[clamped]);
  }

  /// Inspects a `.tooler` / `.tlrbak` JSON envelope header without decrypting.
  static BackupEnvelopeInfo inspectEnvelope(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return const BackupEnvelopeInfo(
        isValid: false,
        error: 'Empty backup content.',
      );
    }
    final byteLen = utf8.encode(trimmed).length;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is! Map) {
        return BackupEnvelopeInfo(
          isValid: false,
          byteLength: byteLen,
          error: 'Backup file is not a valid JSON object.',
        );
      }
      final fmt = decoded['format']?.toString() ?? '';
      final iterations = (decoded['iterations'] as num?)?.toInt() ?? 0;
      if (fmt == formatTagV2) {
        final hasFields = decoded['salt'] is String &&
            decoded['nonce'] is String &&
            decoded['ciphertext'] is String &&
            decoded['tag'] is String &&
            iterations >= 1 &&
            iterations <= 500000;
        if (!hasFields) {
          return BackupEnvelopeInfo(
            isValid: false,
            byteLength: byteLen,
            error: 'Missing or invalid V2 backup header fields.',
          );
        }
        return BackupEnvelopeInfo(
          isValid: true,
          formatLabel: 'V2 (.tooler)',
          cipherLabel: 'AES-256-GCM',
          iterations: iterations,
          byteLength: byteLen,
        );
      }
      if (fmt == formatTagV1) {
        final hasFields = decoded['salt'] is String &&
            decoded['nonce'] is String &&
            decoded['ciphertext'] is String &&
            decoded['mac'] is String &&
            iterations >= 1 &&
            iterations <= 500000;
        if (!hasFields) {
          return BackupEnvelopeInfo(
            isValid: false,
            byteLength: byteLen,
            error: 'Missing or invalid V1 backup header fields.',
          );
        }
        return BackupEnvelopeInfo(
          isValid: true,
          formatLabel: 'V1 (.tlrbak)',
          cipherLabel: 'ChaCha20-HMAC',
          iterations: iterations,
          byteLength: byteLen,
        );
      }
      return BackupEnvelopeInfo(
        isValid: false,
        byteLength: byteLen,
        error: 'Unsupported backup format version.',
      );
    } catch (_) {
      return BackupEnvelopeInfo(
        isValid: false,
        byteLength: byteLen,
        error: 'File is corrupted or not a valid .tooler backup.',
      );
    }
  }

  /// Collects local Tooler records and preferences into a JSON-serializable map.
  Future<Map<String, dynamic>> buildPayload() async {
    final tasks = await _storage.loadTasks();
    final events = await _storage.loadCalendarEvents();
    final counters = await _storage.loadCounters();
    final calcHistory = await _storage.loadCalcHistory();
    final alarms = await _storage.loadAlarms();
    final customAlarmSounds = await _storage.loadCustomAlarmSounds();
    final worldClocks = await _storage.loadWorldClocks();
    final nfcHistory = await _storage.loadNfcHistory();
    final nfcMessages = await _storage.loadNfcSavedMessages();
    final nfcTasks = await _storage.loadNfcTasks();
    final irRemotes = await _storage.loadIrSavedRemotes();
    final irConfig = await _storage.loadIrBackendConfig();
    final theme = await _storage.loadTheme();
    final soundOn = await _storage.loadSoundEnabled();
    final hapticsOn = await _storage.loadHapticsEnabled();
    final notificationsOn = await _storage.loadNotificationsEnabled();
    final calendarIntlNotifs = await _storage.loadCalendarIntlNotifications();
    final tamperOn = await _storage.loadTamperProtection();
    final toolOrder = await _storage.loadToolOrder();
    final hiddenIds = await _storage.loadHiddenToolIds();
    final pinnedIds = await _storage.loadPinnedToolIds();
    final recentIds = await _storage.loadRecentToolIds();

    return {
      'app': 'Tooler',
      'schemaVersion': 3,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'tasks': tasks.map((e) => e.toJson()).toList(),
      'calendarEvents': events.map((e) => e.toJson()).toList(),
      'counters': counters.map((e) => e.toJson()).toList(),
      'calcHistory': calcHistory.map((e) => e.toJson()).toList(),
      'alarms': alarms,
      'customAlarmSounds': customAlarmSounds,
      'worldClocks': worldClocks,
      'nfcHistory': nfcHistory,
      'nfcSavedMessages': nfcMessages,
      'nfcTasks': nfcTasks,
      'irSavedRemotes': irRemotes,
      if (irConfig != null) 'irBackendConfig': irConfig,
      'preferences': {
        'isDark': theme.isDark,
        'accent': theme.accentPalette.name,
        'useMaterialYou': theme.useMaterialYou,
        'soundEnabled': soundOn,
        'hapticsEnabled': hapticsOn,
        'notificationsEnabled': notificationsOn,
        'calendarIntlNotifications': calendarIntlNotifs,
        'tamperProtection': tamperOn,
        'toolOrder': toolOrder,
        'hiddenToolIds': hiddenIds,
        'pinnedToolIds': pinnedIds,
        'recentToolIds': recentIds,
      },
    };
  }

  /// Creates an AES-256-GCM authenticated encrypted `.tooler` backup envelope off the UI isolate.
  Future<({String payload, BackupSummary summary})> createEncryptedBackup(
    String passphrase, {
    int iterations = defaultIterations,
    bool saveToLocalFile = false,
  }) async {
    final trimmed = passphrase.trim();
    if (trimmed.length < 4) {
      throw const BackupException('Passphrase must be at least 4 characters.');
    }

    final data = await buildPayload();
    final plaintext = Uint8List.fromList(utf8.encode(jsonEncode(data)));
    final envelope = await Isolate.run(
      () => encryptBytes(plaintext, trimmed, iterations: iterations),
    );

    String? writtenPath;
    if (saveToLocalFile) {
      writtenPath = await _writeBackupFile(envelope);
    }

    final summary = BackupSummary(
      taskCount: (data['tasks'] as List).length,
      calendarEventCount: (data['calendarEvents'] as List).length,
      counterCount: (data['counters'] as List).length,
      calcHistoryCount: (data['calcHistory'] as List).length,
      alarmCount: (data['alarms'] as List).length,
      worldClockCount: (data['worldClocks'] as List).length,
      nfcItemCount: (data['nfcSavedMessages'] as List).length +
          (data['nfcTasks'] as List).length,
      irRemoteCount: (data['irSavedRemotes'] as List).length,
      createdAt: DateTime.parse(data['createdAt'] as String),
      filePath: writtenPath,
    );
    return (payload: envelope, summary: summary);
  }

  ({
    Map<String, dynamic> data,
    String format,
    List<TaskItem> tasks,
    List<CalendarEventModel> events,
    List<CounterItem> counters,
    List<CalcHistoryItem> calcHistory,
    List<Map<String, dynamic>> alarms,
    List<Map<String, String>> customAlarmSounds,
    List<Map<String, dynamic>> worldClocks,
    List<Map<String, dynamic>> nfcHistory,
    List<Map<String, dynamic>> nfcMsgs,
    List<Map<String, dynamic>> nfcTasks,
    List<Map<String, dynamic>> irRemotes,
    Map<String, dynamic>? irConfig,
    DateTime createdAt,
  }) _parseValidatedBackup(String format, Uint8List plainBytes) {
    final Map<String, dynamic> data;
    try {
      final decoded = jsonDecode(utf8.decode(plainBytes));
      if (decoded is! Map) {
        throw const FormatException('Backup payload is not a JSON object.');
      }
      data = Map<String, dynamic>.from(decoded);
    } catch (_) {
      throw const BackupException('Decrypted backup payload is corrupted.');
    }

    final appTag = data['app']?.toString();
    if (appTag != null && appTag != 'Tooler') {
      throw const BackupException('This backup file does not belong to Tooler.');
    }

    try {
      final tasks = ((data['tasks'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => TaskItem.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      final events = ((data['calendarEvents'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => CalendarEventModel.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      final counters = ((data['counters'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => CounterItem.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      final calcHistory = ((data['calcHistory'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => CalcHistoryItem.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      final alarms = ((data['alarms'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      final customAlarmSounds = ((data['customAlarmSounds'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => m.map((k, v) => MapEntry(k.toString(), v.toString())))
          .toList();
      final worldClocks = ((data['worldClocks'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      final nfcHistory = ((data['nfcHistory'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      final nfcMsgs = ((data['nfcSavedMessages'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      final nfcTasks = ((data['nfcTasks'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      final irRemotes = ((data['irSavedRemotes'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      final irConfigRaw = data['irBackendConfig'];
      final irConfig = irConfigRaw is Map
          ? Map<String, dynamic>.from(irConfigRaw)
          : null;
      final createdAt =
          DateTime.tryParse(data['createdAt'] as String? ?? '') ?? DateTime.now();

      return (
        data: data,
        format: format,
        tasks: tasks,
        events: events,
        counters: counters,
        calcHistory: calcHistory,
        alarms: alarms,
        customAlarmSounds: customAlarmSounds,
        worldClocks: worldClocks,
        nfcHistory: nfcHistory,
        nfcMsgs: nfcMsgs,
        nfcTasks: nfcTasks,
        irRemotes: irRemotes,
        irConfig: irConfig,
        createdAt: createdAt,
      );
    } catch (_) {
      throw const BackupException(
        'Backup contains incompatible or corrupted records.',
      );
    }
  }

  /// Decrypts and validates a backup off the UI isolate without modifying stored data.
  Future<BackupPreview> previewEncryptedBackup(
    String encodedEnvelope,
    String passphrase,
  ) async {
    final trimmedPass = passphrase.trim();
    if (trimmedPass.isEmpty) {
      throw const BackupException('Enter your backup passphrase.');
    }
    final trimmedEnv = encodedEnvelope.trim();
    final info = inspectEnvelope(trimmedEnv);
    if (!info.isValid) {
      throw BackupException(info.error ?? 'Invalid backup file.');
    }

    final plainBytes = await Isolate.run(
      () => decryptBytes(trimmedEnv, trimmedPass),
    );
    final parsed = _parseValidatedBackup(info.formatLabel, plainBytes);
    final schemaVersion = (parsed.data['schemaVersion'] as num?)?.toInt() ?? 1;
    return BackupPreview(
      format: parsed.format,
      schemaVersion: schemaVersion,
      taskCount: parsed.tasks.length,
      calendarEventCount: parsed.events.length,
      counterCount: parsed.counters.length,
      calcHistoryCount: parsed.calcHistory.length,
      alarmCount: parsed.alarms.length,
      worldClockCount: parsed.worldClocks.length,
      nfcItemCount: parsed.nfcMsgs.length + parsed.nfcTasks.length,
      irRemoteCount: parsed.irRemotes.length,
      hasPreferences: parsed.data['preferences'] is Map,
      createdAt: parsed.createdAt,
    );
  }

  List<Map<String, dynamic>> _mergeMapLists(
    List<Map<String, dynamic>> existing,
    List<Map<String, dynamic>> incoming,
  ) {
    final result = <Map<String, dynamic>>[...existing];
    final seenIds = <String>{};
    final seenJson = <String>{};
    for (final item in existing) {
      final id = item['id']?.toString();
      if (id != null && id.isNotEmpty) seenIds.add(id);
      seenJson.add(jsonEncode(item));
    }
    for (final item in incoming) {
      final id = item['id']?.toString();
      if (id != null && id.isNotEmpty) {
        if (seenIds.contains(id)) continue;
        seenIds.add(id);
      } else {
        final enc = jsonEncode(item);
        if (seenJson.contains(enc)) continue;
        seenJson.add(enc);
      }
      result.add(item);
    }
    return result;
  }

  /// Decrypts, validates schema, and restores records + preferences into [StorageService]
  /// off the UI isolate, then re-seals all HMAC-SHA256 integrity checksums.
  Future<BackupSummary> restoreEncryptedBackup(
    String encodedEnvelope,
    String passphrase, {
    bool merge = false,
  }) async {
    final trimmedPass = passphrase.trim();
    if (trimmedPass.isEmpty) {
      throw const BackupException('Enter your backup passphrase.');
    }
    final trimmedEnv = encodedEnvelope.trim();
    final info = inspectEnvelope(trimmedEnv);
    if (!info.isValid) {
      throw BackupException(info.error ?? 'Invalid backup format.');
    }

    final plainBytes = await Isolate.run(
      () => decryptBytes(trimmedEnv, trimmedPass),
    );
    // Validate and parse ALL records before mutating any persisted store.
    final parsed = _parseValidatedBackup(info.formatLabel, plainBytes);
    final data = parsed.data;

    if (merge) {
      final existingTasks = await _storage.loadTasks();
      final taskIds = existingTasks.map((t) => t.id).toSet();
      final mergedTasks = [
        ...existingTasks,
        ...parsed.tasks.where((t) => !taskIds.contains(t.id)),
      ];
      await _storage.saveTasks(mergedTasks);

      final existingEvents = await _storage.loadCalendarEvents();
      final eventIds = existingEvents.map((e) => e.id).toSet();
      final mergedEvents = [
        ...existingEvents,
        ...parsed.events.where((e) => !eventIds.contains(e.id)),
      ];
      await _storage.saveCalendarEvents(mergedEvents);

      final existingCounters = await _storage.loadCounters();
      final counterIds = existingCounters.map((c) => c.id).toSet();
      final mergedCounters = [
        ...existingCounters,
        ...parsed.counters.where((c) => !counterIds.contains(c.id)),
      ];
      await _storage.saveCounters(mergedCounters);

      final existingHistory = await _storage.loadCalcHistory();
      final historyKeys = existingHistory
          .map((h) => '${h.expression}|${h.result}|${h.timestamp.toIso8601String()}')
          .toSet();
      final mergedHistory = [
        ...existingHistory,
        ...parsed.calcHistory.where(
          (h) => !historyKeys
              .contains('${h.expression}|${h.result}|${h.timestamp.toIso8601String()}'),
        ),
      ];
      await _storage.saveCalcHistory(mergedHistory);

      final existingAlarms = await _storage.loadAlarms();
      await _storage.saveAlarms(_mergeMapLists(existingAlarms, parsed.alarms));

      final existingClocks = await _storage.loadWorldClocks();
      await _storage.saveWorldClocks(
        _mergeMapLists(existingClocks, parsed.worldClocks),
      );

      if (data.containsKey('nfcSavedMessages')) {
        final existing = await _storage.loadNfcSavedMessages();
        await _storage.saveNfcSavedMessages(
          _mergeMapLists(existing, parsed.nfcMsgs),
        );
      }
      if (data.containsKey('nfcTasks')) {
        final existing = await _storage.loadNfcTasks();
        await _storage.saveNfcTasks(_mergeMapLists(existing, parsed.nfcTasks));
      }
      if (data.containsKey('irSavedRemotes')) {
        final existing = await _storage.loadIrSavedRemotes();
        await _storage.saveIrSavedRemotes(
          _mergeMapLists(existing, parsed.irRemotes),
        );
      }
      if (data.containsKey('nfcHistory')) {
        final existing = await _storage.loadNfcHistory();
        await _storage.saveNfcHistory(
          _mergeMapLists(existing, parsed.nfcHistory),
        );
      }
    } else {
      await _storage.saveTasks(parsed.tasks);
      await _storage.saveCalendarEvents(parsed.events);
      await _storage.saveCounters(parsed.counters);
      await _storage.saveCalcHistory(parsed.calcHistory);
      await _storage.saveAlarms(parsed.alarms);
      await _storage.saveWorldClocks(parsed.worldClocks);

      if (data.containsKey('nfcSavedMessages')) {
        await _storage.saveNfcSavedMessages(parsed.nfcMsgs);
      }
      if (data.containsKey('nfcTasks')) {
        await _storage.saveNfcTasks(parsed.nfcTasks);
      }
      if (data.containsKey('irSavedRemotes')) {
        await _storage.saveIrSavedRemotes(parsed.irRemotes);
      }
      if (data.containsKey('nfcHistory')) {
        await _storage.saveNfcHistory(parsed.nfcHistory);
      }
    }

    if (data.containsKey('customAlarmSounds')) {
      await _storage.saveCustomAlarmSounds(parsed.customAlarmSounds);
    }
    if (parsed.irConfig != null) {
      await _storage.saveIrBackendConfig(parsed.irConfig!);
    }

    final prefsRaw = data['preferences'];
    if (prefsRaw is Map) {
      final prefs = Map<String, dynamic>.from(prefsRaw);
      final isDark = prefs['isDark'] as bool? ?? false;
      final accentName = prefs['accent'] as String? ?? ToolerAccent.lilac.name;
      final accent = ToolerAccent.values.firstWhere(
        (a) => a.name == accentName,
        orElse: () => ToolerAccent.lilac,
      );
      final useMaterialYou = prefs['useMaterialYou'] as bool? ?? false;
      await _storage.saveTheme(isDark, accent, useMaterialYou: useMaterialYou);

      if (prefs['soundEnabled'] is bool) {
        await _storage.saveSoundEnabled(prefs['soundEnabled'] as bool);
      }
      if (prefs['hapticsEnabled'] is bool) {
        await _storage.saveHapticsEnabled(prefs['hapticsEnabled'] as bool);
      }
      if (prefs['notificationsEnabled'] is bool) {
        await _storage.saveNotificationsEnabled(
          prefs['notificationsEnabled'] as bool,
        );
      }
      if (prefs['calendarIntlNotifications'] is bool) {
        await _storage.saveCalendarIntlNotifications(
          prefs['calendarIntlNotifications'] as bool,
        );
      }
      if (prefs['toolOrder'] is List) {
        await _storage.saveToolOrder(
          (prefs['toolOrder'] as List).map((e) => e.toString()).toList(),
        );
      }
      if (prefs['hiddenToolIds'] is List) {
        await _storage.saveHiddenToolIds(
          (prefs['hiddenToolIds'] as List).map((e) => e.toString()).toList(),
        );
      }
      if (prefs['pinnedToolIds'] is List) {
        await _storage.savePinnedToolIds(
          (prefs['pinnedToolIds'] as List).map((e) => e.toString()).toList(),
        );
      }
      if (prefs['recentToolIds'] is List) {
        await _storage.saveRecentToolIds(
          (prefs['recentToolIds'] as List).map((e) => e.toString()).toList(),
        );
      }
      if (prefs['tamperProtection'] is bool) {
        await _storage.saveTamperProtection(prefs['tamperProtection'] as bool);
      }
    }

    SecurityService().clearTamperAlerts();
    await _storage.verifyAndResealAll();

    return BackupSummary(
      taskCount: parsed.tasks.length,
      calendarEventCount: parsed.events.length,
      counterCount: parsed.counters.length,
      calcHistoryCount: parsed.calcHistory.length,
      alarmCount: parsed.alarms.length,
      worldClockCount: parsed.worldClocks.length,
      nfcItemCount: parsed.nfcMsgs.length + parsed.nfcTasks.length,
      irRemoteCount: parsed.irRemotes.length,
      createdAt: parsed.createdAt,
    );
  }

  /// Deletes a locally saved sandbox backup file safely.
  Future<bool> deleteLocalBackupFile(File file) async {
    try {
      if (!SecurityService().isSandboxedPath(file.path)) return false;
      if (await file.exists()) {
        await file.delete();
        return true;
      }
    } catch (_) {}
    return false;
  }

  Future<String?> _writeBackupFile(String envelope) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final backupDir = Directory('${dir.path}/backups');
      if (!await backupDir.exists()) {
        await backupDir.create(recursive: true);
      }
      final file = File('${backupDir.path}/${suggestedFileName()}');
      await file.writeAsString(envelope, flush: true);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  /// Lists local `.tooler` and legacy `.tlrbak` backup files inside the app sandbox directory.
  Future<List<File>> listLocalBackupFiles() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final backupDir = Directory('${dir.path}/backups');
      if (!await backupDir.exists()) return const [];
      final files = backupDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.tooler') || f.path.endsWith('.tlrbak'))
          .toList();
      files.sort((a, b) => b.path.compareTo(a.path));
      return files;
    } catch (_) {
      return const [];
    }
  }

  /// Encrypts raw bytes into a `.tooler` JSON envelope using AES-256-GCM + PBKDF2-HMAC-SHA256.
  static String encryptBytes(
    Uint8List plaintext,
    String passphrase, {
    int iterations = defaultIterations,
    Uint8List? saltOverride,
    Uint8List? nonceOverride,
  }) {
    final rng = Random.secure();
    final salt = saltOverride ??
        Uint8List.fromList(List.generate(_saltLen, (_) => rng.nextInt(256)));
    final nonce = nonceOverride ??
        Uint8List.fromList(List.generate(_nonceLen, (_) => rng.nextInt(256)));

    final key = pbkdf2HmacSha256(
      Uint8List.fromList(utf8.encode(passphrase)),
      salt,
      iterations,
      32,
    );
    final aad = Uint8List.fromList(utf8.encode('$formatTagV2|${base64Encode(salt)}'));
    final sealed = aes256GcmEncrypt(
      key: key,
      nonce: nonce,
      plaintext: plaintext,
      aad: aad,
    );

    final envelope = <String, dynamic>{
      'format': formatTagV2,
      'cipher': 'AES-256-GCM',
      'kdf': 'PBKDF2-HMAC-SHA256',
      'iterations': iterations,
      'salt': base64Encode(salt),
      'nonce': base64Encode(nonce),
      'ciphertext': base64Encode(sealed.ciphertext),
      'tag': base64Encode(sealed.tag),
    };
    return jsonEncode(envelope);
  }

  /// Verifies authenticity and decrypts either V2 (AES-256-GCM `.tooler`) or V1 (ChaCha20+HMAC `.tlrbak`).
  static Uint8List decryptBytes(String envelopeJson, String passphrase) {
    final Map<String, dynamic> envelope;
    try {
      final decoded = jsonDecode(envelopeJson);
      if (decoded is! Map) {
        throw const BackupException('Invalid backup format.');
      }
      envelope = Map<String, dynamic>.from(decoded);
    } on BackupException {
      rethrow;
    } catch (_) {
      throw const BackupException('Backup file is not valid JSON or is corrupted.');
    }

    final fmt = envelope['format']?.toString() ?? '';
    final iterations = (envelope['iterations'] as num?)?.toInt() ?? 0;
    if (iterations < 1 || iterations > 500000) {
      throw const BackupException('Invalid key derivation settings.');
    }

    if (fmt == formatTagV2) {
      final Uint8List salt;
      final Uint8List nonce;
      final Uint8List ciphertext;
      final Uint8List tag;
      try {
        salt = base64Decode(envelope['salt'] as String);
        nonce = base64Decode(envelope['nonce'] as String);
        ciphertext = base64Decode(envelope['ciphertext'] as String);
        tag = base64Decode(envelope['tag'] as String);
      } catch (_) {
        throw const BackupException('Backup encoding is corrupted.');
      }
      if (salt.length != _saltLen || nonce.length != _nonceLen || tag.length != 16) {
        throw const BackupException('Backup header lengths are invalid.');
      }
      final key = pbkdf2HmacSha256(
        Uint8List.fromList(utf8.encode(passphrase)),
        salt,
        iterations,
        32,
      );
      final aad = Uint8List.fromList(utf8.encode('$formatTagV2|${base64Encode(salt)}'));
      final plain = aes256GcmDecrypt(
        key: key,
        nonce: nonce,
        ciphertext: ciphertext,
        tag: tag,
        aad: aad,
      );
      if (plain == null) {
        throw const BackupException(
          'Wrong passphrase or .tooler backup file was corrupted or tampered with.',
        );
      }
      return plain;
    }

    if (fmt == formatTagV1) {
      final Uint8List salt;
      final Uint8List nonce;
      final Uint8List ciphertext;
      final Uint8List storedMac;
      try {
        salt = base64Decode(envelope['salt'] as String);
        nonce = base64Decode(envelope['nonce'] as String);
        ciphertext = base64Decode(envelope['ciphertext'] as String);
        storedMac = base64Decode(envelope['mac'] as String);
      } catch (_) {
        throw const BackupException('Backup encoding is corrupted.');
      }

      if (salt.length != _saltLen || nonce.length != _nonceLen || storedMac.length != 32) {
        throw const BackupException('Backup header lengths are invalid.');
      }

      final derived = pbkdf2HmacSha256(
        Uint8List.fromList(utf8.encode(passphrase)),
        salt,
        iterations,
        64,
      );
      final encKey = Uint8List.sublistView(derived, 0, 32);
      final macKey = Uint8List.sublistView(derived, 32, 64);

      final macInput = BytesBuilder(copy: false)
        ..addByte(_versionByteV1)
        ..add(salt)
        ..add(nonce)
        ..add(ciphertext);
      final expectedMac = hmacSha256(macKey, macInput.toBytes());

      if (!_constantTimeEquals(expectedMac, storedMac)) {
        throw const BackupException(
          'Wrong passphrase or backup file was tampered with.',
        );
      }

      return chacha20Xor(encKey, nonce, 1, ciphertext);
    }

    throw const BackupException('Unsupported backup format version.');
  }

  static bool _constantTimeEquals(Uint8List a, Uint8List b) =>
      SecurityService.constantTimeEquals(a, b);

  // -------------------------------------------------------------------------
  // FIPS 197 AES-256 + NIST SP 800-38D GCM (96-bit IV, 128-bit tag)
  // -------------------------------------------------------------------------
  static const List<int> _aesSbox = [
    0x63, 0x7c, 0x77, 0x7b, 0xf2, 0x6b, 0x6f, 0xc5, 0x30, 0x01, 0x67, 0x2b, 0xfe, 0xd7, 0xab, 0x76,
    0xca, 0x82, 0xc9, 0x7d, 0xfa, 0x59, 0x47, 0xf0, 0xad, 0xd4, 0xa2, 0xaf, 0x9c, 0xa4, 0x72, 0xc0,
    0xb7, 0xfd, 0x93, 0x26, 0x36, 0x3f, 0xf7, 0xcc, 0x34, 0xa5, 0xe5, 0xf1, 0x71, 0xd8, 0x31, 0x15,
    0x04, 0xc7, 0x23, 0xc3, 0x18, 0x96, 0x05, 0x9a, 0x07, 0x12, 0x80, 0xe2, 0xeb, 0x27, 0xb2, 0x75,
    0x09, 0x83, 0x2c, 0x1a, 0x1b, 0x6e, 0x5a, 0xa0, 0x52, 0x3b, 0xd6, 0xb3, 0x29, 0xe3, 0x2f, 0x84,
    0x53, 0xd1, 0x00, 0xed, 0x20, 0xfc, 0xb1, 0x5b, 0x6a, 0xcb, 0xbe, 0x39, 0x4a, 0x4c, 0x58, 0xcf,
    0xd0, 0xef, 0xaa, 0xfb, 0x43, 0x4d, 0x33, 0x85, 0x45, 0xf9, 0x02, 0x7f, 0x50, 0x3c, 0x9f, 0xa8,
    0x51, 0xa3, 0x40, 0x8f, 0x92, 0x9d, 0x38, 0xf5, 0xbc, 0xb6, 0xda, 0x21, 0x10, 0xff, 0xf3, 0xd2,
    0xcd, 0x0c, 0x13, 0xec, 0x5f, 0x97, 0x44, 0x17, 0xc4, 0xa7, 0x7e, 0x3d, 0x64, 0x5d, 0x19, 0x73,
    0x60, 0x81, 0x4f, 0xdc, 0x22, 0x2a, 0x90, 0x88, 0x46, 0xee, 0xb8, 0x14, 0xde, 0x5e, 0x0b, 0xdb,
    0xe0, 0x32, 0x3a, 0x0a, 0x49, 0x06, 0x24, 0x5c, 0xc2, 0xd3, 0xac, 0x62, 0x91, 0x95, 0xe4, 0x79,
    0xe7, 0xc8, 0x37, 0x6d, 0x8d, 0xd5, 0x4e, 0xa9, 0x6c, 0x56, 0xf4, 0xea, 0x65, 0x7a, 0xae, 0x08,
    0xba, 0x78, 0x25, 0x2e, 0x1c, 0xa6, 0xb4, 0xc6, 0xe8, 0xdd, 0x74, 0x1f, 0x4b, 0xbd, 0x8b, 0x8a,
    0x70, 0x3e, 0xb5, 0x66, 0x48, 0x03, 0xf6, 0x0e, 0x61, 0x35, 0x57, 0xb9, 0x86, 0xc1, 0x1d, 0x9e,
    0xe1, 0xf8, 0x98, 0x11, 0x69, 0xd9, 0x8e, 0x94, 0x9b, 0x1e, 0x87, 0xe9, 0xce, 0x55, 0x28, 0xdf,
    0x8c, 0xa1, 0x89, 0x0d, 0xbf, 0xe6, 0x42, 0x68, 0x41, 0x99, 0x2d, 0x0f, 0xb0, 0x54, 0xbb, 0x16,
  ];

  static const List<int> _aesRcon = [0x00, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40];

  static int _xtime(int x) => ((x << 1) ^ ((x & 0x80) != 0 ? 0x1B : 0x00)) & 0xFF;

  static Uint8List _aes256ExpandKey(Uint8List key) {
    final w = Uint8List(240); // 15 round keys * 16 bytes
    w.setAll(0, key);
    int bytesGen = 32;
    int rconIter = 1;
    final temp = Uint8List(4);
    while (bytesGen < 240) {
      for (int i = 0; i < 4; i++) {
        temp[i] = w[bytesGen - 4 + i];
      }
      if (bytesGen % 32 == 0) {
        final t = temp[0];
        temp[0] = _aesSbox[temp[1]] ^ _aesRcon[rconIter++];
        temp[1] = _aesSbox[temp[2]];
        temp[2] = _aesSbox[temp[3]];
        temp[3] = _aesSbox[t];
      } else if (bytesGen % 32 == 16) {
        for (int i = 0; i < 4; i++) {
          temp[i] = _aesSbox[temp[i]];
        }
      }
      for (int i = 0; i < 4; i++) {
        w[bytesGen] = w[bytesGen - 32] ^ temp[i];
        bytesGen++;
      }
    }
    return w;
  }

  static Uint8List aes256EncryptBlock(Uint8List roundKeys, Uint8List input) {
    final s = Uint8List.fromList(input);
    for (int i = 0; i < 16; i++) {
      s[i] ^= roundKeys[i];
    }
    for (int round = 1; round <= 14; round++) {
      // SubBytes
      for (int i = 0; i < 16; i++) {
        s[i] = _aesSbox[s[i]];
      }
      // ShiftRows (column-major state)
      var t = s[1];
      s[1] = s[5];
      s[5] = s[9];
      s[9] = s[13];
      s[13] = t;
      t = s[2];
      s[2] = s[10];
      s[10] = t;
      t = s[6];
      s[6] = s[14];
      s[14] = t;
      t = s[15];
      s[15] = s[11];
      s[11] = s[7];
      s[7] = s[3];
      s[3] = t;
      // MixColumns (except final round)
      if (round < 14) {
        for (int c = 0; c < 4; c++) {
          final i = c * 4;
          final a0 = s[i], a1 = s[i + 1], a2 = s[i + 2], a3 = s[i + 3];
          final u = a0 ^ a1 ^ a2 ^ a3;
          s[i] = a0 ^ u ^ _xtime(a0 ^ a1);
          s[i + 1] = a1 ^ u ^ _xtime(a1 ^ a2);
          s[i + 2] = a2 ^ u ^ _xtime(a2 ^ a3);
          s[i + 3] = a3 ^ u ^ _xtime(a3 ^ a0);
        }
      }
      // AddRoundKey
      final rk = round * 16;
      for (int i = 0; i < 16; i++) {
        s[i] ^= roundKeys[rk + i];
      }
    }
    return s;
  }

  static void _gf128Mul(Uint8List x, Uint8List y, Uint8List out) {
    final z = Uint8List(16);
    final v = Uint8List.fromList(y);
    for (int i = 0; i < 128; i++) {
      final bit = (x[i >> 3] >> (7 - (i & 7))) & 1;
      if (bit == 1) {
        for (int j = 0; j < 16; j++) {
          z[j] ^= v[j];
        }
      }
      final lsb = v[15] & 1;
      for (int j = 15; j > 0; j--) {
        v[j] = ((v[j] >> 1) | ((v[j - 1] & 1) << 7)) & 0xFF;
      }
      v[0] = (v[0] >> 1) & 0xFF;
      if (lsb == 1) v[0] ^= 0xE1;
    }
    out.setAll(0, z);
  }

  static Uint8List _ghash(Uint8List h, Uint8List aad, Uint8List ciphertext) {
    final y = Uint8List(16);
    final tmp = Uint8List(16);
    final block = Uint8List(16);

    void absorb(Uint8List data) {
      for (int offset = 0; offset < data.length; offset += 16) {
        block.fillRange(0, 16, 0);
        final end = min(offset + 16, data.length);
        for (int i = offset; i < end; i++) {
          block[i - offset] = data[i];
        }
        for (int i = 0; i < 16; i++) {
          y[i] ^= block[i];
        }
        _gf128Mul(y, h, tmp);
        y.setAll(0, tmp);
      }
    }

    absorb(aad);
    absorb(ciphertext);

    block.fillRange(0, 16, 0);
    final bd = ByteData.sublistView(block);
    final aadBits = aad.length * 8;
    final ctBits = ciphertext.length * 8;
    bd.setUint32(0, (aadBits ~/ 0x100000000) & 0xFFFFFFFF, Endian.big);
    bd.setUint32(4, aadBits & 0xFFFFFFFF, Endian.big);
    bd.setUint32(8, (ctBits ~/ 0x100000000) & 0xFFFFFFFF, Endian.big);
    bd.setUint32(12, ctBits & 0xFFFFFFFF, Endian.big);
    for (int i = 0; i < 16; i++) {
      y[i] ^= block[i];
    }
    _gf128Mul(y, h, tmp);
    return tmp;
  }

  static Uint8List _inc32(Uint8List counter) {
    final out = Uint8List.fromList(counter);
    final bd = ByteData.sublistView(out);
    final next = (bd.getUint32(12, Endian.big) + 1) & 0xFFFFFFFF;
    bd.setUint32(12, next, Endian.big);
    return out;
  }

  static ({Uint8List ciphertext, Uint8List tag}) aes256GcmEncrypt({
    required Uint8List key,
    required Uint8List nonce,
    required Uint8List plaintext,
    Uint8List? aad,
  }) {
    final rk = _aes256ExpandKey(key);
    final h = aes256EncryptBlock(rk, Uint8List(16));
    final j0 = Uint8List(16);
    j0.setAll(0, nonce);
    j0[15] = 0x01;

    var ctr = _inc32(j0);
    final ct = Uint8List(plaintext.length);
    for (int offset = 0; offset < plaintext.length; offset += 16) {
      final ks = aes256EncryptBlock(rk, ctr);
      final end = min(offset + 16, plaintext.length);
      for (int i = offset; i < end; i++) {
        ct[i] = plaintext[i] ^ ks[i - offset];
      }
      ctr = _inc32(ctr);
    }

    final s = _ghash(h, aad ?? Uint8List(0), ct);
    final encJ0 = aes256EncryptBlock(rk, j0);
    final tag = Uint8List(16);
    for (int i = 0; i < 16; i++) {
      tag[i] = s[i] ^ encJ0[i];
    }
    return (ciphertext: ct, tag: tag);
  }

  static Uint8List? aes256GcmDecrypt({
    required Uint8List key,
    required Uint8List nonce,
    required Uint8List ciphertext,
    required Uint8List tag,
    Uint8List? aad,
  }) {
    final rk = _aes256ExpandKey(key);
    final h = aes256EncryptBlock(rk, Uint8List(16));
    final j0 = Uint8List(16);
    j0.setAll(0, nonce);
    j0[15] = 0x01;

    final s = _ghash(h, aad ?? Uint8List(0), ciphertext);
    final encJ0 = aes256EncryptBlock(rk, j0);
    final expectedTag = Uint8List(16);
    for (int i = 0; i < 16; i++) {
      expectedTag[i] = s[i] ^ encJ0[i];
    }
    if (!_constantTimeEquals(expectedTag, tag)) {
      return null;
    }

    var ctr = _inc32(j0);
    final pt = Uint8List(ciphertext.length);
    for (int offset = 0; offset < ciphertext.length; offset += 16) {
      final ks = aes256EncryptBlock(rk, ctr);
      final end = min(offset + 16, ciphertext.length);
      for (int i = offset; i < end; i++) {
        pt[i] = ciphertext[i] ^ ks[i - offset];
      }
      ctr = _inc32(ctr);
    }
    return pt;
  }

  // -------------------------------------------------------------------------
  // FIPS 180-4 SHA-256 & RFC 2104 HMAC-SHA256 (delegated to SecurityService)
  // -------------------------------------------------------------------------
  static Uint8List sha256(Uint8List input) => SecurityService.sha256(input);

  static Uint8List hmacSha256(Uint8List key, Uint8List message) =>
      SecurityService.hmacSha256(key, message);

  // -------------------------------------------------------------------------
  // RFC 8018 PBKDF2-HMAC-SHA256
  // -------------------------------------------------------------------------
  static Uint8List pbkdf2HmacSha256(
    Uint8List password,
    Uint8List salt,
    int iterations,
    int dkLen,
  ) {
    const hLen = 32;
    final blocks = (dkLen + hLen - 1) ~/ hLen;
    final out = Uint8List(blocks * hLen);

    for (int block = 1; block <= blocks; block++) {
      final saltBlock = Uint8List(salt.length + 4);
      saltBlock.setAll(0, salt);
      ByteData.sublistView(saltBlock).setUint32(salt.length, block, Endian.big);

      var u = hmacSha256(password, saltBlock);
      final t = Uint8List.fromList(u);
      for (int i = 1; i < iterations; i++) {
        u = hmacSha256(password, u);
        for (int j = 0; j < hLen; j++) {
          t[j] ^= u[j];
        }
      }
      out.setAll((block - 1) * hLen, t);
    }
    return Uint8List.sublistView(out, 0, dkLen);
  }

  // -------------------------------------------------------------------------
  // RFC 8439 ChaCha20 (retained for V1 .tlrbak backward compatibility)
  // -------------------------------------------------------------------------
  static int _rotl32(int x, int n) =>
      ((x << n) & 0xFFFFFFFF) | ((x & 0xFFFFFFFF) >> (32 - n));

  static void _quarterRound(List<int> s, int a, int b, int c, int d) {
    s[a] = (s[a] + s[b]) & 0xFFFFFFFF;
    s[d] = _rotl32(s[d] ^ s[a], 16);
    s[c] = (s[c] + s[d]) & 0xFFFFFFFF;
    s[b] = _rotl32(s[b] ^ s[c], 12);
    s[a] = (s[a] + s[b]) & 0xFFFFFFFF;
    s[d] = _rotl32(s[d] ^ s[a], 8);
    s[c] = (s[c] + s[d]) & 0xFFFFFFFF;
    s[b] = _rotl32(s[b] ^ s[c], 7);
  }

  static Uint8List chacha20Block(Uint8List key, int counter, Uint8List nonce) {
    final keyBd = ByteData.sublistView(key);
    final nonceBd = ByteData.sublistView(nonce);
    final initial = <int>[
      0x61707865,
      0x3320646e,
      0x79622d32,
      0x6b206574,
      keyBd.getUint32(0, Endian.little),
      keyBd.getUint32(4, Endian.little),
      keyBd.getUint32(8, Endian.little),
      keyBd.getUint32(12, Endian.little),
      keyBd.getUint32(16, Endian.little),
      keyBd.getUint32(20, Endian.little),
      keyBd.getUint32(24, Endian.little),
      keyBd.getUint32(28, Endian.little),
      counter & 0xFFFFFFFF,
      nonceBd.getUint32(0, Endian.little),
      nonceBd.getUint32(4, Endian.little),
      nonceBd.getUint32(8, Endian.little),
    ];

    final working = List<int>.from(initial);
    for (int i = 0; i < 10; i++) {
      _quarterRound(working, 0, 4, 8, 12);
      _quarterRound(working, 1, 5, 9, 13);
      _quarterRound(working, 2, 6, 10, 14);
      _quarterRound(working, 3, 7, 11, 15);
      _quarterRound(working, 0, 5, 10, 15);
      _quarterRound(working, 1, 6, 11, 12);
      _quarterRound(working, 2, 7, 8, 13);
      _quarterRound(working, 3, 4, 9, 14);
    }

    final out = Uint8List(64);
    final outBd = ByteData.sublistView(out);
    for (int i = 0; i < 16; i++) {
      outBd.setUint32(i * 4, (working[i] + initial[i]) & 0xFFFFFFFF, Endian.little);
    }
    return out;
  }

  static Uint8List chacha20Xor(
    Uint8List key,
    Uint8List nonce,
    int initialCounter,
    Uint8List data,
  ) {
    final out = Uint8List(data.length);
    for (int offset = 0, blockIdx = 0; offset < data.length; offset += 64, blockIdx++) {
      final keystream = chacha20Block(key, initialCounter + blockIdx, nonce);
      final end = min(offset + 64, data.length);
      for (int i = offset; i < end; i++) {
        out[i] = data[i] ^ keystream[i - offset];
      }
    }
    return out;
  }
}
