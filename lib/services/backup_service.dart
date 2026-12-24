import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import '../models/calc_history_model.dart';
import '../models/calendar_event_model.dart';
import '../models/counter_model.dart';
import '../models/task_model.dart';
import '../theme/stationery_theme.dart';
import 'storage_service.dart';

/// Summary returned after creating or restoring an encrypted Tooler backup.
class BackupSummary {
  final int taskCount;
  final int calendarEventCount;
  final int counterCount;
  final int calcHistoryCount;
  final int alarmCount;
  final int worldClockCount;
  final DateTime createdAt;
  final String? filePath;

  const BackupSummary({
    required this.taskCount,
    required this.calendarEventCount,
    required this.counterCount,
    required this.calcHistoryCount,
    required this.alarmCount,
    required this.worldClockCount,
    required this.createdAt,
    this.filePath,
  });

  int get totalItems =>
      taskCount +
      calendarEventCount +
      counterCount +
      calcHistoryCount +
      alarmCount +
      worldClockCount;
}

class BackupException implements Exception {
  final String message;
  const BackupException(this.message);
  @override
  String toString() => message;
}

/// ---------------------------------------------------------------------------
/// LOCAL-FIRST ENCRYPTED BACKUP & RESTORE SERVICE
/// ---------------------------------------------------------------------------
/// Uses pure-Dart standards-compliant authenticated encryption:
/// - FIPS 180-4 SHA-256
/// - RFC 2104 HMAC-SHA256
/// - RFC 8018 PBKDF2-HMAC-SHA256 (derives 32B encKey + 32B macKey)
/// - RFC 8439 ChaCha20 (256-bit key, 96-bit nonce, block counter starting at 1)
/// - Encrypt-then-MAC with constant-time MAC verification before decryption
/// ---------------------------------------------------------------------------
class BackupService {
  static const String formatTag = 'TOOLER-BACKUP-V1';
  static const int _versionByte = 0x01;
  static const int defaultIterations = 25000;
  static const int _saltLen = 16;
  static const int _nonceLen = 12;

  final StorageService _storage;
  BackupService({StorageService? storage}) : _storage = storage ?? StorageService();

  /// Collects local Tooler records and preferences into a JSON-serializable map.
  Future<Map<String, dynamic>> buildPayload() async {
    final tasks = await _storage.loadTasks();
    final events = await _storage.loadCalendarEvents();
    final counters = await _storage.loadCounters();
    final calcHistory = await _storage.loadCalcHistory();
    final alarms = await _storage.loadAlarms();
    final worldClocks = await _storage.loadWorldClocks();
    final theme = await _storage.loadTheme();
    final soundOn = await _storage.loadSoundEnabled();
    final hapticsOn = await _storage.loadHapticsEnabled();
    final notificationsOn = await _storage.loadNotificationsEnabled();
    final tamperOn = await _storage.loadTamperProtection();
    final toolOrder = await _storage.loadToolOrder();
    final hiddenIds = await _storage.loadHiddenToolIds();
    final pinnedIds = await _storage.loadPinnedToolIds();

    return {
      'app': 'Tooler',
      'schemaVersion': 1,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'tasks': tasks.map((e) => e.toJson()).toList(),
      'calendarEvents': events.map((e) => e.toJson()).toList(),
      'counters': counters.map((e) => e.toJson()).toList(),
      'calcHistory': calcHistory.map((e) => e.toJson()).toList(),
      'alarms': alarms,
      'worldClocks': worldClocks,
      'preferences': {
        'isDark': theme.isDark,
        'accent': theme.accentPalette.name,
        'useMaterialYou': theme.useMaterialYou,
        'soundEnabled': soundOn,
        'hapticsEnabled': hapticsOn,
        'notificationsEnabled': notificationsOn,
        'tamperProtection': tamperOn,
        'toolOrder': toolOrder,
        'hiddenToolIds': hiddenIds,
        'pinnedToolIds': pinnedIds,
      },
    };
  }

