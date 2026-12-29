import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/stationery_theme.dart';

class WidgetSystemColors {
  final Color cardBg;
  final Color bubbleBg;
  final Color primary;
  final Color ink;
  final Color border;
  final bool isDark;

  const WidgetSystemColors({
    required this.cardBg,
    required this.bubbleBg,
    required this.primary,
    required this.ink,
    required this.border,
    required this.isDark,
  });
}

class WidgetPlacementStatus {
  final Map<String, int> counts;
  final int lastSyncMs;

  const WidgetPlacementStatus({
    this.counts = const {},
    this.lastSyncMs = 0,
  });

  int countFor(String ratio) => counts[ratio] ?? 0;
  bool isPlaced(String ratio) => countFor(ratio) > 0;
  int get totalPlaced => counts.values.fold(0, (a, b) => a + b);

  String get formattedLastSync {
    if (lastSyncMs <= 0) return 'Not synced yet';
    final syncTime = DateTime.fromMillisecondsSinceEpoch(lastSyncMs);
    final diff = DateTime.now().difference(syncTime);
    if (diff.inSeconds < 60) return 'Synced just now';
    if (diff.inMinutes < 60) return 'Synced ${diff.inMinutes}m ago';
    if (diff.inHours < 24) return 'Synced ${diff.inHours}h ago';
    final mm = syncTime.month.toString().padLeft(2, '0');
    final dd = syncTime.day.toString().padLeft(2, '0');
    return 'Synced $mm/$dd';
  }
}

class WidgetService {
  static final WidgetService _instance = WidgetService._internal();
  factory WidgetService() => _instance;
  WidgetService._internal();

  static const MethodChannel _channel = MethodChannel('com.tooler.tooler/widgets');

  static const String _keyColorMode = 'tooler_widget_color_mode'; // 'app' or 'system'
  static const String _keyFavToolId = 'tooler_widget_fav_tool_id';
  static const String _keySelectedRatio = 'tooler_widget_selected_ratio'; // '4x1', 'clock', 'tasks', 'steps', '2x2', or '1x1'
  static const String _keyCounterId = 'tooler_widget_counter_id';
  static const String _keyCounterName = 'tooler_widget_counter_name';
  static const String _keyCounterValue = 'tooler_widget_counter_value';
  static const String _keyCounterStep = 'tooler_widget_counter_step';

  // Clock Home Screen Widget preferences
  static const String _keyClockStyle = 'tooler_widget_clock_style'; // 'circular' or 'digital'
  static const String _keyClockShowDate = 'tooler_widget_clock_show_date';
  static const String _keyClockShowWeather = 'tooler_widget_clock_show_weather';
  static const String _keyClockShowSteps = 'tooler_widget_clock_show_steps';
  static const String _keyClockShowCurrency = 'tooler_widget_clock_show_currency';
  static const String _keyClockDialMarkers = 'tooler_widget_clock_dial_markers'; // 'ticks', 'dots', 'numbers', 'roman'
  static const String _keyClockShowDayWindow = 'tooler_widget_clock_show_day_window';
  static const String _keyClockShowDateWindow = 'tooler_widget_clock_show_date_window';
  static const String _keyClockWindowPosition = 'tooler_widget_clock_window_position'; // '3oclock' or '12_6'
  static const String _keyClockShowDayNightPhase = 'tooler_widget_clock_show_day_night_phase';

  static const List<String> allRatios = [
    '4x1',
    'tasks',
    'steps',
    '2x2',
    'clock',
    '1x1',
    'weather',
    'power',
  ];

  static String _colorModeKeyFor(String ratio) =>
      'tooler_widget_color_mode_${ratio.trim().toLowerCase()}';

  // Battery Home Screen Widget preferences
  static const String _keyPowerShowTemp = 'tooler_widget_power_show_temp';
  static const String _keyPowerShowVoltage = 'tooler_widget_power_show_voltage';
  static const String _keyPowerShowStatus = 'tooler_widget_power_show_status';

