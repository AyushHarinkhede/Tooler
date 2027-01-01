import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/task_model.dart';
import '../models/counter_model.dart';
import '../models/calc_history_model.dart';
import '../models/calendar_event_model.dart';
import '../theme/stationery_theme.dart';
import 'security_service.dart';
import 'widget_service.dart';

class StorageService {
  static final StorageService _instance = StorageService._internal();
  factory StorageService() => _instance;
  StorageService._internal();

  static const String keyTasks = 'tooler_tasks';
  static const String keyTasksChecksum = 'tooler_tasks_checksum';
  static const String keyCalendarEvents = 'tooler_calendar_events';
  static const String keyCalendarEventsChecksum = 'tooler_calendar_events_checksum';
  static const String keyCalendarIntlNotifications = 'tooler_calendar_intl_notifications';
  static const String keyCounters = 'tooler_counters';
  static const String keyCountersChecksum = 'tooler_counters_checksum';
  static const String keyCalcHistory = 'tooler_calc_history';
  static const String keyCalcHistoryChecksum = 'tooler_calc_history_checksum';
  static const String keyCalcState = 'tooler_calc_state';
  static const String keyCalcStateChecksum = 'tooler_calc_state_checksum';
  static const String keyThemeMode = 'tooler_theme_mode';
  static const String keyIsDarkMode = 'tooler_is_dark_mode';
  static const String keyAccentColor = 'tooler_accent_color';
  static const String keyUseMaterialYou = 'tooler_use_material_you';
  static const String keySoundEnabled = 'tooler_sound_enabled';
  static const String keyHapticsEnabled = 'tooler_haptics_enabled';
  static const String keyToolOrder = 'tooler_tool_order_v1';
  static const String keyHiddenToolIds = 'tooler_hidden_tool_ids_v1';
  static const String keyPinnedToolIds = 'tooler_pinned_tool_ids_v1';
  static const String keyRecentToolIds = 'tooler_recent_tool_ids_v1';
  static const String keyNotificationsEnabled = 'tooler_notifications_enabled';
  static const String keyTamperProtection = 'tooler_tamper_protection_enabled';

  // Background Timer State
  static const String keyTimerRunning = 'tooler_timer_running';
  static const String keyTimerTargetEpoch = 'tooler_timer_target_epoch';
  static const String keyTimerInitialSecs = 'tooler_timer_initial_secs';

  // Background Stopwatch State
  static const String keyStopwatchRunning = 'tooler_stopwatch_running';
  static const String keyStopwatchStartEpoch = 'tooler_stopwatch_start_epoch';
  static const String keyStopwatchElapsedMs = 'tooler_stopwatch_elapsed_ms';
  static const String keyStopwatchLaps = 'tooler_stopwatch_laps';
  static const String keyAlarms = 'tooler_alarms';
  static const String keyAlarmsChecksum = 'tooler_alarms_checksum';
  static const String keyLegacyDefaultAlarmsPurged =
      'tooler_legacy_default_alarms_purged_v1';
  static const String keyCustomAlarmSounds = 'tooler_custom_alarm_sounds';
  static const String keyWorldClocks = 'tooler_world_clocks_v1';
  static const String keyWorldClocksChecksum = 'tooler_world_clocks_checksum';
  static const String keyNfcHistory = 'tooler_nfc_history_v1';
  static const String keyNfcSavedMessages = 'tooler_nfc_saved_messages_v1';
  static const String keyNfcSavedMessagesChecksum =
      'tooler_nfc_saved_messages_checksum';
  static const String keyNfcTasks = 'tooler_nfc_tasks_v1';
  static const String keyNfcTasksChecksum = 'tooler_nfc_tasks_checksum';
  static const String keyIrSavedRemotes = 'tooler_ir_saved_remotes_v1';
  static const String keyIrSavedRemotesChecksum =
      'tooler_ir_saved_remotes_checksum';
  static const String keyIrBackendConfig = 'tooler_ir_backend_config_v1';
  static const String keyOnboardingCompleted = 'tooler_onboarding_completed_v1';
  static const String keyOnboardingRestarted = 'tooler_onboarding_restarted_v1';