  /// Creates an authenticated, encrypted backup envelope encoded as a compact string.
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
    final plaintext = utf8.encode(jsonEncode(data));
    final envelope = encryptBytes(
      Uint8List.fromList(plaintext),
      trimmed,
      iterations: iterations,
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
      createdAt: DateTime.parse(data['createdAt'] as String),
      filePath: writtenPath,
    );
    return (payload: envelope, summary: summary);
  }

  /// Decrypts, verifies authenticity, and restores records + preferences into [StorageService].
  Future<BackupSummary> restoreEncryptedBackup(
    String encodedEnvelope,
    String passphrase,
  ) async {
    final trimmedPass = passphrase.trim();
    if (trimmedPass.isEmpty) {
      throw const BackupException('Enter your backup passphrase.');
    }

    final plainBytes = decryptBytes(encodedEnvelope.trim(), trimmedPass);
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

    final tasksRaw = (data['tasks'] as List?) ?? const [];
    final tasks = tasksRaw
        .whereType<Map>()
        .map((m) => TaskItem.fromJson(Map<String, dynamic>.from(m)))
        .toList();
    await _storage.saveTasks(tasks);

    final eventsRaw = (data['calendarEvents'] as List?) ?? const [];
    final events = eventsRaw
        .whereType<Map>()
        .map((m) => CalendarEventModel.fromJson(Map<String, dynamic>.from(m)))
        .toList();
    await _storage.saveCalendarEvents(events);

    final countersRaw = (data['counters'] as List?) ?? const [];
    final counters = countersRaw
        .whereType<Map>()
        .map((m) => CounterItem.fromJson(Map<String, dynamic>.from(m)))
        .toList();
    await _storage.saveCounters(counters);

    final calcRaw = (data['calcHistory'] as List?) ?? const [];
    final calcHistory = calcRaw
        .whereType<Map>()
        .map((m) => CalcHistoryItem.fromJson(Map<String, dynamic>.from(m)))
        .toList();
    await _storage.saveCalcHistory(calcHistory);

    final alarmsRaw = (data['alarms'] as List?) ?? const [];
    final alarms = alarmsRaw
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
    await _storage.saveAlarms(alarms);

    final clocksRaw = (data['worldClocks'] as List?) ?? const [];
    final clocks = clocksRaw
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
    await _storage.saveWorldClocks(clocks);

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
      if (prefs['tamperProtection'] is bool) {
        await _storage.saveTamperProtection(prefs['tamperProtection'] as bool);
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
    }

    return BackupSummary(
      taskCount: tasks.length,
      calendarEventCount: events.length,
      counterCount: counters.length,
      calcHistoryCount: calcHistory.length,
      alarmCount: alarms.length,
      worldClockCount: clocks.length,
      createdAt:
          DateTime.tryParse(data['createdAt'] as String? ?? '') ?? DateTime.now(),
    );
  }

  Future<String?> _writeBackupFile(String envelope) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final backupDir = Directory('${dir.path}/backups');
      if (!await backupDir.exists()) {
        await backupDir.create(recursive: true);
      }
      final stamp = DateTime.now()
          .toUtc()
          .toIso8601String()
          .replaceAll(':', '-')
          .split('.')
          .first;
      final file = File('${backupDir.path}/tooler_backup_$stamp.tlrbak');
      await file.writeAsString(envelope, flush: true);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  /// Lists local `.tlrbak` backup files inside the app sandbox documents directory.
  Future<List<File>> listLocalBackupFiles() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final backupDir = Directory('${dir.path}/backups');
      if (!await backupDir.exists()) return const [];
      final files = backupDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.tlrbak'))
          .toList();
      files.sort((a, b) => b.path.compareTo(a.path));
      return files;
    } catch (_) {
      return const [];
    }
  }

  /// Encrypts raw bytes into a self-contained JSON envelope string using Encrypt-then-MAC.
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

    final derived = pbkdf2HmacSha256(
      Uint8List.fromList(utf8.encode(passphrase)),
      salt,
      iterations,
      64,
    );
    final encKey = Uint8List.sublistView(derived, 0, 32);
    final macKey = Uint8List.sublistView(derived, 32, 64);

    final ciphertext = chacha20Xor(encKey, nonce, 1, plaintext);

    final macInput = BytesBuilder(copy: false)
      ..addByte(_versionByte)
      ..add(salt)
      ..add(nonce)
      ..add(ciphertext);
    final mac = hmacSha256(macKey, macInput.toBytes());

    final envelope = <String, dynamic>{
      'format': formatTag,
      'iterations': iterations,
      'salt': base64Encode(salt),
      'nonce': base64Encode(nonce),
      'ciphertext': base64Encode(ciphertext),
      'mac': base64Encode(mac),
    };
    return jsonEncode(envelope);
  }

  /// Verifies the HMAC-SHA256 tag in constant time and decrypts the envelope.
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
      throw const BackupException('Backup text is not valid JSON.');
    }

    if (envelope['format'] != formatTag) {
      throw const BackupException('Unsupported backup format version.');
    }
    final iterations = (envelope['iterations'] as num?)?.toInt() ?? 0;
    if (iterations < 1 || iterations > 500000) {
      throw const BackupException('Invalid key derivation settings.');
    }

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
      ..addByte(_versionByte)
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

  static bool _constantTimeEquals(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    int diff = 0;
    for (int i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  // -------------------------------------------------------------------------
  // FIPS 180-4 SHA-256
  // -------------------------------------------------------------------------
  static const List<int> _sha256K = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];

  static int _rotr32(int x, int n) =>
      ((x & 0xFFFFFFFF) >> n) | ((x << (32 - n)) & 0xFFFFFFFF);

  static Uint8List sha256(Uint8List input) {
    final bitLen = input.length * 8;
    final padLen = ((56 - (input.length + 1) % 64) + 64) % 64;
    final padded = Uint8List(input.length + 1 + padLen + 8);
    padded.setAll(0, input);
    padded[input.length] = 0x80;
    final bd = ByteData.sublistView(padded);
    bd.setUint32(padded.length - 8, (bitLen ~/ 0x100000000) & 0xFFFFFFFF, Endian.big);
    bd.setUint32(padded.length - 4, bitLen & 0xFFFFFFFF, Endian.big);

    int h0 = 0x6a09e667;
    int h1 = 0xbb67ae85;
    int h2 = 0x3c6ef372;
    int h3 = 0xa54ff53a;
    int h4 = 0x510e527f;
    int h5 = 0x9b05688c;
    int h6 = 0x1f83d9ab;
    int h7 = 0x5be0cd19;

    final w = List<int>.filled(64, 0);
    for (int offset = 0; offset < padded.length; offset += 64) {
      for (int i = 0; i < 16; i++) {
        w[i] = bd.getUint32(offset + i * 4, Endian.big);
      }
      for (int i = 16; i < 64; i++) {
        final s0 = _rotr32(w[i - 15], 7) ^ _rotr32(w[i - 15], 18) ^ (w[i - 15] >> 3);
        final s1 = _rotr32(w[i - 2], 17) ^ _rotr32(w[i - 2], 19) ^ (w[i - 2] >> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xFFFFFFFF;
      }

      int a = h0, b = h1, c = h2, d = h3, e = h4, f = h5, g = h6, h = h7;
      for (int i = 0; i < 64; i++) {
        final s1 = _rotr32(e, 6) ^ _rotr32(e, 11) ^ _rotr32(e, 25);
        final ch = (e & f) ^ ((~e & 0xFFFFFFFF) & g);
        final temp1 = (h + s1 + ch + _sha256K[i] + w[i]) & 0xFFFFFFFF;
        final s0 = _rotr32(a, 2) ^ _rotr32(a, 13) ^ _rotr32(a, 22);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final temp2 = (s0 + maj) & 0xFFFFFFFF;

        h = g;
        g = f;
        f = e;
        e = (d + temp1) & 0xFFFFFFFF;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & 0xFFFFFFFF;
      }

      h0 = (h0 + a) & 0xFFFFFFFF;
      h1 = (h1 + b) & 0xFFFFFFFF;
      h2 = (h2 + c) & 0xFFFFFFFF;
      h3 = (h3 + d) & 0xFFFFFFFF;
      h4 = (h4 + e) & 0xFFFFFFFF;
      h5 = (h5 + f) & 0xFFFFFFFF;
      h6 = (h6 + g) & 0xFFFFFFFF;
      h7 = (h7 + h) & 0xFFFFFFFF;
    }

    final out = Uint8List(32);
    final outBd = ByteData.sublistView(out);
    outBd.setUint32(0, h0, Endian.big);
    outBd.setUint32(4, h1, Endian.big);
    outBd.setUint32(8, h2, Endian.big);
    outBd.setUint32(12, h3, Endian.big);
    outBd.setUint32(16, h4, Endian.big);
    outBd.setUint32(20, h5, Endian.big);
    outBd.setUint32(24, h6, Endian.big);
    outBd.setUint32(28, h7, Endian.big);
    return out;
  }

  // -------------------------------------------------------------------------
  // RFC 2104 HMAC-SHA256
  // -------------------------------------------------------------------------
  static Uint8List hmacSha256(Uint8List key, Uint8List message) {
    final k = Uint8List(64);
    if (key.length > 64) {
      k.setAll(0, sha256(key));
    } else {
      k.setAll(0, key);
    }
    final inner = Uint8List(64 + message.length);
    final outer = Uint8List(64 + 32);
    for (int i = 0; i < 64; i++) {
      inner[i] = k[i] ^ 0x36;
      outer[i] = k[i] ^ 0x5c;
    }
    inner.setAll(64, message);
    outer.setAll(64, sha256(inner));
    return sha256(outer);
  }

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
  // RFC 8439 ChaCha20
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