  String _colorMode = 'app';
  final Map<String, String> _colorModes = {
    for (final r in allRatios) r: 'app',
  };
  String _favToolId = 'calc';
  String _selectedRatio = '4x1';
  int? _counterId;
  String _counterName = 'Tally Counter';
  int _counterValue = 0;
  int _counterStep = 1;
  String _clockStyle = 'circular';
  bool _clockShowDate = true;
  bool _clockShowWeather = true;
  bool _clockShowSteps = true;
  bool _clockShowCurrency = true;
  String _clockDialMarkers = 'ticks';
  bool _clockShowDayWindow = false;
  bool _clockShowDateWindow = false;
  String _clockWindowPosition = '3oclock';
  bool _clockShowDayNightPhase = false;
  bool _powerShowTemp = true;
  bool _powerShowVoltage = true;
  bool _powerShowStatus = true;

  String colorModeFor(String ratio) =>
      _colorModes[ratio.trim().toLowerCase()] ?? _colorMode;
  Map<String, String> get colorModes => Map<String, String>.unmodifiable(_colorModes);
  String get colorMode => colorModeFor(_selectedRatio);
  String get favToolId => _favToolId;
  String get selectedRatio => _selectedRatio;
  int? get counterId => _counterId;
  String get counterName => _counterName;
  int get counterValue => _counterValue;
  int get counterStep => _counterStep;
  String get clockStyle => _clockStyle;
  bool get clockShowDate => _clockShowDate;
  bool get clockShowWeather => _clockShowWeather;
  bool get clockShowSteps => _clockShowSteps;
  bool get clockShowCurrency => _clockShowCurrency;
  String get clockDialMarkers => _clockDialMarkers;
  bool get clockShowDayWindow => _clockShowDayWindow;
  bool get clockShowDateWindow => _clockShowDateWindow;
  String get clockWindowPosition => _clockWindowPosition;
  bool get clockShowDayNightPhase => _clockShowDayNightPhase;
  bool get powerShowTemp => _powerShowTemp;
  bool get powerShowVoltage => _powerShowVoltage;
  bool get powerShowStatus => _powerShowStatus;

  void Function(String toolId)? _onLaunchCallback;