  static const List<({String dataKey, String checksumKey, String namespace})>
      _protectedStores = [
    (dataKey: keyTasks, checksumKey: keyTasksChecksum, namespace: 'tasks'),
    (
      dataKey: keyCalendarEvents,
      checksumKey: keyCalendarEventsChecksum,
      namespace: 'calendarEvents',
    ),
    (
      dataKey: keyCounters,
      checksumKey: keyCountersChecksum,
      namespace: 'counters',
    ),
    (
      dataKey: keyCalcHistory,
      checksumKey: keyCalcHistoryChecksum,
      namespace: 'calcHistory',
    ),
    (
      dataKey: keyCalcState,
      checksumKey: keyCalcStateChecksum,
      namespace: 'calcState',
    ),
    (dataKey: keyAlarms, checksumKey: keyAlarmsChecksum, namespace: 'alarms'),
    (
      dataKey: keyWorldClocks,
      checksumKey: keyWorldClocksChecksum,
      namespace: 'worldClocks',
    ),
    (
      dataKey: keyNfcSavedMessages,
      checksumKey: keyNfcSavedMessagesChecksum,
      namespace: 'nfcSavedMessages',
    ),
    (
      dataKey: keyNfcTasks,
      checksumKey: keyNfcTasksChecksum,
      namespace: 'nfcTasks',
    ),
    (
      dataKey: keyIrSavedRemotes,
      checksumKey: keyIrSavedRemotesChecksum,
      namespace: 'irSavedRemotes',
    ),
  ];

