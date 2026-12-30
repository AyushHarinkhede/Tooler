import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/stationery_theme.dart';
import '../models/counter_model.dart';
import '../models/task_model.dart';
import '../services/sound_service.dart';
import '../services/storage_service.dart';
import '../services/widget_service.dart';
import '../services/pedometer_sensor_service.dart';
import '../services/weather_telemetry_service.dart';
import '../widgets_3d/minimal_2d_illustrations.dart';
import '../widgets_3d/bouncy_tap.dart';
import '../widgets_3d/tooler_clock_widget_preview.dart';
import 'tasks_screen.dart';

class WidgetSettingsScreen extends StatefulWidget {
  final StationeryTheme theme;

  const WidgetSettingsScreen({
    super.key,
    required this.theme,
  });

  @override
  State<WidgetSettingsScreen> createState() => _WidgetSettingsScreenState();
}

class _WidgetSettingsScreenState extends State<WidgetSettingsScreen>
    with WidgetsBindingObserver {
  String _selectedRatio = '4x1'; // '4x1', 'clock', 'tasks', 'steps', '2x2', 'weather', 'power', or '1x1'
  final Map<String, String> _colorModes = {
    for (final r in WidgetService.allRatios) r: 'app',
  };
  final Map<String, String> _pinStateByRatio = {}; // 'added' | 'manual'
  String _favToolId = 'calc';
  String _clockStyle = 'circular'; // 'circular' or 'digital'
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
  WidgetSystemColors? _systemColors;
  WidgetPlacementStatus _placementStatus = const WidgetPlacementStatus();
  bool _isPinning = false;

  int? _counterId;
  String _counterName = 'Tally Counter';
  int _counterValue = 0;
  int _counterStep = 1;
  List<CounterItem> _userCounters = [];
  List<TaskItem> _userTasks = [];

  int _todaySteps = 0;
  double _stepDistanceKm = 0.0;
  double _stepAvgSpeed = 4.5;
  int _stepCalories = 0;

  // Battery preview telemetry (live offline snapshot when available)
  static const MethodChannel _powerChannel =
      MethodChannel('com.tooler.tooler/power_telemetry');
  int _batteryPercent = 84;
  bool _batteryIsCharging = false;
  double _batteryTempC = 31.2;
  double _batteryVoltageV = 4.18;
  String _batteryHealth = 'Good';

  static const List<Map<String, String>> _allSections = [
    {'id': 'calc', 'title': 'Calculator', 'iconType': 'calc'},
    {'id': 'calendar', 'title': 'Calendar', 'iconType': 'calendar'},
    {'id': 'weather', 'title': 'Weather', 'iconType': 'weather'},
    {'id': 'games', 'title': 'Games', 'iconType': 'games'},
    {'id': 'steps', 'title': 'Step Counter', 'iconType': 'steps'},
    {'id': 'recorder', 'title': 'Noise Capture', 'iconType': 'recorder'},
    {'id': 'radio', 'title': 'FM Radio', 'iconType': 'radio'},
    {'id': 'power', 'title': 'Power', 'iconType': 'power'},
    {'id': 'speed_test', 'title': 'Speed Test', 'iconType': 'speed_test'},
    {'id': 'compass', 'title': 'Compass', 'iconType': 'compass'},
    {'id': 'converters', 'title': 'Converters', 'iconType': 'converters'},
    {'id': 'currency', 'title': 'Currency', 'iconType': 'currency'},
    {'id': 'tasks', 'title': 'Tasks & Notes', 'iconType': 'tasks'},
    {'id': 'alarm', 'title': 'Clock', 'iconType': 'alarm'},
    {'id': 'stopwatch', 'title': 'Stopwatch', 'iconType': 'stopwatch'},
    {'id': 'timer', 'title': 'Timer', 'iconType': 'timer'},
    {'id': 'sizer', 'title': 'Sizer', 'iconType': 'sizer'},
    {'id': 'counters', 'title': 'Counters', 'iconType': 'counters'},
    {'id': 'number', 'title': 'Number', 'iconType': 'number'},
    {'id': 'nfc', 'title': 'NFC Reader', 'iconType': 'nfc'},
    {'id': 'ir_remote', 'title': 'IR Remote', 'iconType': 'ir_remote'},
    {'id': 'device_test', 'title': 'Device Test', 'iconType': 'device_test'},
    {'id': 'sos', 'title': 'SOS', 'iconType': 'sos'},
    {'id': 'table', 'title': 'Table', 'iconType': 'table'},
    {'id': 'qr_scan', 'title': 'QR Scan', 'iconType': 'qr_scan'},
    {'id': 'ocr_scanner', 'title': 'OCR Scanner', 'iconType': 'ocr_scanner'},
    {'id': 'color_picker', 'title': 'Color Picker', 'iconType': 'color_picker'},
    {'id': 'clone', 'title': 'Clone', 'iconType': 'clone'},
    {'id': 'age', 'title': 'Age Calc', 'iconType': 'age'},
    {'id': 'password', 'title': 'Password', 'iconType': 'password'},
    {'id': 'security', 'title': 'Security', 'iconType': 'security'},
    {'id': 'secure_folder', 'title': 'Secure Folder', 'iconType': 'secure_folder'},
    {'id': 'browser', 'title': 'Browser', 'iconType': 'browser'},
    {'id': 'finance_kit', 'title': 'Finance Kit', 'iconType': 'finance_kit'},
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadInitial();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      WidgetService().getPlacementStatus().then((placement) {
        if (mounted) {
          setState(() => _placementStatus = placement);
        }
      });
    }
  }

  Future<void> _loadInitial() async {
    await WidgetService().loadPrefs();
    final counters = await StorageService().loadCounters();
    final tasks = await StorageService().loadTasks();
    final sys = await WidgetService().getSystemColors(widget.theme);
    final placement = await WidgetService().getPlacementStatus();
    final pedometer = PedometerSensorService();
    int batPct = _batteryPercent;
    bool batCharging = _batteryIsCharging;
    double batTemp = _batteryTempC;
    double batVolt = _batteryVoltageV;
    String batHealth = _batteryHealth;
    try {
      final res =
          await _powerChannel.invokeMethod<Map<dynamic, dynamic>>('getPowerTelemetry');
      if (res != null) {
        batPct = ((res['percentage'] as num?)?.toInt() ?? batPct).clamp(0, 100);
        batCharging = res['isCharging'] as bool? ?? batCharging;
        batTemp = (res['temperatureC'] as num?)?.toDouble() ?? batTemp;
        batVolt = (res['voltageV'] as num?)?.toDouble() ?? batVolt;
        batHealth = res['health'] as String? ?? batHealth;
      }
    } catch (_) {}
    if (mounted) {
      setState(() {
        _selectedRatio = WidgetService().selectedRatio;
        for (final r in WidgetService.allRatios) {
          _colorModes[r] = WidgetService().colorModeFor(r);
        }
        _favToolId = WidgetService().favToolId;
        _clockStyle = WidgetService().clockStyle;
        _clockShowDate = WidgetService().clockShowDate;
        _clockShowWeather = WidgetService().clockShowWeather;
        _clockShowSteps = WidgetService().clockShowSteps;
        _clockShowCurrency = WidgetService().clockShowCurrency;
        _clockDialMarkers = WidgetService().clockDialMarkers;
        _clockShowDayWindow = WidgetService().clockShowDayWindow;
        _clockShowDateWindow = WidgetService().clockShowDateWindow;
        _clockWindowPosition = WidgetService().clockWindowPosition;
        _clockShowDayNightPhase = WidgetService().clockShowDayNightPhase;
        _powerShowTemp = WidgetService().powerShowTemp;
        _powerShowVoltage = WidgetService().powerShowVoltage;
        _powerShowStatus = WidgetService().powerShowStatus;
        _systemColors = sys;
        _placementStatus = placement;
        _userCounters = counters;
        _userTasks = tasks;
        _todaySteps = pedometer.todaySteps;
        _stepDistanceKm = pedometer.distanceKm;
        _stepAvgSpeed = pedometer.avgSpeedKmh;
        _stepCalories = pedometer.caloriesKcal;
        _batteryPercent = batPct;
        _batteryIsCharging = batCharging;
        _batteryTempC = batTemp;
        _batteryVoltageV = batVolt;
        _batteryHealth = batHealth;
        if (counters.isNotEmpty) {
          final active = counters.firstWhere(
            (c) => c.id == WidgetService().counterId,
            orElse: () => counters.first,
          );
          _counterId = active.id;
          _counterName = active.name;
          _counterValue = active.value;
          _counterStep = active.step;
        } else {
          _counterId = 0;
          _counterName = 'Tally Counter';
          _counterValue = 0;
          _counterStep = 1;
        }
      });
    }
  }

  void _togglePreviewTask(int id) async {
    SoundService().playTaskComplete();
    HapticFeedback.lightImpact();
    setState(() {
      final idx = _userTasks.indexWhere((t) => t.id == id);
      if (idx != -1) {
        _userTasks[idx].completed = !_userTasks[idx].completed;
      }
    });
    await StorageService().saveTasks(_userTasks);
    await WidgetService().syncToNative(widget.theme);
  }

  void _addNewTaskFromPreview() {
    SoundService().playClick();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TasksScreen(theme: widget.theme, autoOpenComposer: true),
      ),
    ).then((_) {
      _loadInitial();
    });
  }

  void _updatePreviewCounter(int delta) {
    SoundService().playKey();
    HapticFeedback.lightImpact();
    setState(() {
      _counterValue += delta;
      if (_counterValue < 0) _counterValue = 0;
      if (_counterId != null && _counterId != 0) {
        final idx = _userCounters.indexWhere((c) => c.id == _counterId);
        if (idx != -1) {
          _userCounters[idx].value = _counterValue;
          StorageService().saveCounters(_userCounters);
        }
      }
    });
    WidgetService().syncCounterToNative(
      id: _counterId ?? 0,
      name: _counterName,
      value: _counterValue,
      step: _counterStep,
      theme: widget.theme,
    );
  }

  void _selectLinkedCounter(CounterItem item) {
    SoundService().playClick();
    HapticFeedback.selectionClick();
    setState(() {
      _counterId = item.id;
      _counterName = item.name;
      _counterValue = item.value;
      _counterStep = item.step;
    });
    WidgetService().syncCounterToNative(
      id: item.id,
      name: item.name,
      value: item.value,
      step: item.step,
      theme: widget.theme,
    );
  }

  void _createQuickCounter() {
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: widget.theme.cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'New Tally Counter',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800, color: widget.theme.text),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: GoogleFonts.plusJakartaSans(color: widget.theme.text),
          decoration: InputDecoration(
            hintText: 'Counter Name (e.g. Daily Habits)',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: TextStyle(color: widget.theme.textSecondary)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: widget.theme.primary,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () async {
              final name = ctrl.text.trim();
              Navigator.pop(ctx);
              if (name.isNotEmpty) {
                SoundService().playClick();
                final newItem = CounterItem(
                  id: DateTime.now().millisecondsSinceEpoch,
                  name: name,
                  value: 0,
                  step: 1,
                );
                final updatedList = [..._userCounters, newItem];
                await StorageService().saveCounters(updatedList);
                if (mounted) {
                  setState(() {
                    _userCounters = updatedList;
                    _counterId = newItem.id;
                    _counterName = newItem.name;
                    _counterValue = newItem.value;
                    _counterStep = newItem.step;
                  });
                }
                WidgetService().syncCounterToNative(
                  id: newItem.id,
                  name: newItem.name,
                  value: newItem.value,
                  step: newItem.step,
                  theme: widget.theme,
                );
              }
            },
            child: Text(
              'Add & Link',
              style: TextStyle(
                color: ToolerTokens.onColor(widget.theme.primary),
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _updateConfig({
    String? ratio,
    String? colorMode,
    String? favToolId,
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
    SoundService().playClick();
    HapticFeedback.selectionClick();
    final String targetRatio = ratio ?? _selectedRatio;
    setState(() {
      if (ratio != null) _selectedRatio = ratio;
      if (colorMode != null) _colorModes[targetRatio] = colorMode;
      if (favToolId != null) _favToolId = favToolId;
      if (clockStyle != null) _clockStyle = clockStyle;
      if (clockShowDate != null) _clockShowDate = clockShowDate;
      if (clockShowWeather != null) _clockShowWeather = clockShowWeather;
      if (clockShowSteps != null) _clockShowSteps = clockShowSteps;
      if (clockShowCurrency != null) _clockShowCurrency = clockShowCurrency;
      if (clockDialMarkers != null) _clockDialMarkers = clockDialMarkers;
      if (clockShowDayWindow != null) _clockShowDayWindow = clockShowDayWindow;
      if (clockShowDateWindow != null) _clockShowDateWindow = clockShowDateWindow;
      if (clockWindowPosition != null) _clockWindowPosition = clockWindowPosition;
      if (clockShowDayNightPhase != null) {
        _clockShowDayNightPhase = clockShowDayNightPhase;
      }
      if (powerShowTemp != null) _powerShowTemp = powerShowTemp;
      if (powerShowVoltage != null) _powerShowVoltage = powerShowVoltage;
      if (powerShowStatus != null) _powerShowStatus = powerShowStatus;
    });
    await WidgetService().saveConfig(
      theme: widget.theme,
      selectedRatio: _selectedRatio,
      colorMode: colorMode,
      colorModeRatio: colorMode != null ? targetRatio : null,
      favToolId: _favToolId,
      clockStyle: _clockStyle,
      clockShowDate: _clockShowDate,
      clockShowWeather: _clockShowWeather,
      clockShowSteps: _clockShowSteps,
      clockShowCurrency: _clockShowCurrency,
      clockDialMarkers: _clockDialMarkers,
      clockShowDayWindow: _clockShowDayWindow,
      clockShowDateWindow: _clockShowDateWindow,
      clockWindowPosition: _clockWindowPosition,
      clockShowDayNightPhase: _clockShowDayNightPhase,
      powerShowTemp: _powerShowTemp,
      powerShowVoltage: _powerShowVoltage,
      powerShowStatus: _powerShowStatus,
    );
    final placement = await WidgetService().getPlacementStatus();
    if (mounted) {
      setState(() => _placementStatus = placement);
    }
  }

  Future<void> _pinSelectedWidget() async {
    SoundService().playSpecialClick();
    HapticFeedback.mediumImpact();
    final targetRatio = _selectedRatio;
    setState(() => _isPinning = true);

    final bool ok = await WidgetService().pinWidgetToHomeScreen(
      targetRatio,
      widget.theme,
    );
    final placement = await WidgetService().getPlacementStatus();

    if (mounted) {
      setState(() {
        _isPinning = false;
        _placementStatus = placement;
        _pinStateByRatio[targetRatio] = ok ? 'added' : 'manual';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;

    // Resolve live preview palette independently for the active widget
    final String activeColorMode = _colorModes[_selectedRatio] ?? 'app';
    final bool useSystem = activeColorMode == 'system' && _systemColors != null;
    final Color previewCardBg = useSystem ? _systemColors!.cardBg : theme.cardBg;
    final Color previewBubble = useSystem ? _systemColors!.bubbleBg : theme.lavenderBubble;
    final Color previewPrimary = useSystem ? _systemColors!.primary : theme.primary;
    final Color previewBorder = useSystem ? _systemColors!.border : theme.border;
    final Color previewInk = useSystem ? _systemColors!.ink : theme.text;
    final bool previewIsDark = useSystem ? _systemColors!.isDark : theme.isDark;

    final selectedSection = _allSections.firstWhere(
      (s) => s['id'] == _favToolId,
      orElse: () => _allSections.first,
    );

    return Scaffold(
      backgroundColor: theme.bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: Center(
          child: BouncyTap(
            onTap: () {
              SoundService().playClick();
              Navigator.pop(context);
            },
            scaleFraction: 0.88,
            child: Icon(Icons.arrow_back_ios_new_rounded, size: 19, color: theme.text),
          ),
        ),
        title: Text(
          'Home Screen Widgets',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 19,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
            color: theme.text,
          ),
        ),
      ),
      body: SafeArea(
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          children: [
            // 1. Live Home Screen Preview Card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: theme.isDark
                      ? [const Color(0xFF1F2333), const Color(0xFF141722)]
                      : [
                          theme.primary.withValues(alpha: 0.14),
                          theme.lavenderCard.withValues(alpha: 0.7),
                        ],
                ),
                borderRadius: BorderRadius.circular(26),
                border: Border.all(color: theme.border, width: 1.3),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'LIVE PREVIEW',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.1,
                            color: theme.textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                          decoration: BoxDecoration(
                            color: theme.cardBg.withValues(alpha: 0.85),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: theme.border),
                          ),
                          child: Text(
                            switch (_selectedRatio) {
                              '4x1' => 'Quick Bar',
                              'clock' => _clockStyle == 'circular'
                                  ? 'Clock • Circular'
                                  : 'Clock • Number',
                              'weather' => 'Weather',
                              'tasks' => 'Tasks & Notes',
                              'steps' => 'Steps',
                              '2x2' => 'Tally Counter',
                              'power' => 'Battery',
                              _ => 'Shortcut Icon',
                            },
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: theme.primary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),

                  // Render 4x1, clock, weather, tasks, steps, 2x2, power, or 1x1 Widget Preview
                  if (_selectedRatio == '4x1')
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 340),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                        decoration: BoxDecoration(
                          color: previewCardBg,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: previewBorder, width: 1.4),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: previewIsDark ? 0.34 : 0.08),
                              blurRadius: 16,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: _buildPreview4x1Slot(
                                iconType: 'calc',
                                bubble: previewBubble,
                                accent: previewPrimary,
                                border: previewBorder,
                                isDark: previewIsDark,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _buildPreview4x1Slot(
                                iconType: 'calendar',
                                bubble: previewBubble,
                                accent: previewPrimary,
                                border: previewBorder,
                                isDark: previewIsDark,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _buildPreview4x1Slot(
                                iconType: 'weather',
                                bubble: previewBubble,
                                accent: previewPrimary,
                                border: previewBorder,
                                isDark: previewIsDark,
                              ),
                            ),
                            const SizedBox(width: 8),
                            // 4th button: All Tools (switches straight to Tooler Home)
                            Expanded(
                              child: AspectRatio(
                                aspectRatio: 1,
                                child: Container(
                                  constraints: const BoxConstraints(maxWidth: 56, maxHeight: 56),
                                  decoration: BoxDecoration(
                                    color: previewPrimary,
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: Icon(
                                    Icons.grid_view_rounded,
                                    color: previewPrimary.computeLuminance() > 0.56
                                        ? const Color(0xFF181920)
                                        : Colors.white,
                                    size: 26,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else if (_selectedRatio == 'clock')
                    ToolerClockWidgetPreview(
                      clockStyle: _clockStyle,
                      showDate: _clockShowDate,
                      showWeather: _clockShowWeather,
                      showSteps: _clockShowSteps,
                      showCurrency: _clockShowCurrency,
                      dialMarkers: _clockDialMarkers,
                      showDayWindow: _clockShowDayWindow,
                      showDateWindow: _clockShowDateWindow,
                      windowPosition: _clockWindowPosition,
                      showDayNightPhase: _clockShowDayNightPhase,
                      cardBg: previewCardBg,
                      bubbleBg: previewBubble,
                      primary: previewPrimary,
                      ink: previewInk,
                      border: previewBorder,
                      isDark: previewIsDark,
                    )
                  else if (_selectedRatio == 'weather')
                    Builder(
                      builder: (_) {
                        final w = WeatherTelemetryService().data;
                        final secondary =
                            previewInk.withValues(alpha: 0.68);
                        return ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 276),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: previewCardBg,
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(
                                color: previewBorder,
                                width: 1.4,
                              ),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      WeatherTelemetryService().getWeatherIcon(
                                          w.weatherCode, w.isDay),
                                      size: 20,
                                      color: previewPrimary,
                                    ),
                                    const SizedBox(width: 7),
                                    Expanded(
                                      child: Text(
                                        w.formattedLocation,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                          color: previewInk,
                                        ),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: w.aqiColor.withValues(
                                            alpha: previewIsDark ? 0.22 : 0.14),
                                        borderRadius: BorderRadius.circular(7),
                                      ),
                                      child: Text(
                                        'AQI ${w.aqi}',
                                        style: GoogleFonts.jetBrainsMono(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w800,
                                          color: w.aqiColor,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    Text(
                                      '${w.temperatureC.round()}°C',
                                      style: GoogleFonts.jetBrainsMono(
                                        fontSize: 32,
                                        fontWeight: FontWeight.w900,
                                        color: previewPrimary,
                                        height: 1.0,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            w.condition,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w800,
                                              color: previewInk,
                                            ),
                                          ),
                                          Text(
                                            '${w.aqiStatus} Air',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 10.5,
                                              color: secondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: previewBubble,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: previewBorder),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          children: [
                                            Text(
                                              '${w.apparentTempC.round()}°C',
                                              style: GoogleFonts.jetBrainsMono(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w800,
                                                color: previewInk,
                                              ),
                                            ),
                                            Text(
                                              'Feels Like',
                                              style: GoogleFonts.plusJakartaSans(
                                                fontSize: 8.5,
                                                color: secondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Container(
                                          width: 1,
                                          height: 22,
                                          color: previewBorder),
                                      Expanded(
                                        child: Column(
                                          children: [
                                            Text(
                                              '${w.humidity.round()}%',
                                              style: GoogleFonts.jetBrainsMono(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w800,
                                                color: previewInk,
                                              ),
                                            ),
                                            Text(
                                              'Humidity',
                                              style: GoogleFonts.plusJakartaSans(
                                                fontSize: 8.5,
                                                color: secondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Container(
                                          width: 1,
                                          height: 22,
                                          color: previewBorder),
                                      Expanded(
                                        child: Column(
                                          children: [
                                            Text(
                                              '${w.windSpeedKmH.round()} km/h',
                                              style: GoogleFonts.jetBrainsMono(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w800,
                                                color: previewInk,
                                              ),
                                            ),
                                            Text(
                                              'Wind',
                                              style: GoogleFonts.plusJakartaSans(
                                                fontSize: 8.5,
                                                color: secondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    )
                  else if (_selectedRatio == 'tasks')
                    _buildPreviewTasksWidget(
                      previewCardBg: previewCardBg,
                      previewBorder: previewBorder,
                      previewBubble: previewBubble,
                      previewPrimary: previewPrimary,
                      previewInk: previewInk,
                      previewIsDark: previewIsDark,
                    )
                  else if (_selectedRatio == 'steps')
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 276),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: previewCardBg,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: previewBorder, width: 1.4),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: previewIsDark ? 0.34 : 0.08),
                              blurRadius: 16,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Header: Shoes icon + STEPS + TODAY badge
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(5),
                                  decoration: BoxDecoration(
                                    color: previewBubble,
                                    borderRadius: BorderRadius.circular(9),
                                  ),
                                  child: Icon(Icons.directions_walk_rounded, size: 16, color: previewPrimary),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'STEPS',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.8,
                                      color: previewInk,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                                  decoration: BoxDecoration(
                                    color: previewPrimary.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(7),
                                  ),
                                  child: Text(
                                    'TODAY',
                                    style: GoogleFonts.jetBrainsMono(
                                      fontSize: 8.5,
                                      fontWeight: FontWeight.w800,
                                      color: previewPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),

                            const SizedBox(height: 12),

                            // Main Prominent Step Count
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                _todaySteps > 0 ? '$_todaySteps' : '6,420',
                                style: GoogleFonts.jetBrainsMono(
                                  fontSize: 36,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -0.5,
                                  height: 1.05,
                                  color: previewPrimary,
                                ),
                              ),
                            ),

                            const SizedBox(height: 12),

                            // Trio metrics: Distance, Speed, Calories with icons
                            Container(
                              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                              decoration: BoxDecoration(
                                color: previewBubble.withValues(alpha: previewIsDark ? 0.72 : 0.75),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: previewBorder.withValues(alpha: 0.75),
                                  width: 1.0,
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                                children: [
                                  // Distance
                                  Expanded(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.straighten_rounded, size: 13, color: previewPrimary),
                                        const SizedBox(height: 2),
                                        Text(
                                          _stepDistanceKm > 0 ? '${_stepDistanceKm.toStringAsFixed(1)} km' : '4.8 km',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.jetBrainsMono(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w800,
                                            color: previewInk,
                                          ),
                                        ),
                                        Text(
                                          'Distance',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 7.5,
                                            color: previewInk.withValues(alpha: 0.68),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Container(width: 1, height: 24, color: previewBorder),
                                  // Speed
                                  Expanded(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.speed_rounded, size: 13, color: previewPrimary),
                                        const SizedBox(height: 2),
                                        Text(
                                          _stepAvgSpeed > 0 ? '${_stepAvgSpeed.toStringAsFixed(1)} km/h' : '4.5 km/h',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.jetBrainsMono(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w800,
                                            color: previewInk,
                                          ),
                                        ),
                                        Text(
                                          'Avg Speed',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 7.5,
                                            color: previewInk.withValues(alpha: 0.68),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Container(width: 1, height: 24, color: previewBorder),
                                  // Calories
                                  Expanded(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(Icons.local_fire_department_rounded, size: 13, color: Color(0xFFF97316)),
                                        const SizedBox(height: 2),
                                        Text(
                                          _stepCalories > 0 ? '$_stepCalories kcal' : '270 kcal',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.jetBrainsMono(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w800,
                                            color: previewInk,
                                          ),
                                        ),
                                        Text(
                                          'Calories',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 7.5,
                                            color: previewInk.withValues(alpha: 0.68),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else if (_selectedRatio == '2x2')
                    Container(
                      width: 176,
                      constraints: const BoxConstraints(minHeight: 176),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: previewCardBg,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: previewBorder, width: 1.4),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: previewIsDark ? 0.34 : 0.08),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          // Header: Tally Counter icon + Name (no 2x2 badge)
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(4.5),
                                decoration: BoxDecoration(
                                  color: previewBubble,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: _TallyCounterIcon(
                                  size: 15,
                                  color: previewPrimary,
                                  fillColor: previewPrimary.withValues(alpha: 0.14),
                                ),
                              ),
                              const SizedBox(width: 7),
                              Expanded(
                                child: Text(
                                  _counterName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: previewInk,
                                  ),
                                ),
                              ),
                            ],
                          ),

                          const SizedBox(height: 16),

                          // Number count in center (scales smoothly for large counts)
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '$_counterValue',
                              style: GoogleFonts.jetBrainsMono(
                                fontSize: 40,
                                fontWeight: FontWeight.w900,
                                height: 1.0,
                                color: previewPrimary,
                              ),
                            ),
                          ),

                          const SizedBox(height: 16),

                          // Interactive - and + buttons
                          Row(
                            children: [
                              Expanded(
                                child: BouncyTap(
                                  onTap: () => _updatePreviewCounter(-_counterStep),
                                  child: Container(
                                    height: 40,
                                    decoration: BoxDecoration(
                                      color: previewBubble,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(color: previewBorder),
                                    ),
                                    child: Center(
                                      child: Icon(Icons.remove_rounded, size: 22, color: previewPrimary),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: BouncyTap(
                                  onTap: () => _updatePreviewCounter(_counterStep),
                                  child: Container(
                                    height: 40,
                                    decoration: BoxDecoration(
                                      color: previewPrimary,
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: Center(
                                      child: Icon(
                                        Icons.add_rounded,
                                        size: 22,
                                        color: previewPrimary.computeLuminance() > 0.56
                                            ? const Color(0xFF181920)
                                            : Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    )
                  else if (_selectedRatio == 'power')
                    _buildPreviewBatteryWidget(
                      previewCardBg: previewCardBg,
                      previewBorder: previewBorder,
                      previewBubble: previewBubble,
                      previewPrimary: previewPrimary,
                      previewInk: previewInk,
                      previewIsDark: previewIsDark,
                    )
                  else
                    // 1x1 Icon-Only Squircle Preview (Zero Name Text!)
                    Container(
                      width: 80,
                      height: 80,
                      decoration: BoxDecoration(
                        color: previewCardBg,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: previewBorder, width: 1.4),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: previewIsDark ? 0.34 : 0.1),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Center(
                        child: Minimal2DIcon(
                          type: selectedSection['iconType']!,
                          size: 52,
                          bubbleColor: previewBubble,
                          accentColor: previewPrimary,
                          isDark: previewIsDark,
                        ),
                      ),
                    ),

                  const SizedBox(height: 16),
                  Text(
                    switch (_selectedRatio) {
                      '4x1' => 'Calculator · Calendar · Weather · All Tools',
                      'clock' => _clockStyle == 'circular'
                          ? 'Free-size analog watch dial · Customize markers, windows & phase below'
                          : 'Free-size number clock · Toggle Day & Date, Weather, Steps & Currency below',
                      'weather' => 'Fixed 3×2 · Live temperature, condition, AQI, humidity & wind',
                      'tasks' => 'Free-size list · Complete tasks & add new ones directly from Home Screen',
                      'steps' => 'Fixed 3×2 · Steps, Distance, Avg Speed & Calories with live telemetry',
                      '2x2' => 'Fixed 2×2 · Tap + / − directly from phone Home Screen',
                      'power' => 'Fixed 2×2 · Dual radial gauge, status, temperature & voltage',
                      _ => 'Fixed 1×1 shortcut · Opens ${selectedSection['title']} hover page',
                    },
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: theme.textSecondary,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // 2. Active Widget Edit Card (placed ABOVE Widget Ratio & Type)
            _buildSectionCard(
              title: switch (_selectedRatio) {
                '4x1' => 'Edit Quick Bar',
                'clock' => 'Edit Clock',
                'weather' => 'Edit Weather',
                'tasks' => 'Edit Tasks & Notes',
                'steps' => 'Edit Steps',
                '2x2' => 'Edit Tally Counter',
                'power' => 'Edit Battery',
                _ => 'Edit Shortcut Icon',
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: _buildChoiceTile(
                          label: 'App Theme',
                          subtitle: 'Tooler colors',
                          icon: Icons.palette_rounded,
                          isSelected: activeColorMode == 'app',
                          onTap: () => _updateConfig(colorMode: 'app'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildChoiceTile(
                          label: 'Device Theme',
                          subtitle: 'Phone palette',
                          icon: Icons.phone_android_rounded,
                          isSelected: activeColorMode == 'system',
                          onTap: () => _updateConfig(colorMode: 'system'),
                        ),
                      ),
                    ],
                  ),
                  if (_selectedRatio == 'clock') ...[
                    const SizedBox(height: 14),
                    ToolerClockWidgetControls(
                      theme: theme,
                      clockStyle: _clockStyle,
                      showDate: _clockShowDate,
                      showWeather: _clockShowWeather,
                      showSteps: _clockShowSteps,
                      showCurrency: _clockShowCurrency,
                      dialMarkers: _clockDialMarkers,
                      showDayWindow: _clockShowDayWindow,
                      showDateWindow: _clockShowDateWindow,
                      windowPosition: _clockWindowPosition,
                      showDayNightPhase: _clockShowDayNightPhase,
                      onStyleChanged: (v) => _updateConfig(clockStyle: v),
                      onShowDateChanged: (v) => _updateConfig(clockShowDate: v),
                      onShowWeatherChanged: (v) =>
                          _updateConfig(clockShowWeather: v),
                      onShowStepsChanged: (v) => _updateConfig(clockShowSteps: v),
                      onShowCurrencyChanged: (v) =>
                          _updateConfig(clockShowCurrency: v),
                      onDialMarkersChanged: (v) =>
                          _updateConfig(clockDialMarkers: v),
                      onShowDayWindowChanged: (v) =>
                          _updateConfig(clockShowDayWindow: v),
                      onShowDateWindowChanged: (v) =>
                          _updateConfig(clockShowDateWindow: v),
                      onWindowPositionChanged: (v) =>
                          _updateConfig(clockWindowPosition: v),
                      onShowDayNightPhaseChanged: (v) =>
                          _updateConfig(clockShowDayNightPhase: v),
                    ),
                  ],
                  if (_selectedRatio == 'power') ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: theme.bg,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: theme.border, width: 1.1),
                      ),
                      child: Column(
                        children: [
                          _buildPowerToggleRow(
                            key: const ValueKey<String>('power_toggle_status'),
                            icon: Icons.bolt_rounded,
                            iconColor: const Color(0xFF10B981),
                            title: 'Status Badge',
                            subtitle: 'Charging or battery health',
                            value: _powerShowStatus,
                            onChanged: (v) => _updateConfig(powerShowStatus: v),
                          ),
                          Divider(height: 1, color: theme.border.withValues(alpha: 0.7)),
                          _buildPowerToggleRow(
                            key: const ValueKey<String>('power_toggle_temp'),
                            icon: Icons.thermostat_rounded,
                            iconColor: const Color(0xFFF59E0B),
                            title: 'Temperature',
                            subtitle: 'Show live °C reading',
                            value: _powerShowTemp,
                            onChanged: (v) => _updateConfig(powerShowTemp: v),
                          ),
                          Divider(height: 1, color: theme.border.withValues(alpha: 0.7)),
                          _buildPowerToggleRow(
                            key: const ValueKey<String>('power_toggle_voltage'),
                            icon: Icons.electrical_services_rounded,
                            iconColor: theme.primary,
                            title: 'Voltage',
                            subtitle: 'Show live cell voltage',
                            value: _powerShowVoltage,
                            onChanged: (v) => _updateConfig(powerShowVoltage: v),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (_selectedRatio == 'tasks') ...[
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.primary,
                        side: BorderSide(color: theme.primary),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: _addNewTaskFromPreview,
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Add Task'),
                    ),
                  ],
                  if (_selectedRatio == '2x2') ...[
                    const SizedBox(height: 12),
                    if (_userCounters.isNotEmpty) ...[
                      Text(
                        'Tap a counter to link it to your 2×2 widget:',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          color: theme.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _userCounters.map((item) {
                          final isSel = item.id == _counterId;
                          return InkWell(
                            onTap: () => _selectLinkedCounter(item),
                            borderRadius: BorderRadius.circular(12),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: isSel ? theme.primary.withValues(alpha: 0.16) : theme.bg,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isSel ? theme.primary : theme.border,
                                  width: isSel ? 1.8 : 1.0,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    isSel ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                                    size: 16,
                                    color: isSel ? theme.primary : theme.textSecondary,
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      item.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 12.5,
                                        fontWeight: isSel ? FontWeight.w800 : FontWeight.w600,
                                        color: isSel ? theme.primary : theme.text,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: isSel ? theme.primary : theme.border,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      '${item.value}',
                                      style: GoogleFonts.jetBrainsMono(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: isSel
                                            ? ToolerTokens.onColor(theme.primary)
                                            : theme.text,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 10),
                    ] else ...[
                      Text(
                        'No counters created yet. Create one to link:',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          color: theme.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.primary,
                        side: BorderSide(color: theme.primary),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: _createQuickCounter,
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Create New Counter'),
                    ),
                  ],
                  if (_selectedRatio == '1x1') ...[
                    const SizedBox(height: 14),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: _allSections.length,
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 4,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                        childAspectRatio: 0.78,
                      ),
                      itemBuilder: (context, index) {
                        final sec = _allSections[index];
                        final bool isSelected = sec['id'] == _favToolId;
                        return InkWell(
                          onTap: () => _updateConfig(favToolId: sec['id']),
                          borderRadius: BorderRadius.circular(16),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? theme.primary.withValues(alpha: 0.14)
                                  : theme.bg,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: isSelected ? theme.primary : theme.border,
                                width: isSelected ? 1.8 : 1.1,
                              ),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Flexible(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Minimal2DIcon(
                                      type: sec['iconType']!,
                                      size: 36,
                                      bubbleColor: isSelected
                                          ? theme.primary.withValues(alpha: 0.2)
                                          : theme.lavenderBubble,
                                      accentColor: theme.primary,
                                      isDark: theme.isDark,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  sec['title']!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 9.5,
                                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                                    color: isSelected ? theme.primary : theme.text,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 14),

            // 3. Ratio Selector (2x4 Symmetrical Grid: Pure Name + Ratio / Free Size)
            _buildSectionCard(
              title: 'Widget Ratio & Type',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: _buildChoiceTile(
                          label: 'Quick Bar',
                          subtitle: '4×1',
                          icon: Icons.view_week_rounded,
                          isSelected: _selectedRatio == '4x1',
                          isPlaced: _placementStatus.isPlaced('4x1'),
                          onTap: () => _updateConfig(ratio: '4x1'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildChoiceTile(
                          label: 'Tasks & Notes',
                          subtitle: 'Free Size',
                          icon: Icons.checklist_rounded,
                          isSelected: _selectedRatio == 'tasks',
                          isPlaced: _placementStatus.isPlaced('tasks'),
                          onTap: () => _updateConfig(ratio: 'tasks'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _buildChoiceTile(
                          label: 'Steps',
                          subtitle: '3×2',
                          icon: Icons.directions_walk_rounded,
                          isSelected: _selectedRatio == 'steps',
                          isPlaced: _placementStatus.isPlaced('steps'),
                          onTap: () => _updateConfig(ratio: 'steps'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildChoiceTile(
                          label: 'Tally Counter',
                          subtitle: '2×2',
                          iconWidget: _TallyCounterIcon(
                            size: 20,
                            color: _selectedRatio == '2x2'
                                ? ToolerTokens.onColor(theme.primary)
                                : theme.primary,
                            fillColor: _selectedRatio == '2x2'
                                ? ToolerTokens.onColor(theme.primary).withValues(alpha: 0.16)
                                : theme.primary.withValues(alpha: 0.12),
                          ),
                          isSelected: _selectedRatio == '2x2',
                          isPlaced: _placementStatus.isPlaced('2x2'),
                          onTap: () => _updateConfig(ratio: '2x2'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _buildChoiceTile(
                          label: 'Clock',
                          subtitle: 'Free Size',
                          icon: Icons.access_time_filled_rounded,
                          isSelected: _selectedRatio == 'clock',
                          isPlaced: _placementStatus.isPlaced('clock'),
                          onTap: () => _updateConfig(ratio: 'clock'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildChoiceTile(
                          label: 'Shortcut Icon',
                          subtitle: '1×1',
                          icon: Icons.crop_square_rounded,
                          isSelected: _selectedRatio == '1x1',
                          isPlaced: _placementStatus.isPlaced('1x1'),
                          onTap: () => _updateConfig(ratio: '1x1'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _buildChoiceTile(
                          label: 'Weather',
                          subtitle: '3×2',
                          icon: Icons.wb_sunny_rounded,
                          isSelected: _selectedRatio == 'weather',
                          isPlaced: _placementStatus.isPlaced('weather'),
                          onTap: () => _updateConfig(ratio: 'weather'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildChoiceTile(
                          label: 'Battery',
                          subtitle: '2×2',
                          icon: Icons.battery_charging_full_rounded,
                          isSelected: _selectedRatio == 'power',
                          isPlaced: _placementStatus.isPlaced('power'),
                          onTap: () => _updateConfig(ratio: 'power'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            // 4. Short Primary CTA with Inline Added Status (no separate SnackBar)
            Builder(
              builder: (_) {
                final String pinState = _pinStateByRatio[_selectedRatio] ?? '';
                final bool isAdded =
                    _placementStatus.isPlaced(_selectedRatio) || pinState == 'added';
                final bool isManual = pinState == 'manual' && !isAdded;
                final Color btnBg = isAdded
                    ? const Color(0xFF10B981)
                    : (isManual ? theme.cardBg : theme.primary);
                final Color btnFg = isAdded
                    ? Colors.white
                    : (isManual
                        ? theme.text
                        : ToolerTokens.onColor(theme.primary));
                final String btnLabel = isAdded
                    ? 'Added'
                    : (isManual ? 'Long-press Home' : 'Add');
                final IconData btnIcon = isAdded
                    ? Icons.check_circle_rounded
                    : (isManual
                        ? Icons.touch_app_rounded
                        : Icons.add_to_home_screen_rounded);
                return SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton.icon(
                    key: const ValueKey<String>('widget_add_cta_btn'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: btnBg,
                      foregroundColor: btnFg,
                      side: isManual
                          ? BorderSide(color: theme.border, width: 1.3)
                          : null,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                      elevation: isManual ? 0 : 2,
                    ),
                    onPressed: _isPinning ? null : _pinSelectedWidget,
                    icon: _isPinning
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: btnFg,
                            ),
                          )
                        : Icon(btnIcon, size: 20),
                    label: Text(
                      btnLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _buildPowerToggleRow({
    required Key key,
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    final theme = widget.theme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(9),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 16, color: iconColor),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: theme.text,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    color: theme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            key: key,
            value: value,
            activeTrackColor: theme.primary.withValues(alpha: 0.45),
            activeThumbColor: theme.primary,
            onChanged: (v) {
              SoundService().playClick();
              HapticFeedback.selectionClick();
              onChanged(v);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildPreviewBatteryWidget({
    required Color previewCardBg,
    required Color previewBorder,
    required Color previewBubble,
    required Color previewPrimary,
    required Color previewInk,
    required bool previewIsDark,
  }) {
    final secondary = previewInk.withValues(alpha: 0.68);
    final Color ringStartColor = _batteryIsCharging
        ? const Color(0xFF34D399)
        : (_batteryPercent <= 20
            ? const Color(0xFFFDA4AF)
            : (_batteryPercent <= 35
                ? const Color(0xFFFCD34D)
                : Color.lerp(previewPrimary, Colors.white, previewIsDark ? 0.24 : 0.16)!));
    final Color ringColor = _batteryIsCharging
        ? const Color(0xFF10B981)
        : (_batteryPercent <= 20
            ? const Color(0xFFEF4444)
            : (_batteryPercent <= 35
                ? const Color(0xFFF59E0B)
                : previewPrimary));
    final bool outerUsesPrimary = !_batteryIsCharging && _batteryPercent > 35;
    final Color baseThemeInner = outerUsesPrimary
        ? Color.lerp(previewPrimary, Colors.white, previewIsDark ? 0.34 : 0.26)!
        : previewPrimary;
    final Color thermalEndColor;
    final Color thermalStartColor;
    if (_batteryTempC >= 44.0) {
      thermalStartColor = const Color(0xFFFB923C);
      thermalEndColor = const Color(0xFFEF4444);
    } else if (_batteryTempC >= 40.0) {
      final warmT = ((_batteryTempC - 40.0) / 4.0).clamp(0.0, 1.0);
      thermalEndColor =
          Color.lerp(baseThemeInner, const Color(0xFFF59E0B), 0.55 + 0.45 * warmT)!;
      thermalStartColor = Color.lerp(thermalEndColor, Colors.white, 0.28)!;
    } else {
      thermalEndColor = baseThemeInner;
      thermalStartColor =
          Color.lerp(baseThemeInner, Colors.white, previewIsDark ? 0.30 : 0.22)!;
    }
    final double thermalFraction = _batteryTempC > 0
        ? ((_batteryTempC - 15.0) / 40.0).clamp(0.10, 1.0)
        : 0.40;
    final Color resolvedTrackColor = Color.lerp(
      previewBorder,
      previewInk,
      previewIsDark ? 0.16 : 0.12,
    )!
        .withValues(alpha: previewIsDark ? 0.59 : 0.69);
    final badgeText = _batteryIsCharging ? 'Charging' : _batteryHealth;
    final bool showMetrics = _powerShowTemp || _powerShowVoltage;

    return Container(
      key: const ValueKey<String>('battery_widget_preview_card'),
      width: 186,
      constraints: const BoxConstraints(minHeight: 192),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: previewCardBg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: previewBorder, width: 1.4),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: previewIsDark ? 0.34 : 0.08),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Header: unshared full-width icon + BATTERY (never truncates)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                _batteryIsCharging
                    ? Icons.bolt_rounded
                    : Icons.battery_charging_full_rounded,
                size: 15,
                color: ringColor,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  'BATTERY',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                    color: previewInk,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: 152,
            height: 126,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _HalfCircleBatteryWidgetPainter(
                      chargeFraction: (_batteryPercent / 100.0).clamp(0.0, 1.0),
                      thermalFraction: thermalFraction,
                      chargeStartColor: ringStartColor,
                      chargeEndColor: ringColor,
                      thermalStartColor: thermalStartColor,
                      thermalEndColor: thermalEndColor,
                      trackColor: resolvedTrackColor,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '$_batteryPercent%',
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 19,
                            fontWeight: FontWeight.w900,
                            color: previewInk,
                            height: 1.0,
                          ),
                        ),
                      ),
                      if (_powerShowStatus) ...[
                        const SizedBox(height: 3.5),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: ringColor.withValues(
                              alpha: previewIsDark ? 0.22 : 0.14,
                            ),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            badgeText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 8.2,
                              fontWeight: FontWeight.w800,
                              color: ringColor,
                              height: 1.0,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (showMetrics) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: previewBubble,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: previewBorder),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (_powerShowTemp)
                    Flexible(
                      child: Text(
                        '${_batteryTempC.toStringAsFixed(1)}°C',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          color: previewInk,
                        ),
                      ),
                    ),
                  if (_powerShowTemp && _powerShowVoltage)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        '•',
                        style: TextStyle(fontSize: 9.5, color: secondary),
                      ),
                    ),
                  if (_powerShowVoltage)
                    Flexible(
                      child: Text(
                        '${_batteryVoltageV.toStringAsFixed(2)}V',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          color: previewInk,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPreview4x1Slot({
    required String iconType,
    required Color bubble,
    required Color accent,
    required Color border,
    required bool isDark,
  }) {
    return AspectRatio(
      aspectRatio: 1,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 56, maxHeight: 56),
        decoration: BoxDecoration(
          color: bubble,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: border.withValues(alpha: 0.72),
            width: 1.0,
          ),
        ),
        child: Center(
          child: Minimal2DIcon(
            type: iconType,
            size: 36,
            bubbleColor: Colors.transparent,
            accentColor: accent,
            isDark: isDark,
          ),
        ),
      ),
    );
  }

  Widget _buildSectionCard({
    required String title,
    required Widget child,
  }) {
    final theme = widget.theme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: theme.border, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: theme.text,
            ),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  Widget _buildChoiceTile({
    required String label,
    required String subtitle,
    IconData? icon,
    Widget? iconWidget,
    required bool isSelected,
    bool isPlaced = false,
    required VoidCallback onTap,
  }) {
    final theme = widget.theme;
    final onPrimary = ToolerTokens.onColor(theme.primary);
    final placedDotColor = isSelected
        ? (onPrimary == Colors.white
            ? const Color(0xFFA7F3D0)
            : const Color(0xFF047857))
        : const Color(0xFF10B981);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: isSelected ? theme.primary : theme.bg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? theme.primary : theme.border,
            width: 1.3,
          ),
        ),
        child: Row(
          children: [
            iconWidget ??
                Icon(
                  icon ?? Icons.widgets_rounded,
                  size: 20,
                  color: isSelected ? onPrimary : theme.primary,
                ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: isSelected ? onPrimary : theme.text,
                          ),
                        ),
                      ),
                      if (isPlaced) ...[
                        const SizedBox(width: 4),
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: placedDotColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ],
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 10,
                      color: isSelected
                          ? onPrimary.withValues(alpha: 0.78)
                          : theme.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPreviewTasksWidget({
    required Color previewCardBg,
    required Color previewBorder,
    required Color previewBubble,
    required Color previewPrimary,
    required Color previewInk,
    required bool previewIsDark,
  }) {
    final pendingTasks = _userTasks.where((t) => !t.completed).toList();
    final visibleCount = pendingTasks.length.clamp(0, 3);

    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(maxWidth: 340),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: previewCardBg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: previewBorder, width: 1.4),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: previewIsDark ? 0.34 : 0.08),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row
          Row(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: previewBubble,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Center(
                  child: Icon(
                    Icons.checklist_rounded,
                    size: 16,
                    color: previewPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'TASKS & NOTES',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                    color: previewInk,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: previewPrimary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  pendingTasks.isEmpty ? 'ALL DONE' : '${pendingTasks.length} PENDING',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: previewPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              BouncyTap(
                onTap: _addNewTaskFromPreview,
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: previewPrimary,
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: Icon(
                      Icons.add_rounded,
                      size: 18,
                      color: previewPrimary.computeLuminance() > 0.56
                          ? const Color(0xFF181920)
                          : Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Divider(color: previewBorder.withValues(alpha: 0.6), height: 1),
          const SizedBox(height: 8),

          // Tasks List
          if (pendingTasks.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Center(
                child: Column(
                  children: [
                    Icon(
                      Icons.check_circle_outline_rounded,
                      size: 26,
                      color: previewPrimary,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'No pending tasks!\nTap + to create one',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: previewInk.withValues(alpha: 0.6),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else ...[
            for (int i = 0; i < visibleCount; i++) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    BouncyTap(
                      onTap: () => _togglePreviewTask(pendingTasks[i].id),
                      child: Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: previewBubble,
                          shape: BoxShape.circle,
                          border: Border.all(color: previewPrimary, width: 1.5),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            pendingTasks[i].text.isNotEmpty
                                ? pendingTasks[i].text
                                : pendingTasks[i].notes,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: previewInk,
                            ),
                          ),
                          Text(
                            pendingTasks[i].notes.isNotEmpty && pendingTasks[i].text.isNotEmpty
                                ? pendingTasks[i].notes
                                : '${pendingTasks[i].category} • ${pendingTasks[i].priority}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 10,
                              fontWeight: FontWeight.w500,
                              color: previewInk.withValues(alpha: 0.6),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (pendingTasks.length > 3) ...[
              const SizedBox(height: 4),
              Center(
                child: Text(
                  '+ ${pendingTasks.length - 3} more tasks in app',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: previewPrimary,
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// Custom vector-crisp Tally Counter icon matching Android's ic_widget_counter.xml
/// (rounded tally box with 3 vertical strokes instead of "+1").
class _TallyCounterIcon extends StatelessWidget {
  final double size;
  final Color color;
  final Color fillColor;

  const _TallyCounterIcon({
    required this.size,
    required this.color,
    required this.fillColor,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _TallyCounterIconPainter(
          strokeColor: color,
          fillColor: fillColor,
        ),
      ),
    );
  }
}

class _TallyCounterIconPainter extends CustomPainter {
  final Color strokeColor;
  final Color fillColor;

  const _TallyCounterIconPainter({
    required this.strokeColor,
    required this.fillColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 24.0;
    final sy = size.height / 24.0;
    final rrect = RRect.fromLTRBR(
      3.0 * sx,
      3.0 * sy,
      21.0 * sx,
      21.0 * sy,
      Radius.circular(3.0 * math.min(sx, sy)),
    );

    canvas.drawRRect(
      rrect,
      Paint()
        ..color = fillColor
        ..style = PaintingStyle.fill,
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = strokeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.9 * math.min(sx, sy),
    );

    final tallyPaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0 * math.min(sx, sy)
      ..strokeCap = StrokeCap.round;

    for (final x in const [8.5, 12.0, 15.5]) {
      canvas.drawLine(
        Offset(x * sx, 7.5 * sy),
        Offset(x * sx, 16.5 * sy),
        tallyPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TallyCounterIconPainter oldDelegate) {
    return oldDelegate.strokeColor != strokeColor ||
        oldDelegate.fillColor != fillColor;
  }
}

class _HalfCircleBatteryWidgetPainter extends CustomPainter {
  final double chargeFraction;
  final double thermalFraction;
  final Color chargeStartColor;
  final Color chargeEndColor;
  final Color thermalStartColor;
  final Color thermalEndColor;
  final Color trackColor;

  const _HalfCircleBatteryWidgetPainter({
    required this.chargeFraction,
    required this.thermalFraction,
    required this.chargeStartColor,
    required this.chargeEndColor,
    required this.thermalStartColor,
    required this.thermalEndColor,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;

    // 260° sweep (140° -> 400°), matching Update App / SOS SmoothRadialGauge
    const double startAngle = 140.0 * math.pi / 180.0;
    const double totalSweep = 260.0 * math.pi / 180.0;
    const double verticalSpanFactor = 1.6427876;

    final double glowPad = w * 0.044;
    final double outerStroke = w * 0.064;
    final double innerStroke = w * 0.036;
    final double arcGap = outerStroke * 0.48;

    final double outerR = math.max(
      10.0,
      math.min(
        (w - outerStroke - glowPad * 2.0) / 2.0,
        (h - outerStroke - glowPad * 2.0) / verticalSpanFactor,
      ),
    );
    final double innerR = math.max(
      6.0,
      outerR - outerStroke / 2.0 - arcGap - innerStroke / 2.0,
    );

    final double usedH = outerR * verticalSpanFactor + outerStroke;
    final Offset center = Offset(
      w / 2.0,
      (h - usedH) / 2.0 + outerStroke / 2.0 + outerR,
    );

    final Rect outerRect = Rect.fromCircle(center: center, radius: outerR);
    final Rect innerRect = Rect.fromCircle(center: center, radius: innerR);
    final double clampedOuter = chargeFraction.clamp(0.0, 1.0);
    final double clampedInner = thermalFraction.clamp(0.0, 1.0);

    // 1. 25 precision inner micro-ticks nested cleanly inside the inner arc
    const int tickCount = 24;
    final double tickOuterR = innerR - innerStroke / 2.0 - w * 0.017;
    for (int i = 0; i <= tickCount; i++) {
      final double frac = i / tickCount;
      final double ang = startAngle + totalSweep * frac;
      final bool isMajor = i % 6 == 0;
      final bool isLit =
          clampedOuter > 0.004 ? frac <= clampedOuter : i == 0;
      final double tickLen = isMajor ? w * 0.032 : w * 0.019;
      final double tInnerR = math.max(4.0, tickOuterR - tickLen);
      final Color tickColor;
      if (isLit && clampedOuter > 0.004) {
        final double localT = (frac / clampedOuter).clamp(0.0, 1.0);
        tickColor = Color.lerp(chargeStartColor, chargeEndColor, localT)!
            .withValues(alpha: isMajor ? 0.85 : 0.52);
      } else if (isLit) {
        tickColor = chargeStartColor.withValues(alpha: 0.78);
      } else {
        tickColor = trackColor.withValues(alpha: isMajor ? 0.67 : 0.37);
      }
      canvas.drawLine(
        Offset(
          center.dx + tInnerR * math.cos(ang),
          center.dy + tInnerR * math.sin(ang),
        ),
        Offset(
          center.dx + tickOuterR * math.cos(ang),
          center.dy + tickOuterR * math.sin(ang),
        ),
        Paint()
          ..color = tickColor
          ..strokeWidth = isMajor ? w * 0.011 : w * 0.0065
          ..strokeCap = StrokeCap.round,
      );
    }

    // 2. Recessed outer & inner background tracks
    canvas.drawArc(
      outerRect,
      startAngle,
      totalSweep,
      false,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = outerStroke
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawArc(
      innerRect,
      startAngle,
      totalSweep,
      false,
      Paint()
        ..color = trackColor.withValues(alpha: trackColor.a * 0.75)
        ..style = PaintingStyle.stroke
        ..strokeWidth = innerStroke
        ..strokeCap = StrokeCap.round,
    );

    Shader makeArcShader(
      Rect rect,
      Color sCol,
      Color eCol,
      double sweepRad, {
      double alpha = 1.0,
    }) {
      const double capBufferRad = 0.22;
      const double fullTurn = 2.0 * math.pi;
      final double effSweep = math.max(sweepRad, 0.08);
      const double startStop = capBufferRad / fullTurn;
      final double endStop = (capBufferRad + effSweep) / fullTurn;
      final Color cS = sCol.withValues(alpha: alpha);
      final Color cM = Color.lerp(sCol, eCol, 0.5)!.withValues(alpha: alpha);
      final Color cE = eCol.withValues(alpha: alpha);
      return SweepGradient(
        startAngle: 0.0,
        endAngle: fullTurn,
        colors: [cS, cS, cM, cE, cE, cS, cS],
        stops: [
          0.0,
          startStop,
          (startStop + endStop) * 0.5,
          endStop,
          math.max(endStop + 0.02, 0.88),
          0.94,
          1.0,
        ],
        transform: const GradientRotation(startAngle - capBufferRad),
      ).createShader(rect);
    }

    // 3. Outer Battery % active arc + ambient bloom glow + luminous tip orb
    if (clampedOuter > 0.005) {
      final double sweep = totalSweep * clampedOuter;
      canvas.drawArc(
        outerRect,
        startAngle,
        sweep,
        false,
        Paint()
          ..shader = makeArcShader(
            outerRect,
            chargeStartColor,
            chargeEndColor,
            sweep,
            alpha: 0.34,
          )
          ..style = PaintingStyle.stroke
          ..strokeWidth = outerStroke * 1.42
          ..strokeCap = StrokeCap.round
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, outerStroke * 0.45),
      );
      canvas.drawArc(
        outerRect,
        startAngle,
        sweep,
        false,
        Paint()
          ..shader = makeArcShader(
            outerRect,
            chargeStartColor,
            chargeEndColor,
            sweep,
          )
          ..style = PaintingStyle.stroke
          ..strokeWidth = outerStroke
          ..strokeCap = StrokeCap.round,
      );
      final double tipAngle = startAngle + sweep;
      final Offset tip = Offset(
        center.dx + outerR * math.cos(tipAngle),
        center.dy + outerR * math.sin(tipAngle),
      );
      canvas.drawCircle(
        tip,
        outerStroke * 0.72,
        Paint()
          ..color = chargeEndColor.withValues(alpha: 0.42)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, outerStroke * 0.32),
      );
      canvas.drawCircle(
        tip,
        outerStroke * 0.42,
        Paint()..color = chargeEndColor.withValues(alpha: 0.96),
      );
      canvas.drawCircle(
        tip,
        outerStroke * 0.27,
        Paint()..color = Colors.white.withValues(alpha: 0.96),
      );
    } else {
      final Offset startPos = Offset(
        center.dx + outerR * math.cos(startAngle),
        center.dy + outerR * math.sin(startAngle),
      );
      canvas.drawCircle(
        startPos,
        outerStroke * 0.50,
        Paint()
          ..color = chargeStartColor.withValues(alpha: 0.34)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, outerStroke * 0.24),
      );
      canvas.drawCircle(
        startPos,
        outerStroke * 0.32,
        Paint()..color = chargeStartColor.withValues(alpha: 0.86),
      );
      canvas.drawCircle(
        startPos,
        outerStroke * 0.18,
        Paint()..color = Colors.white.withValues(alpha: 0.93),
      );
    }

    // 4. Inner Temperature active arc (UI theme) + soft glow + compact tip dot
    if (clampedInner > 0.005) {
      final double innerSweep = totalSweep * clampedInner;
      canvas.drawArc(
        innerRect,
        startAngle,
        innerSweep,
        false,
        Paint()
          ..shader = makeArcShader(
            innerRect,
            thermalStartColor,
            thermalEndColor,
            innerSweep,
            alpha: 0.29,
          )
          ..style = PaintingStyle.stroke
          ..strokeWidth = innerStroke * 1.48
          ..strokeCap = StrokeCap.round
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, innerStroke * 0.48),
      );
      canvas.drawArc(
        innerRect,
        startAngle,
        innerSweep,
        false,
        Paint()
          ..shader = makeArcShader(
            innerRect,
            thermalStartColor,
            thermalEndColor,
            innerSweep,
          )
          ..style = PaintingStyle.stroke
          ..strokeWidth = innerStroke
          ..strokeCap = StrokeCap.round,
      );
      final double iTipAngle = startAngle + innerSweep;
      final Offset iTip = Offset(
        center.dx + innerR * math.cos(iTipAngle),
        center.dy + innerR * math.sin(iTipAngle),
      );
      canvas.drawCircle(
        iTip,
        innerStroke * 0.56,
        Paint()
          ..color = thermalEndColor.withValues(alpha: 0.40)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, innerStroke * 0.28),
      );
      canvas.drawCircle(
        iTip,
        innerStroke * 0.30,
        Paint()..color = Colors.white.withValues(alpha: 0.92),
      );
    }

    // 5. Subtle 100% emerald benchmark goal dot
    if (clampedOuter < 0.97) {
      const double endAngle = startAngle + totalSweep;
      final Offset endPos = Offset(
        center.dx + outerR * math.cos(endAngle),
        center.dy + outerR * math.sin(endAngle),
      );
      canvas.drawCircle(
        endPos,
        outerStroke * 0.27,
        Paint()..color = const Color(0xFF10B981).withValues(alpha: 0.74),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HalfCircleBatteryWidgetPainter old) =>
      old.chargeFraction != chargeFraction ||
      old.thermalFraction != thermalFraction ||
      old.chargeStartColor != chargeStartColor ||
      old.chargeEndColor != chargeEndColor ||
      old.thermalStartColor != thermalStartColor ||
      old.thermalEndColor != thermalEndColor ||
      old.trackColor != trackColor;
}