  Future<void> init({
    required StationeryTheme theme,
    void Function(String toolId)? onWidgetLaunch,
  }) async {
    _onLaunchCallback = onWidgetLaunch;
    await loadPrefs();

    if (!kIsWeb && Platform.isAndroid) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onWidgetLaunch') {
          final String? toolId = call.arguments as String?;
          if (toolId != null && toolId.isNotEmpty) {
            _onLaunchCallback?.call(toolId);
          }
        }
      });

      // Push current theme & saved widget preferences to Android immediately
      await syncToNative(theme);

      // Check if app was cold-started by tapping a home screen widget
      try {
        final String? initialTool =
            await _channel.invokeMethod<String>('getInitialWidgetTool');
        if (initialTool != null && initialTool.isNotEmpty) {
          Future.delayed(const Duration(milliseconds: 220), () {
            _onLaunchCallback?.call(initialTool);
          });
        }
      } catch (e) {
        debugPrint('WidgetService getInitialWidgetTool error: $e');
      }
    }
  }

  Future<void> loadPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final legacyMode = prefs.getString(_keyColorMode) ?? 'app';
      _colorMode = (legacyMode == 'system') ? 'system' : 'app';
      for (final ratio in allRatios) {
        final raw = prefs.getString(_colorModeKeyFor(ratio));
        if (raw == 'app' || raw == 'system') {
          _colorModes[ratio] = raw ?? _colorMode;
        } else {
          _colorModes[ratio] = _colorMode;
        }
      }
      _favToolId = prefs.getString(_keyFavToolId) ?? 'calc';
      _selectedRatio = prefs.getString(_keySelectedRatio) ?? '4x1';
      _counterId = prefs.getInt(_keyCounterId);
      _counterName = prefs.getString(_keyCounterName) ?? 'Tally Counter';
      _counterValue = prefs.getInt(_keyCounterValue) ?? 0;
      _counterStep = prefs.getInt(_keyCounterStep) ?? 1;
      final style = prefs.getString(_keyClockStyle) ?? 'circular';
      _clockStyle = (style == 'digital') ? 'digital' : 'circular';
      _clockShowDate = prefs.getBool(_keyClockShowDate) ?? true;
      _clockShowWeather = prefs.getBool(_keyClockShowWeather) ?? true;
      _clockShowSteps = prefs.getBool(_keyClockShowSteps) ?? true;
      _clockShowCurrency = prefs.getBool(_keyClockShowCurrency) ?? true;
      final markers = prefs.getString(_keyClockDialMarkers) ?? 'ticks';
      _clockDialMarkers = const {'ticks', 'dots', 'numbers', 'roman'}.contains(markers)
          ? markers
          : 'ticks';
      _clockShowDayWindow = prefs.getBool(_keyClockShowDayWindow) ?? false;
      _clockShowDateWindow = prefs.getBool(_keyClockShowDateWindow) ?? false;
      final winPos = prefs.getString(_keyClockWindowPosition) ?? '3oclock';
      _clockWindowPosition = (winPos == '12_6') ? '12_6' : '3oclock';
      _clockShowDayNightPhase = prefs.getBool(_keyClockShowDayNightPhase) ?? false;
      _powerShowTemp = prefs.getBool(_keyPowerShowTemp) ?? true;
      _powerShowVoltage = prefs.getBool(_keyPowerShowVoltage) ?? true;
      _powerShowStatus = prefs.getBool(_keyPowerShowStatus) ?? true;
    } catch (_) {}
  }

  @visibleForTesting
  void resetForTest() {
    _colorMode = 'app';
    for (final ratio in allRatios) {
      _colorModes[ratio] = 'app';
    }
    _favToolId = 'calc';
    _selectedRatio = '4x1';
    _counterId = null;
    _counterName = 'Tally Counter';
    _counterValue = 0;
    _counterStep = 1;
    _clockStyle = 'circular';
    _clockShowDate = true;
    _clockShowWeather = true;
    _clockShowSteps = true;
    _clockShowCurrency = true;
    _clockDialMarkers = 'ticks';
    _clockShowDayWindow = false;
    _clockShowDateWindow = false;
    _clockWindowPosition = '3oclock';
    _clockShowDayNightPhase = false;
    _powerShowTemp = true;
    _powerShowVoltage = true;
    _powerShowStatus = true;
  }

  Future<void> syncCounterToNative({
    required int id,
    required String name,
    required int value,
    required int step,
    required StationeryTheme theme,
  }) async {
    _counterId = id;
    _counterName = name;
    _counterValue = value;
    _counterStep = step;

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_keyCounterId, id);
      await prefs.setString(_keyCounterName, name);
      await prefs.setInt(_keyCounterValue, value);
      await prefs.setInt(_keyCounterStep, step);
    } catch (_) {}

    await syncToNative(theme);
  }

  Future<void> saveConfig({
    required StationeryTheme theme,
    String? colorMode,
    String? colorModeRatio,
    Map<String, String>? colorModes,
    String? favToolId,
    String? selectedRatio,
    String? clockStyle,
    bool? clockShowDate,
    bool? clockShowWeather,
    bool? clockShowSteps,
    bool? clockShowCurrency,
    String? clockDialMarkers,
    bool? clockShowDayWindow,
    bool? clockShowDateWindow,
    String? clockWindowPosition,
    bool? clockShowDayNightPhase,
    bool? powerShowTemp,
    bool? powerShowVoltage,
    bool? powerShowStatus,
  }) async {
    if (selectedRatio != null) _selectedRatio = selectedRatio;
    if (colorModes != null) {
      colorModes.forEach((ratio, mode) {
        if (mode == 'app' || mode == 'system') {
          _colorModes[ratio.trim().toLowerCase()] = mode;
        }
      });
    }
    if (colorMode != null && (colorMode == 'app' || colorMode == 'system')) {
      final target = (colorModeRatio ?? selectedRatio ?? _selectedRatio)
          .trim()
          .toLowerCase();
      _colorModes[target] = colorMode;
    }
    if (favToolId != null) _favToolId = favToolId;
    if (clockStyle != null) {
      _clockStyle = (clockStyle == 'digital') ? 'digital' : 'circular';
    }
    if (clockShowDate != null) _clockShowDate = clockShowDate;
    if (clockShowWeather != null) _clockShowWeather = clockShowWeather;
    if (clockShowSteps != null) _clockShowSteps = clockShowSteps;
    if (clockShowCurrency != null) _clockShowCurrency = clockShowCurrency;
    if (clockDialMarkers != null &&
        const {'ticks', 'dots', 'numbers', 'roman'}.contains(clockDialMarkers)) {
      _clockDialMarkers = clockDialMarkers;
    }
    if (clockShowDayWindow != null) _clockShowDayWindow = clockShowDayWindow;
    if (clockShowDateWindow != null) _clockShowDateWindow = clockShowDateWindow;
    if (clockWindowPosition != null) {
      _clockWindowPosition = (clockWindowPosition == '12_6') ? '12_6' : '3oclock';
    }
    if (clockShowDayNightPhase != null) {
      _clockShowDayNightPhase = clockShowDayNightPhase;
    }
    if (powerShowTemp != null) _powerShowTemp = powerShowTemp;
    if (powerShowVoltage != null) _powerShowVoltage = powerShowVoltage;
    if (powerShowStatus != null) _powerShowStatus = powerShowStatus;

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyColorMode, _colorMode);
      for (final ratio in allRatios) {
        await prefs.setString(
          _colorModeKeyFor(ratio),
          _colorModes[ratio] ?? _colorMode,
        );
      }
      await prefs.setString(_keyFavToolId, _favToolId);
      await prefs.setString(_keySelectedRatio, _selectedRatio);
      await prefs.setString(_keyClockStyle, _clockStyle);
      await prefs.setBool(_keyClockShowDate, _clockShowDate);
      await prefs.setBool(_keyClockShowWeather, _clockShowWeather);
      await prefs.setBool(_keyClockShowSteps, _clockShowSteps);
      await prefs.setBool(_keyClockShowCurrency, _clockShowCurrency);
      await prefs.setString(_keyClockDialMarkers, _clockDialMarkers);
      await prefs.setBool(_keyClockShowDayWindow, _clockShowDayWindow);
      await prefs.setBool(_keyClockShowDateWindow, _clockShowDateWindow);
      await prefs.setString(_keyClockWindowPosition, _clockWindowPosition);
      await prefs.setBool(_keyClockShowDayNightPhase, _clockShowDayNightPhase);
      await prefs.setBool(_keyPowerShowTemp, _powerShowTemp);
      await prefs.setBool(_keyPowerShowVoltage, _powerShowVoltage);
      await prefs.setBool(_keyPowerShowStatus, _powerShowStatus);
    } catch (_) {}

    await syncToNative(theme);
  }

  Future<void> syncToNative(StationeryTheme theme) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('saveAndRefreshWidgets', {
        'colorMode': colorModeFor(_selectedRatio),
        'widgetColorModes': _colorModes,
        'favToolId': _favToolId,
        'counterId': _counterId ?? 0,
        'counterName': _counterName,
        'counterValue': _counterValue,
        'counterStep': _counterStep,
        'clockStyle': _clockStyle,
        'clockShowDate': _clockShowDate,
        'clockShowWeather': _clockShowWeather,
        'clockShowSteps': _clockShowSteps,
        'clockShowCurrency': _clockShowCurrency,
        'clockDialMarkers': _clockDialMarkers,
        'clockShowDayWindow': _clockShowDayWindow,
        'clockShowDateWindow': _clockShowDateWindow,
        'clockWindowPosition': _clockWindowPosition,
        'clockShowDayNightPhase': _clockShowDayNightPhase,
        'powerShowTemp': _powerShowTemp,
        'powerShowVoltage': _powerShowVoltage,
        'powerShowStatus': _powerShowStatus,
        'appCardBg': theme.cardBg.toARGB32(),
        'appBubble': theme.lavenderBubble.toARGB32(),
        'appPrimary': theme.primary.toARGB32(),
        'appText': theme.text.toARGB32(),
        'appBorder': theme.border.toARGB32(),
        'appIsDark': theme.isDark,
      });
    } catch (e) {
      debugPrint('WidgetService syncToNative error: $e');
    }
  }

  Future<void> syncClockToNative() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('refreshClockWidget');
    } catch (_) {}
  }

  Future<void> syncWeatherToNative() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('refreshWeatherWidget');
    } catch (_) {}
  }

  Future<void> syncStepsToNative() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('refreshStepWidget');
    } catch (_) {}
  }

  Future<void> syncTasksToNative() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('refreshTasksWidget');
    } catch (_) {}
  }

  Future<void> syncCountersToNative() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('refreshCounterWidget');
    } catch (_) {}
  }

  Future<void> syncPowerToNative() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('refreshPowerWidget');
    } catch (_) {}
  }

  Future<bool> pinWidgetToHomeScreen(String ratio, StationeryTheme theme) async {
    await syncToNative(theme);
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      final bool? ok = await _channel.invokeMethod<bool>('pinWidget', {
        'ratio': ratio,
      });
      return ok ?? false;
    } catch (e) {
      debugPrint('WidgetService pinWidget error: $e');
      return false;
    }
  }

  Future<WidgetPlacementStatus> getPlacementStatus() async {
    if (kIsWeb || !Platform.isAndroid) {
      return const WidgetPlacementStatus();
    }
    try {
      final dynamic raw = await _channel.invokeMethod('getWidgetPlacementStatus');
      if (raw is Map) {
        final rawCounts = raw['counts'];
        final counts = <String, int>{};
        if (rawCounts is Map) {
          rawCounts.forEach((k, v) {
            if (v is num) counts[k.toString()] = v.toInt();
          });
        }
        final lastSyncMs = (raw['lastSyncMs'] as num?)?.toInt() ?? 0;
        return WidgetPlacementStatus(counts: counts, lastSyncMs: lastSyncMs);
      }
    } catch (e) {
      debugPrint('WidgetService getPlacementStatus error: $e');
    }
    return const WidgetPlacementStatus();
  }

  Future<MaterialYouPalette> getMaterialYouPalette({required bool isDark}) async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final dynamic raw = await _channel.invokeMethod('getMaterialYouTheme', {
          'isDark': isDark,
        });
        if (raw is Map) {
          return MaterialYouPalette(
            bg: Color((raw['bg'] as num).toInt()),
            cardBg: Color((raw['cardBg'] as num).toInt()),
            border: Color((raw['border'] as num).toInt()),
            text: Color((raw['text'] as num).toInt()),
            textSecondary: Color((raw['textSecondary'] as num).toInt()),
            primary: Color((raw['primary'] as num).toInt()),
            primaryDark: Color((raw['primaryDark'] as num).toInt()),
            secondary: Color((raw['secondary'] as num).toInt()),
            accent: Color((raw['accent'] as num).toInt()),
            swatch: Color((raw['swatch'] as num).toInt()),
            lavenderCard: Color((raw['lavenderCard'] as num).toInt()),
            lavenderBubble: Color((raw['lavenderBubble'] as num).toInt()),
            characterBg: Color((raw['characterBg'] as num).toInt()),
            isNativeSupported: raw['isNativeSupported'] == true,
          );
        }
      } catch (_) {}
    }
    return MaterialYouPalette.fallback(isDark: isDark);
  }

  Future<WidgetSystemColors> getSystemColors(StationeryTheme fallback) async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final dynamic raw = await _channel.invokeMethod('getSystemWidgetColors');
        if (raw is Map) {
          return WidgetSystemColors(
            cardBg: Color((raw['cardBg'] as num).toInt()),
            bubbleBg: Color((raw['bubbleBg'] as num).toInt()),
            primary: Color((raw['primary'] as num).toInt()),
            ink: Color((raw['ink'] as num).toInt()),
            border: Color((raw['border'] as num).toInt()),
            isDark: raw['isDark'] == true,
          );
        }
      } catch (_) {}
    }
    return WidgetSystemColors(
      cardBg: fallback.isDark ? const Color(0xFF1C1B1F) : const Color(0xFFFFFBFE),
      bubbleBg: fallback.isDark ? const Color(0xFF2E2C36) : const Color(0xFFEDE7F6),
      primary: fallback.isDark ? const Color(0xFFD0BCFF) : const Color(0xFF6750A4),
      ink: fallback.isDark ? const Color(0xFFF4EFF4) : const Color(0xFF1C1B1F),
      border: fallback.isDark ? const Color(0xFF3B3845) : const Color(0xFFE3DCE8),
      isDark: fallback.isDark,
    );
  }
}