  Future<bool> loadOnboardingCompleted() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(keyOnboardingCompleted) ?? false;
  }

  Future<void> setOnboardingCompleted(bool completed) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(keyOnboardingCompleted, completed);
    if (completed) {
      await prefs.setBool(keyOnboardingRestarted, false);
    }
  }

  Future<bool> loadOnboardingRestarted() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(keyOnboardingRestarted) ?? false;
  }

  Future<void> setOnboardingRestarted(bool restarted) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(keyOnboardingRestarted, restarted);
  }

  Future<bool> loadTamperProtection() async {
    final prefs = await SharedPreferences.getInstance();
    await SecurityService().syncFromPrefs(prefs);
    return prefs.getBool(keyTamperProtection) ?? true;
  }

  Future<void> saveTamperProtection(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(keyTamperProtection, enabled);
    await SecurityService().syncFromPrefs(prefs);
    await SecurityService().setAppShieldEnabled(enabled);
    if (enabled) {
      await verifyAndResealAll();
    }
  }

  Future<String?> _readProtectedString(
    SharedPreferences prefs, {
    required String dataKey,
    required String checksumKey,
    required String namespace,
  }) async {
    final str = prefs.getString(dataKey);
    if (str == null || str.isEmpty) {
      return null;
    }
    final sec = SecurityService();
    await sec.syncFromPrefs(prefs);
    final checksum = prefs.getString(checksumKey);
    if (!sec.verifyIntegrity(
      content: str,
      storedChecksum: checksum,
      namespace: namespace,
    )) {
      return null;
    }
    if (sec.tamperProtectionEnabled && sec.needsChecksumUpgrade(checksum)) {
      final upgraded = sec.generateIntegrityChecksum(str, namespace: namespace);
      await prefs.setString(checksumKey, upgraded);
    }
    return str;
  }

  Future<void> _writeProtectedString(
    SharedPreferences prefs, {
    required String dataKey,
    required String checksumKey,
    required String namespace,
    required String value,
  }) async {
    final sec = SecurityService();
    await sec.syncFromPrefs(prefs);
    final checksum = sec.generateIntegrityChecksum(value, namespace: namespace);
    await prefs.setString(dataKey, value);
    await prefs.setString(checksumKey, checksum);
    sec.clearTamperAlerts(namespace);
  }

  /// Audits all protected local stores, upgrading legacy FNV-1a tags and
  /// sealing missing tags with per-install HMAC-SHA256 checksums.
  Future<IntegrityAuditReport> verifyAndResealAll() async {
    final prefs = await SharedPreferences.getInstance();
    final sec = SecurityService();
    await sec.syncFromPrefs(prefs);
    final now = DateTime.now();
    int checked = 0;
    int upgraded = 0;
    int resealed = 0;
    final tampered = <String>[];

    for (final store in _protectedStores) {
      final raw = prefs.getString(store.dataKey);
      if (raw == null || raw.isEmpty) continue;
      checked++;
      final stored = prefs.getString(store.checksumKey);
      if (stored == null || stored.isEmpty) {
        final fresh = sec.generateIntegrityChecksum(
          raw,
          namespace: store.namespace,
        );
        await prefs.setString(store.checksumKey, fresh);
        resealed++;
        continue;
      }

      final ok = sec.verifyIntegrity(
        content: raw,
        storedChecksum: stored,
        namespace: store.namespace,
      );
      if (!ok) {
        tampered.add(store.namespace);
      } else if (sec.needsChecksumUpgrade(stored)) {
        final fresh = sec.generateIntegrityChecksum(
          raw,
          namespace: store.namespace,
        );
        await prefs.setString(store.checksumKey, fresh);
        upgraded++;
      }
    }

    sec.lastIntegrityCheckAt = now;
    return IntegrityAuditReport(
      protectionEnabled: sec.tamperProtectionEnabled,
      checkedStores: checked,
      upgradedStores: upgraded,
      resealedStores: resealed,
      tamperedStores: tampered,
      checkedAt: now,
    );
  }

  Future<bool> loadSoundEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(keySoundEnabled) ?? true;
  }

  Future<void> saveSoundEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(keySoundEnabled, enabled);
  }

  Future<bool> loadHapticsEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(keyHapticsEnabled) ?? true;
  }

  Future<void> saveHapticsEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(keyHapticsEnabled, enabled);
  }

  Future<List<TaskItem>> loadTasks() async {
    final prefs = await SharedPreferences.getInstance();
    final str = await _readProtectedString(
      prefs,
      dataKey: keyTasks,
      checksumKey: keyTasksChecksum,
      namespace: 'tasks',
    );
    if (str == null) return [];
    try {
      final List decoded = jsonDecode(str);
      return decoded.map((e) => TaskItem.fromJson(e)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveTasks(List<TaskItem> tasks) async {
    final prefs = await SharedPreferences.getInstance();
    final str = jsonEncode(tasks.map((e) => e.toJson()).toList());
    await _writeProtectedString(
      prefs,
      dataKey: keyTasks,
      checksumKey: keyTasksChecksum,
      namespace: 'tasks',
      value: str,
    );
    WidgetService().syncTasksToNative();
  }

  Future<bool> loadCalendarIntlNotifications() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(keyCalendarIntlNotifications) ?? true;
  }

  Future<void> saveCalendarIntlNotifications(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(keyCalendarIntlNotifications, enabled);
  }

  Future<List<CalendarEventModel>> loadCalendarEvents() async {
    final prefs = await SharedPreferences.getInstance();
    final str = await _readProtectedString(
      prefs,
      dataKey: keyCalendarEvents,
      checksumKey: keyCalendarEventsChecksum,
      namespace: 'calendarEvents',
    );
    if (str == null) return [];
    try {
      final List decoded = jsonDecode(str);
      return decoded.map((e) => CalendarEventModel.fromJson(e)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveCalendarEvents(List<CalendarEventModel> events) async {
    final prefs = await SharedPreferences.getInstance();
    final str = jsonEncode(events.map((e) => e.toJson()).toList());
    await _writeProtectedString(
      prefs,
      dataKey: keyCalendarEvents,
      checksumKey: keyCalendarEventsChecksum,
      namespace: 'calendarEvents',
      value: str,
    );
  }

  Future<List<CounterItem>> loadCounters() async {
    final prefs = await SharedPreferences.getInstance();
    final str = await _readProtectedString(
      prefs,
      dataKey: keyCounters,
      checksumKey: keyCountersChecksum,
      namespace: 'counters',
    );
    if (str == null) return [];
    try {
      final List decoded = jsonDecode(str);
      final list = decoded.map((e) => CounterItem.fromJson(e)).toList();
      // Purge legacy auto-seeded dummy items if user never added anything custom
      if (list.length == 2 &&
          list.any((c) => c.name == "Water Glasses" && c.id == 1) &&
          list.any((c) => c.name == "Productivity Sprints" && c.id == 2)) {
        await saveCounters([]);
        return [];
      }
      return list;
    } catch (_) {
      return [];
    }
  }

  Future<void> saveCounters(List<CounterItem> counters) async {
    final prefs = await SharedPreferences.getInstance();
    final str = jsonEncode(counters.map((e) => e.toJson()).toList());
    await _writeProtectedString(
      prefs,
      dataKey: keyCounters,
      checksumKey: keyCountersChecksum,
      namespace: 'counters',
      value: str,
    );
    WidgetService().syncCountersToNative();
  }

  Future<List<CalcHistoryItem>> loadCalcHistory() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      await prefs.reload();
    } catch (_) {}
    final str = await _readProtectedString(
      prefs,
      dataKey: keyCalcHistory,
      checksumKey: keyCalcHistoryChecksum,
      namespace: 'calcHistory',
    );
    if (str == null) return [];
    try {
      final List decoded = jsonDecode(str);
      return decoded.map((e) => CalcHistoryItem.fromJson(e)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveCalcHistory(List<CalcHistoryItem> history) async {
    final prefs = await SharedPreferences.getInstance();
    final str = jsonEncode(history.map((e) => e.toJson()).toList());
    await _writeProtectedString(
      prefs,
      dataKey: keyCalcHistory,
      checksumKey: keyCalcHistoryChecksum,
      namespace: 'calcHistory',
      value: str,
    );
  }

  Future<Map<String, dynamic>?> loadCalculatorState() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      await prefs.reload();
    } catch (_) {}
    final str = await _readProtectedString(
      prefs,
      dataKey: keyCalcState,
      checksumKey: keyCalcStateChecksum,
      namespace: 'calcState',
    );
    if (str == null) return null;
    try {
      final decoded = jsonDecode(str);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    return null;
  }

  Future<void> saveCalculatorState(Map<String, dynamic> state) async {
    final prefs = await SharedPreferences.getInstance();
    final str = jsonEncode(state);
    await _writeProtectedString(
      prefs,
      dataKey: keyCalcState,
      checksumKey: keyCalcStateChecksum,
      namespace: 'calcState',
      value: str,
    );
  }

  Future<void> clearCalculatorState() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(keyCalcState);
    await prefs.remove(keyCalcStateChecksum);
  }

  Future<bool> loadUseMaterialYou() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey(keyUseMaterialYou)) {
      return prefs.getBool(keyUseMaterialYou) ?? false;
    }
    // Fresh installs default to Android's system Material You palette;
    // existing installs with a previously saved custom accent keep it.
    return !prefs.containsKey(keyAccentColor);
  }

  Future<void> saveUseMaterialYou(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(keyUseMaterialYou, enabled);
  }

  Future<StationeryTheme> loadTheme() async {
    final prefs = await SharedPreferences.getInstance();
    final isDark = prefs.getBool(keyIsDarkMode) ?? false;
    final accentName = prefs.getString(keyAccentColor) ?? 'lilac';
    final useMaterialYou = await loadUseMaterialYou();

    ToolerAccent accent = ToolerAccent.lilac;
    for (final a in ToolerAccent.values) {
      if (a.name == accentName) {
        accent = a;
        break;
      }
    }

    MaterialYouPalette? materialYouPalette;
    if (useMaterialYou) {
      materialYouPalette =
          await WidgetService().getMaterialYouPalette(isDark: isDark);
    }

    return StationeryTheme.custom(
      isDark: isDark,
      accent: accent,
      useMaterialYou: useMaterialYou,
      materialYouPalette: materialYouPalette,
    );
  }

  Future<void> saveTheme(
    bool isDark,
    ToolerAccent accent, {
    bool? useMaterialYou,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(keyIsDarkMode, isDark);
    await prefs.setString(keyAccentColor, accent.name);
    if (useMaterialYou != null) {
      await prefs.setBool(keyUseMaterialYou, useMaterialYou);
    }
  }

  Future<StationeryThemeMode> loadThemeMode() async {
    final theme = await loadTheme();
    return theme.mode;
  }

  Future<void> saveThemeMode(StationeryThemeMode mode) async {
    final isDark = mode == StationeryThemeMode.blueprintChalkboard;
    final accent = mode == StationeryThemeMode.neonHighlighter ? ToolerAccent.rose : ToolerAccent.lilac;
    await saveTheme(isDark, accent);
  }

  Future<List<String>> loadToolOrder() async {
    final prefs = await SharedPreferences.getInstance();
    return List<String>.from(prefs.getStringList(keyToolOrder) ?? const []);
  }

  Future<void> saveToolOrder(List<String> order) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(keyToolOrder, order);
  }

  Future<List<String>> loadHiddenToolIds() async {
    final prefs = await SharedPreferences.getInstance();
    return List<String>.from(prefs.getStringList(keyHiddenToolIds) ?? const []);
  }

  Future<void> saveHiddenToolIds(List<String> ids) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(keyHiddenToolIds, ids.toSet().toList());
  }

  Future<List<String>> loadPinnedToolIds() async {
    final prefs = await SharedPreferences.getInstance();
    return List<String>.from(prefs.getStringList(keyPinnedToolIds) ?? const []);
  }

  Future<void> savePinnedToolIds(List<String> ids) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(keyPinnedToolIds, ids.toSet().toList());
  }

  Future<List<String>> loadRecentToolIds() async {
    final prefs = await SharedPreferences.getInstance();
    return List<String>.from(prefs.getStringList(keyRecentToolIds) ?? const []);
  }

  Future<void> saveRecentToolIds(List<String> ids) async {
    final prefs = await SharedPreferences.getInstance();
    final unique = <String>[];
    for (final id in ids) {
      if (!unique.contains(id)) unique.add(id);
      if (unique.length >= 8) break;
    }
    await prefs.setStringList(keyRecentToolIds, unique);
  }

  static const String keyHomeClockConfig = 'tooler_home_clock_config_v1';

  Future<Map<String, dynamic>> loadHomeClockConfigMap() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(keyHomeClockConfig);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          return Map<String, dynamic>.from(decoded);
        }
      }
    } catch (_) {}
    return const {};
  }

  Future<void> saveHomeClockConfigMap(Map<String, dynamic> config) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(keyHomeClockConfig, jsonEncode(config));
    } catch (_) {}
  }

  Future<bool> loadNotificationsEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(keyNotificationsEnabled) ?? true;
  }

  Future<void> saveNotificationsEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(keyNotificationsEnabled, enabled);
  }

  // --- Background Timer Persistence ---
  Future<void> saveTimerState({
    required bool isRunning,
    required int targetEpochMs,
    required int initialSeconds,
    int remainingSeconds = 0,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(keyTimerRunning, isRunning);
    await prefs.setInt(keyTimerTargetEpoch, targetEpochMs);
    await prefs.setInt(keyTimerInitialSecs, initialSeconds);
    await prefs.setInt('timer_remaining_secs', remainingSeconds);
  }

  Future<Map<String, dynamic>> loadTimerState() async {
    final prefs = await SharedPreferences.getInstance();
    return {
      'isRunning': prefs.getBool(keyTimerRunning) ?? false,
      'targetEpochMs': prefs.getInt(keyTimerTargetEpoch) ?? 0,
      'initialSeconds': prefs.getInt(keyTimerInitialSecs) ?? 300,
      'remainingSeconds': prefs.getInt('timer_remaining_secs') ?? 0,
    };
  }

  Future<void> clearTimerState() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(keyTimerRunning);
    await prefs.remove(keyTimerTargetEpoch);
    await prefs.remove('timer_remaining_secs');
  }

  // --- Background Stopwatch Persistence ---
  Future<void> saveStopwatchState({
    required bool isRunning,
    required int startEpochMs,
    required int elapsedMs,
    List<String> laps = const [],
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(keyStopwatchRunning, isRunning);
    await prefs.setInt(keyStopwatchStartEpoch, startEpochMs);
    await prefs.setInt(keyStopwatchElapsedMs, elapsedMs);
    await prefs.setStringList(keyStopwatchLaps, laps);
  }

  Future<Map<String, dynamic>> loadStopwatchState() async {
    final prefs = await SharedPreferences.getInstance();
    return {
      'isRunning': prefs.getBool(keyStopwatchRunning) ?? false,
      'startEpochMs': prefs.getInt(keyStopwatchStartEpoch) ?? 0,
      'elapsedMs': prefs.getInt(keyStopwatchElapsedMs) ?? 0,
      'laps': prefs.getStringList(keyStopwatchLaps) ?? <String>[],
    };
  }

  Future<void> clearStopwatchState() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(keyStopwatchRunning);
    await prefs.remove(keyStopwatchStartEpoch);
    await prefs.remove(keyStopwatchElapsedMs);
    await prefs.remove(keyStopwatchLaps);
  }

  Future<List<Map<String, dynamic>>> loadAlarms() async {
    final prefs = await SharedPreferences.getInstance();
    final jsonStr = await _readProtectedString(
      prefs,
      dataKey: keyAlarms,
      checksumKey: keyAlarmsChecksum,
      namespace: 'alarms',
    );
    final bool legacyPurged =
        prefs.getBool(keyLegacyDefaultAlarmsPurged) ?? false;

    if (jsonStr == null || jsonStr.isEmpty) {
      if (!legacyPurged) {
        await prefs.setBool(keyLegacyDefaultAlarmsPurged, true);
      }
      return [];
    }
    try {
      final List<dynamic> list = jsonDecode(jsonStr);
      final alarms = list.map((e) => Map<String, dynamic>.from(e as Map)).toList();

      // One-time cleanup: strip legacy auto-seeded default_1 / default_2 alarms
      if (!legacyPurged) {
        final cleaned = alarms.where((a) {
          final id = a['id']?.toString() ?? '';
          return id != 'default_1' && id != 'default_2';
        }).toList();
        if (cleaned.length != alarms.length) {
          await _writeProtectedString(
            prefs,
            dataKey: keyAlarms,
            checksumKey: keyAlarmsChecksum,
            namespace: 'alarms',
            value: jsonEncode(cleaned),
          );
        }
        await prefs.setBool(keyLegacyDefaultAlarmsPurged, true);
        return cleaned;
      }

      return alarms;
    } catch (_) {
      return [];
    }
  }

  Future<void> saveAlarms(List<Map<String, dynamic>> alarms) async {
    final prefs = await SharedPreferences.getInstance();
    final jsonStr = jsonEncode(alarms);
    await _writeProtectedString(
      prefs,
      dataKey: keyAlarms,
      checksumKey: keyAlarmsChecksum,
      namespace: 'alarms',
      value: jsonStr,
    );
  }

  Future<List<Map<String, String>>> loadCustomAlarmSounds() async {
    final prefs = await SharedPreferences.getInstance();
    final jsonStr = prefs.getString(keyCustomAlarmSounds);
    if (jsonStr == null || jsonStr.isEmpty) return [];
    try {
      final List<dynamic> list = jsonDecode(jsonStr);
      return list
          .whereType<Map>()
          .map((e) => e.map((k, v) => MapEntry(k.toString(), v.toString())))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveCustomAlarmSounds(List<Map<String, String>> sounds) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(keyCustomAlarmSounds, jsonEncode(sounds));
  }

  Future<List<Map<String, dynamic>>> loadWorldClocks() async {
    final prefs = await SharedPreferences.getInstance();
    final jsonStr = await _readProtectedString(
      prefs,
      dataKey: keyWorldClocks,
      checksumKey: keyWorldClocksChecksum,
      namespace: 'worldClocks',
    );
    if (jsonStr == null || jsonStr.isEmpty) return [];
    try {
      final List<dynamic> list = jsonDecode(jsonStr);
      return list.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveWorldClocks(List<Map<String, dynamic>> clocks) async {
    final prefs = await SharedPreferences.getInstance();
    await _writeProtectedString(
      prefs,
      dataKey: keyWorldClocks,
      checksumKey: keyWorldClocksChecksum,
      namespace: 'worldClocks',
      value: jsonEncode(clocks),
    );
  }

  Future<List<Map<String, dynamic>>> _loadJsonMapList(
    String key, {
    String? checksumKey,
    String? namespace,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final String? jsonStr = checksumKey != null && namespace != null
        ? await _readProtectedString(
            prefs,
            dataKey: key,
            checksumKey: checksumKey,
            namespace: namespace,
          )
        : prefs.getString(key);
    if (jsonStr == null || jsonStr.isEmpty) return [];
    try {
      final List<dynamic> list = jsonDecode(jsonStr);
      return list.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveJsonMapList(
    String key,
    List<Map<String, dynamic>> items, {
    String? checksumKey,
    String? namespace,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(items);
    if (checksumKey != null && namespace != null) {
      await _writeProtectedString(
        prefs,
        dataKey: key,
        checksumKey: checksumKey,
        namespace: namespace,
        value: encoded,
      );
    } else {
      await prefs.setString(key, encoded);
    }
  }

  Future<List<Map<String, dynamic>>> loadNfcHistory() => _loadJsonMapList(keyNfcHistory);
  Future<void> saveNfcHistory(List<Map<String, dynamic>> items) =>
      _saveJsonMapList(keyNfcHistory, items);

  Future<List<Map<String, dynamic>>> loadNfcSavedMessages() => _loadJsonMapList(
        keyNfcSavedMessages,
        checksumKey: keyNfcSavedMessagesChecksum,
        namespace: 'nfcSavedMessages',
      );
  Future<void> saveNfcSavedMessages(List<Map<String, dynamic>> items) =>
      _saveJsonMapList(
        keyNfcSavedMessages,
        items,
        checksumKey: keyNfcSavedMessagesChecksum,
        namespace: 'nfcSavedMessages',
      );

  Future<List<Map<String, dynamic>>> loadNfcTasks() => _loadJsonMapList(
        keyNfcTasks,
        checksumKey: keyNfcTasksChecksum,
        namespace: 'nfcTasks',
      );
  Future<void> saveNfcTasks(List<Map<String, dynamic>> items) => _saveJsonMapList(
        keyNfcTasks,
        items,
        checksumKey: keyNfcTasksChecksum,
        namespace: 'nfcTasks',
      );

  Future<List<Map<String, dynamic>>> loadIrSavedRemotes() => _loadJsonMapList(
        keyIrSavedRemotes,
        checksumKey: keyIrSavedRemotesChecksum,
        namespace: 'irSavedRemotes',
      );
  Future<void> saveIrSavedRemotes(List<Map<String, dynamic>> items) =>
      _saveJsonMapList(
        keyIrSavedRemotes,
        items,
        checksumKey: keyIrSavedRemotesChecksum,
        namespace: 'irSavedRemotes',
      );

  Future<Map<String, dynamic>?> loadIrBackendConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(keyIrBackendConfig);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  Future<void> saveIrBackendConfig(Map<String, dynamic> config) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(keyIrBackendConfig, jsonEncode(config));
  }

  Future<void> clearAllData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(keyTasks);
    await prefs.remove(keyTasksChecksum);
    await prefs.remove(keyCounters);
    await prefs.remove(keyCountersChecksum);
    await prefs.remove(keyCalcHistory);
    await prefs.remove(keyCalcHistoryChecksum);
    await clearCalculatorState();
    await clearTimerState();
    await clearStopwatchState();
    SecurityService().clearTamperAlerts('tasks');
    SecurityService().clearTamperAlerts('counters');
    SecurityService().clearTamperAlerts('calcHistory');
    SecurityService().clearTamperAlerts('calcState');
  }
}
