import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../theme/stationery_theme.dart';
import '../services/sound_service.dart';
import '../services/storage_service.dart';
import '../services/weather_telemetry_service.dart';
import '../services/pedometer_sensor_service.dart';
import '../services/widget_service.dart';
import '../services/sos_service.dart';
import '../services/tooler_input_service.dart';
import '../services/app_update_service.dart';
import '../services/currency_rate_service.dart';
import '../services/network_speed_service.dart';
import '../utils/calculator_math.dart';
import '../utils/unit_search_converter.dart';
import '../widgets_3d/app_update_hover_sheet.dart';
import '../widgets_3d/customize_home_sheet.dart';
import '../widgets_3d/tooler_clock_widget_preview.dart';
import '../widgets_3d/whats_new_sheet.dart';
import '../widgets_3d/tooler_logo.dart';
import '../widgets_3d/tooler_svg_icons.dart';
import '../widgets_3d/minimal_2d_illustrations.dart';
import '../widgets_3d/tooler_character.dart';
import '../widgets_3d/tooler_hover_sheet.dart';
import '../widgets_3d/bouncy_tap.dart';
import 'calculator_screen.dart';
import 'age_calculator_screen.dart';
import 'converters_screen.dart';
import 'stopwatch_screen.dart';
import 'timer_screen.dart';
import 'alarm_screen.dart';
import 'sizer_screen.dart';
import 'counters_screen.dart';
import 'tasks_screen.dart';
import 'calendar_screen.dart';
import 'currency_screen.dart';
import 'games_screen.dart';
import 'browser_screen.dart';
import 'compass_screen.dart';
import 'password_generator_screen.dart';
import 'sound_recorder_screen.dart';
import 'finance_kit_screen.dart';
import 'power_screen.dart';
import 'security_screen.dart';
import 'fm_radio_screen.dart';
import 'step_counter_screen.dart';
import 'weather_screen.dart';
import 'settings_screen.dart';
import 'speed_test_screen.dart';
import 'number_screen.dart';
import 'nfc_reader_screen.dart';
import 'device_test_screen.dart';
import 'sos_screen.dart';
import 'table_screen.dart';
import 'qr_scan_screen.dart';
import 'clone_screen.dart';
import 'ir_remote_screen.dart';
import 'secure_folder_screen.dart';
import 'ocr_scanner_screen.dart';
import 'color_picker_screen.dart';

/// ---------------------------------------------------------------------------
/// TOOLER MINIMAL HOME (Images 1 & 2 Match)
/// - Bottom Nav Bar REMOVED completely (clean edge-to-edge scroll)
/// - Full-color Pastel Header background with 2D Hanging Lamp, Curly Cord & Plant
/// - Every tool opens in a Pop-up Hover Page (ToolerHoverSheet)
/// - Modern Search Bar with instant filtering and clear action
/// - Clean 2x2 Category Grid + Filter Chips
/// - Sound and Haptic feedback on every tap
/// ---------------------------------------------------------------------------

class HomeScreen extends StatefulWidget {
  final StationeryTheme theme;
  final Function(StationeryThemeMode mode) onThemeChanged;
  final Future<void> Function()? onRestartToWelcome;

  const HomeScreen({
    super.key,
    required this.theme,
    required this.onThemeChanged,
    this.onRestartToWelcome,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _gridKey = GlobalKey();

  static const double _hideAfterPixelsFromTop = 44.0;
  static const double _topSettleSnapThreshold = 56.0;
  static const double _hideScrollThreshold = 58.0;
  static const double _showScrollThreshold = 8.0;
  static const double _pullRefreshTriggerDistance = 68.0;

  late final AnimationController _headerAnimController;
  late final Animation<Offset> _headerSlideAnim;
  late final Animation<double> _headerFadeAnim;
  bool _isHeaderVisible = true;
  bool _sawTopOverscroll = false;
  bool _isPullDragActive = false;
  int _topSettleGen = 0;
  double _upwardSwipeAccum = 0.0;
  double _downwardSwipeAccum = 0.0;
  Future<void>? _homeRefreshFuture;
  Timer? _pullRefreshHideTimer;
  final ValueNotifier<_HomePullRefreshState> _pullRefreshNotifier =
      ValueNotifier<_HomePullRefreshState>(const _HomePullRefreshState());

  static const List<String> _defaultToolOrder = [
    'calc',
    'calendar',
    'weather',
    'games',
    'steps',
    'alarm',
    'compass',
    'converters',
    'age',
    'stopwatch',
    'timer',
    'speed_test',
    'power',
    'security',
    'secure_folder',
    'sizer',
    'counters',
    'number',
    'nfc',
    'ir_remote',
    'device_test',
    'sos',
    'table',
    'qr_scan',
    'ocr_scanner',
    'color_picker',
    'clone',
    'tasks',
    'currency',
    'password',
    'browser',
    'recorder',
    'radio',
    'finance_kit',
  ];

  String _searchQuery = '';
  bool _isSearchFocused = false;
  ToolerCharacterPose _heroPose = ToolerCharacterPose.workingLaptop;

  Timer? _clockTimer;
  Timer? _autoScrollTimer;
  Timer? _scrollIdleResumeTimer;
  double _autoScrollVelocity = 0.0;
  final ValueNotifier<DateTime> _clockNotifier =
      ValueNotifier<DateTime>(DateTime.now());
  final ValueNotifier<int> _stepTickNotifier = ValueNotifier<int>(0);
  final ValueNotifier<bool> _heroAnimateNotifier = ValueNotifier<bool>(true);
  bool _isAppResumed = true;
  bool _isRouteVisible = true;
  bool _isScrollingActive = false;
  StreamSubscription<int>? _stepSub;
  StreamSubscription<bool>? _onlineStatusSub;
  bool? _isDeviceOnline;
  bool _hasAppUpdate = AppUpdateService().updateAvailable;
  bool _isAutoUpdateFlowRunning = false;
  String? _dismissedUpdatePopupKey;

  void _cycleHeroPose() {
    final nextIdx = (_heroPose.index + 1) % ToolerCharacterPose.values.length;
    setState(() {
      _heroPose = ToolerCharacterPose.values[nextIdx];
    });
  }

  late final List<Map<String, dynamic>> _tools;
  late List<String> _orderedToolIds;
  Set<String> _hiddenToolIds = <String>{};
  List<String> _pinnedToolIds = <String>[];
  List<String> _recentToolIds = <String>[];
  HomeClockConfig _homeClockConfig = const HomeClockConfig();
  String? _draggingToolId;
  bool _enableGridSlideAnim = false;

  void _syncHeroAnimation() {
    final bool shouldAnimate =
        mounted && _isAppResumed && _isRouteVisible && !_isScrollingActive;
    if (_heroAnimateNotifier.value != shouldAnimate) {
      _heroAnimateNotifier.value = shouldAnimate;
    }
  }

  void _syncHomeBackgroundActivity() {
    final bool active = mounted && _isAppResumed && _isRouteVisible;
    if (active) {
      _clockNotifier.value = DateTime.now();
      _clockTimer ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || !_isAppResumed || !_isRouteVisible) return;
        _clockNotifier.value = DateTime.now();
      });
    } else {
      _clockTimer?.cancel();
      _clockTimer = null;
    }
    _syncHeroAnimation();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _headerAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      reverseDuration: const Duration(milliseconds: 240),
      value: 1.0,
    );
    _headerSlideAnim = Tween<Offset>(
      begin: const Offset(0.0, -1.08),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _headerAnimController,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      ),
    );
    _headerFadeAnim = CurvedAnimation(
      parent: _headerAnimController,
      curve: Curves.easeOut,
      reverseCurve: Curves.easeIn,
    );
    WeatherTelemetryService().init();
    CurrencyRateService().init();
    PedometerSensorService().initialize();
    SosService().syncOnceIfNeeded();
    _stepSub = PedometerSensorService().stepStream.listen((_) {
      if (mounted) {
        _stepTickNotifier.value++;
      }
    });
    _hasAppUpdate = AppUpdateService().updateAvailable;
    AppUpdateService().addListener(_handleAppUpdateChanged);
    _onlineStatusSub = NetworkSpeedService().onlineStatusStream.listen(
      (online) {
        if (!mounted || _isDeviceOnline == online) return;
        setState(() {
          _isDeviceOnline = online;
        });
      },
      onError: (_) {},
    );
    unawaited(_refreshOnlineStatus());
    _syncHomeBackgroundActivity();
    HardwareKeyboard.instance.addHandler(_onHardwareKeyEvent);
    _initTools();
    _orderedToolIds = _reconcileToolOrder(_defaultToolOrder);
    _loadToolOrder();
    WidgetService().init(
      theme: widget.theme,
      onWidgetLaunch: _handleWidgetLaunch,
    );
    _searchController.addListener(() {
      setState(() {
        _searchQuery = _searchController.text.trim().toLowerCase();
      });
    });
    _searchFocusNode.addListener(() {
      setState(() {
        _isSearchFocused = _searchFocusNode.hasFocus;
      });
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkDailyAppUpdate();
    });
  }

  String _currentUpdatePopupKey(AppUpdateService service) =>
      '${service.remoteVersionCode}_${service.remoteVersionName}';

  void _handleAppUpdateChanged() {
    final service = AppUpdateService();
    final bool next = service.updateAvailable;
    if (!mounted) return;
    if (_hasAppUpdate != next) {
      setState(() {
        _hasAppUpdate = next;
      });
    }
    if (next &&
        !_isAutoUpdateFlowRunning &&
        _isAppResumed &&
        _isRouteVisible &&
        !AppUpdateHoverModal.isShowing &&
        _dismissedUpdatePopupKey != _currentUpdatePopupKey(service)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            !_isAutoUpdateFlowRunning &&
            AppUpdateService().updateAvailable) {
          unawaited(_presentAutoUpdateModalIfEligible());
        }
      });
    }
  }

  Future<void> _refreshOnlineStatus() async {
    final bool? online = await NetworkSpeedService().isDeviceOnline();
    if (!mounted || online == null || _isDeviceOnline == online) return;
    setState(() {
      _isDeviceOnline = online;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isAppResumed = state == AppLifecycleState.resumed;
    _syncHomeBackgroundActivity();
    if (_isAppResumed) {
      unawaited(_refreshOnlineStatus());
      final updateService = AppUpdateService();
      if (!updateService.hasCheckedRemote ||
          (updateService.updateAvailable &&
              _dismissedUpdatePopupKey !=
                  _currentUpdatePopupKey(updateService))) {
        unawaited(_checkDailyAppUpdate());
      }
    }
  }

  Future<void> _presentAutoUpdateModalIfEligible() async {
    if (_isAutoUpdateFlowRunning || !mounted) return;
    final updateService = AppUpdateService();
    if (!updateService.updateAvailable || AppUpdateHoverModal.isShowing) {
      return;
    }
    final popupKey = _currentUpdatePopupKey(updateService);
    if (_dismissedUpdatePopupKey == popupKey) return;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return;

    _isAutoUpdateFlowRunning = true;
    try {
      await updateService.loadAutoDownloadWifiPreference();
      if (!mounted) return;
      if (updateService.autoDownloadWifiOnly &&
          !updateService.isBusy &&
          await updateService.isOnUnmeteredWifi()) {
        unawaited(updateService.startUpdate());
      }
      if (!mounted) return;
      final postRoute = ModalRoute.of(context);
      if (postRoute != null && !postRoute.isCurrent) return;
      if (AppUpdateHoverModal.isShowing) return;
      _isRouteVisible = false;
      _syncHomeBackgroundActivity();
      try {
        await AppUpdateHoverModal.show(context, theme: widget.theme);
      } finally {
        if (AppUpdateService().updateAvailable) {
          _dismissedUpdatePopupKey = popupKey;
        }
        if (mounted) {
          _isRouteVisible = true;
          _syncHomeBackgroundActivity();
        }
      }
    } finally {
      _isAutoUpdateFlowRunning = false;
    }
  }

  Future<void> _checkDailyAppUpdate() async {
    if (_isAutoUpdateFlowRunning) return;
    _isAutoUpdateFlowRunning = true;
    try {
      final whatsNew = await AppUpdateService().checkForPostUpdateWhatsNew();
      if (!mounted) return;
      if (whatsNew != null) {
        final route = ModalRoute.of(context);
        if (route != null && !route.isCurrent) return;
        _isRouteVisible = false;
        _syncHomeBackgroundActivity();
        try {
          await WhatsNewSheet.show(
            context,
            theme: widget.theme,
            info: whatsNew,
          );
        } finally {
          await AppUpdateService().acknowledgeWhatsNew(whatsNew);
          if (mounted) {
            _isRouteVisible = true;
            _syncHomeBackgroundActivity();
          }
        }
        if (!mounted) return;
      }

      final updateService = AppUpdateService();
      await updateService.loadAutoDownloadWifiPreference();
      final bool hasNewUpdate = await updateService.syncOncePerDayIfNeeded();
      if (!hasNewUpdate || !mounted) return;
      final popupKey = _currentUpdatePopupKey(updateService);
      if (_dismissedUpdatePopupKey == popupKey) return;
      final route = ModalRoute.of(context);
      if (route != null && !route.isCurrent) return;
      if (updateService.autoDownloadWifiOnly &&
          !updateService.isBusy &&
          await updateService.isOnUnmeteredWifi()) {
        unawaited(updateService.startUpdate());
      }
      if (!mounted) return;
      if (AppUpdateHoverModal.isShowing) return;
      _isRouteVisible = false;
      _syncHomeBackgroundActivity();
      try {
        await AppUpdateHoverModal.show(context, theme: widget.theme);
      } finally {
        if (AppUpdateService().updateAvailable) {
          _dismissedUpdatePopupKey = popupKey;
        }
        if (mounted) {
          _isRouteVisible = true;
          _syncHomeBackgroundActivity();
        }
      }
    } finally {
      _isAutoUpdateFlowRunning = false;
    }
  }

  List<String> _reconcileToolOrder(List<String> preferred) {
    final validIds = _tools.map((t) => t['id'] as String).toSet();
    final result = <String>[];
    for (final rawId in preferred) {
      final id = rawId == 'illustrations' ? 'finance_kit' : rawId;
      if (validIds.contains(id) && !result.contains(id)) {
        result.add(id);
      }
    }
    for (final id in _defaultToolOrder) {
      if (validIds.contains(id) && !result.contains(id)) {
        result.add(id);
      }
    }
    for (final t in _tools) {
      final id = t['id'] as String;
      if (!result.contains(id)) {
        result.add(id);
      }
    }
    return result;
  }

  Future<void> _loadToolOrder() async {
    final storage = StorageService();
    final saved = await storage.loadToolOrder();
    final hidden = await storage.loadHiddenToolIds();
    final pinned = await storage.loadPinnedToolIds();
    final recent = await storage.loadRecentToolIds();
    final clockMap = await storage.loadHomeClockConfigMap();
    if (!mounted) return;
    final validIds = _tools.map((t) => t['id'] as String).toSet();
    setState(() {
      if (saved.isNotEmpty) {
        _orderedToolIds = _reconcileToolOrder(saved);
      }
      _hiddenToolIds = hidden.where(validIds.contains).toSet();
      _pinnedToolIds = pinned.where(validIds.contains).toList();
      _recentToolIds = recent.where(validIds.contains).toList();
      _homeClockConfig = HomeClockConfig.fromMap(clockMap);
    });
  }

  void _recordRecentTool(String id) {
    final next = <String>[id, ..._recentToolIds.where((e) => e != id)];
    if (next.length > 6) next.removeRange(6, next.length);
    setState(() {
      _recentToolIds = next;
    });
    unawaited(StorageService().saveRecentToolIds(next));
  }

  void _openCustomizeHomeSheet({BuildContext? hostContext, StationeryTheme? hostTheme}) {
    SoundService().playClick();
    final entries = _tools
        .map(
          (t) => HomeToolEntry(
            id: t['id'] as String,
            title: t['title'] as String,
            iconType: t['iconType'] as String,
            category: t['category'] as String? ?? 'Tools',
          ),
        )
        .toList();
    CustomizeHomeSheet.show(
      context: hostContext ?? context,
      theme: hostTheme ?? widget.theme,
      tools: entries,
      defaultOrder: _defaultToolOrder,
      initialConfig: HomeLayoutConfig(
        order: _orderedToolIds,
        hiddenIds: _hiddenToolIds.toList(),
        pinnedIds: _pinnedToolIds,
        recentIds: _recentToolIds,
        clockConfig: _homeClockConfig,
      ),
      onChanged: (config) {
        if (!mounted) return;
        setState(() {
          _orderedToolIds = _reconcileToolOrder(config.order);
          _hiddenToolIds = config.hiddenIds.toSet();
          _pinnedToolIds = config.pinnedIds;
          _recentToolIds = config.recentIds;
          _homeClockConfig = config.clockConfig;
        });
      },
    );
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.theme.primary != widget.theme.primary ||
        oldWidget.theme.isDark != widget.theme.isDark) {
      WidgetService().syncToNative(widget.theme);
    }
  }

  void _handleWidgetLaunch(String toolId) {
    if (!mounted) return;
    // Pop any open sheet or settings screen first
    Navigator.of(context).popUntil((route) => route.isFirst);

    if (toolId == 'all') {
      // Switch cleanly to main Tooler Home Screen (All Tools)
      setState(() {
        _searchController.clear();
      });
      return;
    }

    // Open the selected tool directly in its Pop-up Hover Page
    final matches = _tools.where((t) => t['id'] == toolId).toList();
    if (matches.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _openTool(matches.first);
        }
      });
    }
  }

  void _setHeaderVisible(bool visible) {
    if (_isHeaderVisible == visible) return;
    _isHeaderVisible = visible;
    if (visible) {
      _headerAnimController.forward();
    } else {
      _headerAnimController.reverse();
    }
  }

  Future<void> _refreshHomeData() {
    final existing = _homeRefreshFuture;
    if (existing != null) return existing;
    final future = _runHomeRefresh();
    _homeRefreshFuture = future;
    future.whenComplete(() {
      if (identical(_homeRefreshFuture, future)) {
        _homeRefreshFuture = null;
      }
    });
    return future;
  }

  Future<void> _runHomeRefresh() async {
    if (!mounted) return;
    _upwardSwipeAccum = 0.0;
    _downwardSwipeAccum = 0.0;
    _sawTopOverscroll = false;
    _topSettleGen++;
    _stopAutoScroll();
    if (_draggingToolId != null || _enableGridSlideAnim) {
      setState(() {
        _draggingToolId = null;
        _enableGridSlideAnim = false;
      });
    }
    _setHeaderVisible(true);
    if (SoundService().hapticsEnabled) {
      HapticFeedback.lightImpact();
    }

    await Future.wait([
      WeatherTelemetryService()
          .fetchTelemetry(force: true)
          .timeout(const Duration(seconds: 8), onTimeout: () {}),
      PedometerSensorService()
          .refreshLiveTelemetry()
          .then((_) => PedometerSensorService().checkDayRollover())
          .timeout(const Duration(seconds: 5), onTimeout: () {}),
      CurrencyRateService()
          .refreshLiveRates(force: true)
          .timeout(const Duration(seconds: 8), onTimeout: () => false),
      _loadToolOrder().timeout(const Duration(seconds: 3), onTimeout: () {}),
      AppUpdateService()
          .checkForUpdate(fetchRemote: true)
          .timeout(const Duration(seconds: 6), onTimeout: () {}),
      _refreshOnlineStatus()
          .timeout(const Duration(seconds: 3), onTimeout: () {}),
    ]);

    if (mounted && widget.theme.useMaterialYou) {
      try {
        final refreshedTheme = await StorageService()
            .loadTheme()
            .timeout(const Duration(seconds: 2));
        if (mounted &&
            (refreshedTheme.primary != widget.theme.primary ||
                refreshedTheme.bg != widget.theme.bg ||
                refreshedTheme.border != widget.theme.border)) {
          widget.onThemeChanged(refreshedTheme.mode);
        }
      } catch (_) {}
    }

    if (mounted) {
      _clockNotifier.value = DateTime.now();
      _stepTickNotifier.value++;
      _syncHeroAnimation();
    }
  }

  void _scheduleTopSettleIfNeeded(double pixels) {
    if (_draggingToolId != null || _isSearchFocused) return;
    if (pixels <= 0.0) {
      if (pixels > -0.5) {
        final int gen = ++_topSettleGen;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted ||
              gen != _topSettleGen ||
              !_scrollController.hasClients ||
              _draggingToolId != null ||
              _isSearchFocused) {
            return;
          }
          final double current = _scrollController.offset;
          if (current < 0.0 && current > -0.5) {
            _scrollController.jumpTo(0.0);
          }
        });
      }
      return;
    }
    if (pixels <= _topSettleSnapThreshold) {
      final int gen = ++_topSettleGen;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            gen != _topSettleGen ||
            !_scrollController.hasClients ||
            _draggingToolId != null ||
            _isSearchFocused) {
          return;
        }
        final double current = _scrollController.offset;
        if (current <= 0.0 || current > _topSettleSnapThreshold) return;
        _setHeaderVisible(true);
        if (current < 0.5) {
          _scrollController.jumpTo(0.0);
        } else {
          _scrollController.animateTo(
            0.0,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
          );
        }
      });
    }
  }

  void _updatePullExtent(double pullPixels) {
    final current = _pullRefreshNotifier.value;
    if (current.phase == _HomePullRefreshPhase.refreshing ||
        current.phase == _HomePullRefreshPhase.done) {
      return;
    }
    if (pullPixels <= 1.0) {
      if (current.phase != _HomePullRefreshPhase.idle || current.progress != 0.0) {
        _pullRefreshNotifier.value = const _HomePullRefreshState();
      }
      return;
    }
    final double progress =
        (pullPixels / _pullRefreshTriggerDistance).clamp(0.0, 1.0);
    final _HomePullRefreshPhase nextPhase = progress >= 1.0
        ? _HomePullRefreshPhase.armed
        : _HomePullRefreshPhase.pulling;
    if (current.phase != _HomePullRefreshPhase.armed &&
        nextPhase == _HomePullRefreshPhase.armed &&
        SoundService().hapticsEnabled) {
      HapticFeedback.selectionClick();
    }
    _pullRefreshNotifier.value = _HomePullRefreshState(
      progress: progress,
      phase: nextPhase,
    );
  }

  void _handlePullRelease() {
    final current = _pullRefreshNotifier.value;
    if (current.phase == _HomePullRefreshPhase.armed) {
      _triggerPullRefresh();
    } else if (current.phase == _HomePullRefreshPhase.pulling) {
      _pullRefreshNotifier.value = const _HomePullRefreshState();
    }
  }

  void _triggerPullRefresh() {
    _pullRefreshHideTimer?.cancel();
    _pullRefreshNotifier.value = const _HomePullRefreshState(
      progress: 1.0,
      phase: _HomePullRefreshPhase.refreshing,
    );
    _refreshHomeData().whenComplete(() {
      if (!mounted) return;
      _pullRefreshNotifier.value = const _HomePullRefreshState(
        progress: 1.0,
        phase: _HomePullRefreshPhase.done,
      );
      _pullRefreshHideTimer?.cancel();
      _pullRefreshHideTimer = Timer(const Duration(milliseconds: 700), () {
        if (!mounted) return;
        if (_pullRefreshNotifier.value.phase == _HomePullRefreshPhase.done) {
          _pullRefreshNotifier.value = const _HomePullRefreshState();
        }
      });
    });
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification is ScrollStartNotification) {
      _topSettleGen++;
      _isPullDragActive = notification.dragDetails != null;
      _scrollIdleResumeTimer?.cancel();
      if (!_isScrollingActive) {
        _isScrollingActive = true;
        _syncHeroAnimation();
      }
      if (notification.metrics.pixels <= 16.0) {
        _upwardSwipeAccum = 0.0;
        _downwardSwipeAccum = 0.0;
        _setHeaderVisible(true);
      }
    } else if (notification is OverscrollNotification) {
      if (notification.metrics.pixels <= notification.metrics.minScrollExtent + 16.0 ||
          notification.overscroll < 0.0) {
        _sawTopOverscroll = true;
        _upwardSwipeAccum = 0.0;
        _downwardSwipeAccum = 0.0;
        _setHeaderVisible(true);
      }
    } else if (notification is ScrollEndNotification) {
      _isPullDragActive = false;
      _handlePullRelease();
      _scrollIdleResumeTimer?.cancel();
      _scrollIdleResumeTimer = Timer(const Duration(milliseconds: 140), () {
        if (!mounted) return;
        _isScrollingActive = false;
        _syncHeroAnimation();
      });
      _sawTopOverscroll = false;
      final double endPixels = notification.metrics.pixels;
      if (endPixels <= _topSettleSnapThreshold) {
        _upwardSwipeAccum = 0.0;
        _downwardSwipeAccum = 0.0;
        _setHeaderVisible(true);
        _scheduleTopSettleIfNeeded(endPixels);
      }
    }
    if (notification is ScrollUpdateNotification) {
      final metrics = notification.metrics;
      final double pixels = metrics.pixels;
      final double delta = notification.scrollDelta ?? 0.0;

      if (notification.dragDetails != null) {
        _isPullDragActive = true;
        _updatePullExtent(-pixels);
      } else if (_isPullDragActive) {
        _isPullDragActive = false;
        _handlePullRelease();
      }

      if (pixels < -1.0) {
        _sawTopOverscroll = true;
      }

      if (pixels <= 16.0) {
        _upwardSwipeAccum = 0.0;
        _downwardSwipeAccum = 0.0;
        _setHeaderVisible(true);
        return false;
      }

      if (delta.abs() < 0.4) return false;

      if (delta > 0.0) {
        // Ignore passive elastic rebound after fast-scrolling into top overscroll
        // so the top bar never accidentally hides while settling at the top.
        if (_sawTopOverscroll && notification.dragDetails == null) {
          _upwardSwipeAccum = 0.0;
          _setHeaderVisible(true);
          return false;
        }
        if (notification.dragDetails != null &&
            pixels > _hideAfterPixelsFromTop) {
          _sawTopOverscroll = false;
        }
        // User scrolls content UP (pixels increasing): require a bit of extra
        // travel after leaving top before smoothly sliding the header up & out.
        _downwardSwipeAccum = 0.0;
        if (pixels > _hideAfterPixelsFromTop && _draggingToolId == null) {
          _upwardSwipeAccum += delta;
          if (_upwardSwipeAccum >= _hideScrollThreshold) {
            _setHeaderVisible(false);
          }
        }
      } else {
        // Ignore passive bouncing-back at the bottom overscroll limit.
        if (pixels > metrics.maxScrollExtent - 2.0 &&
            notification.dragDetails == null) {
          return false;
        }
        // User scrolls content DOWN (delta < 0): immediately slide header down into view.
        _upwardSwipeAccum = 0.0;
        _downwardSwipeAccum += -delta;
        if (_downwardSwipeAccum >= _showScrollThreshold) {
          _setHeaderVisible(true);
        }
      }
    }
    return false;
  }

  bool _onHardwareKeyEvent(KeyEvent event) {
    if (!mounted || !ToolerKeyboardHelper.isDownOrRepeat(event)) {
      return false;
    }
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;

    final logical = event.logicalKey;
    if (logical == LogicalKeyboardKey.escape &&
        (_searchFocusNode.hasFocus || _searchQuery.isNotEmpty)) {
      _searchController.clear();
      _searchFocusNode.unfocus();
      return true;
    }
    if (ToolerKeyboardHelper.canInterceptUnfocusedKeys(context) &&
        event.character == '/') {
      _searchFocusNode.requestFocus();
      return true;
    }
    return false;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    HardwareKeyboard.instance.removeHandler(_onHardwareKeyEvent);
    _clockTimer?.cancel();
    _autoScrollTimer?.cancel();
    _scrollIdleResumeTimer?.cancel();
    _pullRefreshHideTimer?.cancel();
    _stepSub?.cancel();
    _onlineStatusSub?.cancel();
    AppUpdateService().removeListener(_handleAppUpdateChanged);
    _clockNotifier.dispose();
    _stepTickNotifier.dispose();
    _heroAnimateNotifier.dispose();
    _pullRefreshNotifier.dispose();
    _headerAnimController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _initTools() {
    _tools = [
      {
        'id': 'calc',
        'title': 'Calculator',
        'subtitle': 'Basic, Scientific & Programmer Modes',
        'category': 'Calculate',
        'tag': 'Precision',
        'iconType': 'calc',
        'isFeatured': true,
        'features': [
          {
            'name': 'Programmer Mode',
            'desc':
                'BIN, HEX, DEC, OCT conversions, 8/16/32/64-bit word sizes & bitwise operations (AND, OR, XOR, NOT, LSH, RSH, MOD)'
          },
          {
            'name': 'Scientific Functions',
            'desc':
                'Trigonometry (sin, cos, tan, asin, acos, atan), log, ln, sqrt, powers & pi/e constants'
          },
          {
            'name': 'Live Digital Clock',
            'desc':
                'Hold C button for 2-3 seconds to transform screen into live digital clock'
          },
          {
            'name': 'Easter Eggs & Logic',
            'desc':
                'Thala #7 for a reason, Nothing 0, Never Settle 1+, Ask your ChatBot on 0/0 and errors'
          },
          {
            'name': 'Keyboard Shortcuts',
            'desc':
                'Full physical keyboard input (0-9, operators, Enter for answer, Backspace, ESC)'
          },
          {
            'name': 'Basic Arithmetic',
            'desc':
                'Animated digit expressions with smooth pop-up answer resizing'
          },
        ],
        'keywords': [
          'calculator',
          'calc',
          'basic',
          'scientific',
          'programmer',
          'prog',
          'binary',
          'bin',
          'hex',
          'hexadecimal',
          'octal',
          'oct',
          'dec',
          'decimal',
          'bitwise',
          'and',
          'or',
          'xor',
          'not',
          'lsh',
          'rsh',
          'mod',
          'qword',
          'dword',
          'word',
          'byte',
          '64-bit',
          '32-bit',
          '16-bit',
          '8-bit',
          'trigonometry',
          'trig',
          'sin',
          'cos',
          'tan',
          'asin',
          'acos',
          'atan',
          'sqrt',
          'root',
          'square root',
          'cube',
          'power',
          'log',
          'ln',
          'pi',
          'e',
          'easter egg',
          'thala',
          'thala for a reason',
          '7',
          'nothing',
          '0',
          'never settle',
          '1+',
          '67',
          '911',
          '404',
          '0xdeadbeef',
          '0xcafebabe',
          'clock',
          'digital clock',
          'real time clock',
          'hold c',
          'shortcuts',
          'esc',
          'backspace',
          'enter',
          'ask your chatbot',
          'error',
          'math',
          'ganit',
          'hisaab',
        ],
        'builder': (context) => CalculatorScreen(theme: widget.theme),
      },
      {
        'id': 'converters',
        'title': 'Unit Converters',
        'subtitle': 'Length, Mass, Speed, Data, Temp, Area, Vol',
        'category': 'Convert',
        'tag': 'Multi-unit',
        'iconType': 'converters',
        'isFeatured': true,
        'features': [
          {
            'name': 'Length & Distance',
            'desc':
                'Meter, kilometer, centimeter, millimeter, inch, foot, yard, mile'
          },
          {
            'name': 'Mass & Weight',
            'desc':
                'Kilogram, gram, milligram, pound (lbs), ounce (oz), metric ton, quintal'
          },
          {
            'name': 'Temperature',
            'desc':
                'Celsius (°C), Fahrenheit (°F), Kelvin (K), Rankine (°R), Réaumur (°Re)'
          },
          {
            'name': 'Digital Data Storage',
            'desc':
                'Bytes, Kilobytes (KB), Megabytes (MB), Gigabytes (GB), Terabytes (TB), Petabytes (PB)'
          },
          {
            'name': 'Speed & Velocity',
            'desc':
                'Kilometers per hour (km/h), miles per hour (mph), meters per second (m/s), knots'
          },
          {
            'name': 'Area & Land Measurement',
            'desc':
                'Square meter, square kilometer, acre, hectare, square foot, square yard'
          },
          {
            'name': 'Volume & Liquid',
            'desc':
                'Liter, milliliter, cubic meter, US gallon, imperial gallon, fluid ounce'
          },
        ],
        'keywords': [
          'unit converters',
          'converters',
          'converter',
          'length',
          'distance',
          'meter',
          'metre',
          'kilometer',
          'km',
          'centimeter',
          'cm',
          'millimeter',
          'mm',
          'inch',
          'inches',
          'foot',
          'feet',
          'yard',
          'mile',
          'mass',
          'weight',
          'kilogram',
          'kg',
          'gram',
          'g',
          'milligram',
          'mg',
          'pound',
          'lbs',
          'ounce',
          'oz',
          'ton',
          'tonne',
          'quintal',
          'temperature',
          'temp',
          'celsius',
          'fahrenheit',
          'kelvin',
          'rankine',
          'reaumur',
          'heat',
          'speed',
          'velocity',
          'kmh',
          'mph',
          'knot',
          'data',
          'storage',
          'byte',
          'kb',
          'mb',
          'gb',
          'tb',
          'pb',
          'gigabyte',
          'megabyte',
          'terabyte',
          'area',
          'acre',
          'hectare',
          'sqft',
          'volume',
          'liter',
          'litre',
          'ml',
          'gallon',
          'pint',
          'conversion',
          'naap',
          'badalna',
        ],
        'builder': (context) => ConvertersScreen(theme: widget.theme),
      },
      {
        'id': 'compass',
        'title': 'Compass',
        'subtitle': 'Real-time gyro, magnetic heading & spirit level',
        'category': 'Convert',
        'tag': 'Live Sensor',
        'iconType': 'compass',
        'isFeatured': true,
        'features': [
          {
            'name': 'Magnetic Compass',
            'desc':
                'Real-time azimuth degrees, cardinal headings (N, NE, E, SE, S, SW, W, NW)'
          },
          {
            'name': 'Spirit Bubble Leveler',
            'desc':
                'Surface leveling with dual circular bubble gauge, pitch & roll tilt angles'
          },
          {
            'name': 'Inclinometer & Angle Gauge',
            'desc':
                'Precision tilt measurement in degrees for horizontal & vertical surfaces'
          },
          {
            'name': 'Live Sensor Calibration',
            'desc':
                'Real-time magnetometer and gyroscope hardware sensor integration'
          },
        ],
        'keywords': [
          'compass',
          'digital compass',
          'spirit level',
          'bubble level',
          'leveler',
          'surface level',
          'gyro',
          'gyroscope',
          'azimuth',
          'heading',
          'degrees',
          'north',
          'south',
          'east',
          'west',
          'pitch',
          'roll',
          'tilt',
          'inclinometer',
          'angle',
          'horizontal level',
          'vertical level',
          'sensor',
          'magnetometer',
          'magnetic field',
          'calibration',
          'disha',
          'diksudhar',
        ],
        'builder': (context) => CompassScreen(theme: widget.theme),
      },
      {
        'id': 'age',
        'title': 'Age Calculator',
        'subtitle': 'Compact 2-line age clock, eligibility & generation status',
        'category': 'Calculate',
        'tag': 'Date Math',
        'iconType': 'age',
        'isFeatured': false,
        'features': [
          {
            'name': 'Compact 2-Line Age Breakdown',
            'desc':
                'Real-time ticker showing exact Years, Months, Days and Hours, Minutes, Seconds'
          },
          {
            'name': 'Direct Age Selector',
            'desc':
                'Tap [-] and [+] or tap number to pick direct age (0-160+ years) with zero typing'
          },
          {
            'name': 'Generation & Citizen Status',
            'desc':
                'Instant identification of Gen Alpha, Gen Z, Millennial, Gen X, and Citizen classification'
          },
          {
            'name': 'Eligibility Checklist',
            'desc':
                'Clean status for Legal Adulthood (18+), Voting Rights (18+), Driving License (18+), Marriage, and Employment'
          },
          {
            'name': 'Next Birthday Countdown',
            'desc': 'Days and day of week until your next birthday celebration'
          },
        ],
        'keywords': [
          'age calculator',
          'age',
          'birthday',
          'birth date',
          'dob',
          'years',
          'months',
          'days',
          'hours',
          'minutes',
          'seconds',
          'live age',
          'precision clock',
          'direct age selector',
          'stepper',
          'slider',
          'number selector',
          'legal eligibility',
          'criteria',
          'voting rights',
          'vote',
          '18+',
          'driving license',
          'driver license',
          'marriage age',
          'marriage',
          '21+',
          'employment',
          'full time job',
          'military enlistment',
          'armed forces',
          'army',
          'mla',
          'mp',
          'member of parliament',
          'rajya sabha',
          'president',
          'governor',
          'alcohol age',
          'senior citizen',
          'super senior citizen',
          'milestone',
          'era',
          'half century',
          'full century',
          '25yr silver jubilee',
          '50yr golden jubilee',
          '75yr platinum',
          '100yr century',
          'supercentenarian',
          '100+',
          '150+',
          'immortal',
          'male blue',
          'female pink',
          'other red',
          'gender',
          'next birthday countdown',
          'janamdin',
          'aayu',
          'umar',
        ],
        'builder': (context) => AgeCalculatorScreen(theme: widget.theme),
      },
      {
        'id': 'stopwatch',
        'title': 'Stopwatch',
        'subtitle': 'Split laps, millisecond timer',
        'category': 'Time & Tasks',
        'tag': 'Accurate',
        'iconType': 'stopwatch',
        'isFeatured': false,
        'features': [
          {
            'name': 'Millisecond Precision Timer',
            'desc':
                'Accurate split-second stopwatch with smooth ticking display'
          },
          {
            'name': 'Split Lap Recording',
            'desc': 'Record unlimited laps with instant lap delta calculations'
          },
          {
            'name': 'Lap History & Highlights',
            'desc': 'Color-coded fastest and slowest lap comparisons'
          },
        ],
        'keywords': [
          'stopwatch',
          'split lap',
          'lap timer',
          'laps',
          'millisecond timer',
          'precision timer',
          'accurate timer',
          'lap history',
          'chronometer',
          'workout timer',
          'race timer',
          'sports timer',
          'running',
          'timer',
          'samay',
        ],
        'builder': (context) => StopwatchScreen(theme: widget.theme),
      },
      {
        'id': 'timer',
        'title': 'Timer',
        'subtitle': 'Preset countdowns & circular progress',
        'category': 'Time & Tasks',
        'tag': 'Background',
        'iconType': 'timer',
        'isFeatured': false,
        'features': [
          {
            'name': 'Preset Countdowns',
            'desc': 'Quick one-tap presets for 1m, 5m, 15m, 25m, 45m & 60m'
          },
          {
            'name': 'Custom Duration Picker',
            'desc': 'Flexible hours, minutes, and seconds countdown selector'
          },
          {
            'name': 'Circular Progress Ring',
            'desc':
                'Visual countdown ring with remaining time animation and completion chime'
          },
        ],
        'keywords': [
          'timer',
          'countdown',
          'countdown timer',
          'preset timers',
          'pomodoro',
          'focus timer',
          'study timer',
          'work timer',
          'kitchen timer',
          'circular progress',
          'alarm',
          'alert',
          'interval timer',
          'background timer',
        ],
        'builder': (context) => TimerScreen(theme: widget.theme),
      },
      {
        'id': 'alarm',
        'title': 'Clock',
        'subtitle': 'World Time, Alarms & Missions',
        'category': 'Time & Tasks',
        'tag': 'Time & Wake',
        'iconType': 'alarm',
        'isFeatured': true,
        'features': [
          {
            'name': 'World Clock Carousel',
            'desc':
                'Search & swipe seamlessly across global city clocks with animated transitions'
          },
          {
            'name': 'Adaptive Horology Second Hand',
            'desc':
                'Mechanical automatic sweep normally, switching to crisp quartz tick on low battery'
          },
          {
            'name': 'Interactive Wake Missions',
            'desc':
                'Math Challenge, Shake to Wake (accelerometer), Mind Memory Pattern & Smooth Slide'
          },
          {
            'name': 'Sleep Cycle Calculator',
            'desc':
                'Calculates optimal wake-up times based on 90-minute REM sleep cycles to prevent grogginess'
          },
          {
            'name': 'Quick Power Naps',
            'desc':
                'One-tap alarms for 15m Power Boost, 25m Focus Rest, 45m Recharge, and 90m Full REM'
          },
          {
            'name': 'Loud High-Attention Ringtone & Haptics',
            'desc':
                'Urgent wake-up chime and continuous hardware vibration bypassing silent mode'
          },
          {
            'name': 'Custom Repeat & Snooze',
            'desc':
                'Daily, weekday, weekend recurrence with 5m/10m snooze options'
          },
        ],
        'keywords': [
          'clock',
          'world clock',
          'world time',
          'timezone',
          'alarm',
          'wake up',
          'wake',
          'alarm clock',
          'math alarm',
          'shake to wake',
          'memory pattern',
          'sleep cycle',
          'rem sleep',
          'power nap',
          'nap',
          'sleep calculator',
          'sunrise alarm',
          'gentle wake',
          'snooze',
          'soona',
          'uthna',
          'ghanti',
          'wake-up',
          'missions',
          'samay',
          'ghadi',
          'sweep',
          'quartz',
        ],
        'builder': (context) => AlarmScreen(theme: widget.theme),
      },
      {
        'id': 'speed_test',
        'title': 'Speed Test',
        'subtitle': 'Wi-Fi, 5G Radio, Nearest Tower & Force 5G',
        'category': 'Time & Tasks',
        'tag': 'Network',
        'iconType': 'speed_test',
        'isFeatured': true,
        'features': [
          {
            'name': '180° Half-Speedometer Gauge',
            'desc':
                'Silky animated needle measuring Gigabit speeds from 0 to 1000+ Mbps'
          },
          {
            'name': 'Real Multi-CDN Engine',
            'desc':
                'Accurate Ping latency, Jitter, Download and Upload bandwidth testing'
          },
          {
            'name': 'Hardware Wi-Fi Telemetry',
            'desc':
                'SSID, exact Band GHz, Channel frequency, Wi-Fi 6/7 generation, and Link Speed'
          },
          {
            'name': '5G NR Cellular Specs',
            'desc':
                'NR State (SA/NSA), Frequency band (n78/n28), RSRP dBm, SINR, and Cell ID'
          },
          {
            'name': 'Nearest Cell Tower Distance',
            'desc':
                'Real-time estimated distance in meters via Timing Advance & RF path-loss'
          },
          {
            'name': 'Force 5G (Phone Info Menu)',
            'desc':
                'Direct launcher to lock device on NR only so it never drops back to 4G'
          },
          {
            'name': 'Turbo Network Refresh',
            'desc':
                'Flushes DNS/sockets and toggles radio to re-register on the strongest tower'
          },
        ],
        'keywords': [
          'speed test',
          'speedtest',
          'wifi speed',
          'internet speed',
          'network',
          '5g',
          '4g',
          'lte',
          'nr only',
          'force 5g',
          'nearest tower',
          'tower distance',
          'cell tower',
          'ping',
          'latency',
          'jitter',
          'download speed',
          'upload speed',
          'bandwidth',
          'mbps',
          'wifi band',
          '5 ghz',
          '2.4 ghz',
          'channel',
          'link speed',
          'signal strength',
          'rsrp',
          'sinr',
          'refresh network',
          'airplane mode',
          'speedometer',
          'gauges',
          'speed test meter',
          'net speed',
        ],
        'builder': (context) => SpeedTestScreen(theme: widget.theme),
      },
      {
        'id': 'power',
        'title': 'Power',
        'subtitle': 'Battery capacity, real-time wattage & charging telemetry',
        'category': 'Time & Tasks',
        'tag': 'Hardware',
        'iconType': 'power',
        'isFeatured': true,
        'features': [
          {
            'name': 'Direct Brand & Model Hardware',
            'desc':
                'Direct device hardware identification with battery health and chemistry specs'
          },
          {
            'name': 'Factory Battery Capacity (mAh)',
            'desc':
                'Dual-cell design capacity with dedicated custom vector SVG architectural icon'
          },
          {
            'name': 'Dynamic-Filling Battery Level (%)',
            'desc':
                'Dynamic SVG battery casing that physically fills up to match your exact live percentage'
          },
          {
            'name': 'Real-Time Wattage & Amperes',
            'desc':
                'Live delivered power in Watts (W), Current (A/mA), and Voltage (V)'
          },
          {
            'name': 'Charger Rated vs Delivered Output',
            'desc':
                'Real-time throughput comparison showing charger rating and current delivery efficiency'
          },
          {
            'name': 'Cable & Link Segmented Bars',
            'desc':
                'Mini segmented bars for 6A throughput, PD protocol, impedance, and thermal channels'
          },
          {
            'name': 'Circular Temperature Gauge',
            'desc':
                'Sleek circular ring meter displaying battery/system thermal state in Celsius'
          },
          {
            'name': 'Accurate Time Remaining',
            'desc':
                'High-precision CC-CV charging curve calculations and active discharge longevity predictions'
          },
        ],
        'keywords': [
          'power',
          'battery',
          'charge',
          'charger',
          'watt',
          'watts',
          'wattage',
          'mah',
          'capacity',
          'battery capacity',
          'current',
          'amperes',
          'amp',
          'ma',
          'volts',
          'voltage',
          'fast charge',
          'turbo charge',
          'supervooc',
          'hypercharge',
          'power delivery',
          'pd',
          'usb-pd',
          'cable',
          'cable test',
          'temperature',
          'battery temp',
          'phone temp',
          'time to full',
          'charge time',
          'battery health',
          'battery life',
          'charging status',
          'bijli',
          'urja',
          'battery kitna hai',
        ],
        'builder': (context) => PowerScreen(theme: widget.theme),
      },
      {
        'id': 'security',
        'title': 'Security',
        'subtitle': 'Hardware & software audit, cache purge & RAM cleaner',
        'category': 'Time & Tasks',
        'tag': 'Protection',
        'iconType': 'security',
        'isFeatured': true,
        'features': [
          {
            'name': 'Deep Hardware & Software Scan',
            'desc':
                'Audits Kernel SELinux, Root status, Bootloader, and sensitive app permissions'
          },
          {
            'name': 'Central Radar Orb & 5-Color Waves',
            'desc':
                'Concentric undulating waves utilizing all signature app theme colors with expansion finish'
          },
          {
            'name': 'Phantom Zero-Byte & Cache Purge',
            'desc':
                'Detects and eliminates zero-byte empty nodes, corrupted buffers, and temporary storage junk'
          },
          {
            'name': 'Active RAM Optimizer',
            'desc':
                'Reclaims inactive heap allocations and background ghost processes via memory compaction'
          },
          {
            'name': 'Blue Knife Slash Animation',
            'desc':
                'Tactical blue knife slicing animation with red strikeout termination for resolved hazards'
          },
          {
            'name': 'Firmware & Patch Level Audit',
            'desc':
                'Live Android OS release, Security Patch date, and kernel integrity verification'
          },
        ],
        'keywords': [
          'security',
          'antivirus',
          'virus',
          'malware',
          'cleaner',
          'ram cleaner',
          'ram',
          'cache',
          'clear cache',
          'storage clean',
          'junk cleaner',
          'deep scan',
          'scan phone',
          'android update',
          'security patch',
          'root check',
          'permissions',
          'corrupted files',
          'zero byte',
          'phantom files',
          'blue knife',
          'kill virus',
          'suraksha',
          'safai',
        ],
        'builder': (context) => SecurityScreen(theme: widget.theme),
      },
      {
        'id': 'secure_folder',
        'title': 'Secure Folder',
        'subtitle': 'AES-256 Vault • Scramble PIN, Fingerprint & Media Locker',
        'category': 'Time & Tasks',
        'tag': 'AES Vault',
        'iconType': 'secure_folder',
        'isFeatured': true,
        'features': [
          {
            'name': 'Hardware Keystore AES-256-GCM Vault',
            'desc':
                'Encrypts every file & thumbnail in app-private storage invisible to system Gallery & Files'
          },
          {
            'name': 'Scramble PIN & Ultra-Scramble + Fingerprint',
            'desc':
                'CSPRNG randomizes 0–9 digit positions on every unlock or tap plus hardware BiometricPrompt'
          },
          {
            'name': 'Photos, Videos, Audio, Docs & Apps',
            'desc':
                'Hide & stream encrypted videos/audio, RAM-render PDFs, write secret notes, and backup APKs'
          },
          {
            'name': 'Screenshot Shield, Shake & Auto-Lock',
            'desc':
                'Blocks screenshots & Recents snapshots via FLAG_SECURE and wipes RAM keys on lock/background'
          },
        ],
        'keywords': [
          'secure folder',
          'vault',
          'hide photos',
          'hide videos',
          'hide audio',
          'hide apps',
          'hide documents',
          'private folder',
          'locker',
          'app lock',
          'scramble pin',
          'scramble password',
          'fingerprint lock',
          'pin lock',
          'encryption',
          'aes',
          'secret folder',
          'secret note',
          'chupana',
          'gupt',
          'tijori',
          'lock',
        ],
        'builder': (context) => SecureFolderScreen(theme: widget.theme),
      },
      {
        'id': 'sizer',
        'title': 'Sizer & Caliper',
        'subtitle': 'Ring, Bangle, Watch Strap & Edge/Scrollable Ruler',
        'category': 'Convert',
        'tag': 'Screen Scale',
        'iconType': 'sizer',
        'isFeatured': false,
        'features': [
          {
            'name': 'Ring Sizer Graph',
            'desc':
                '1:1 precision millimeter coordinate graph, clean micro-stepper adjustment, cm size selector & international standards'
          },
          {
            'name': 'Bangle Sizer Graph',
            'desc':
                '1:1 edge-reaching millimeter coordinate graph, clean micro-stepper adjustment & standard Indian/global sizes'
          },
          {
            'name': 'Watch Strap Caliper',
            'desc':
                '1:1 realistic leather watch strap & physical caliper with 12–26mm slider position bar'
          },
          {
            'name': 'Vertical Edge & Tape Ruler',
            'desc':
                'True 1:1 vertical ruler with mm/cm & inch scales, fullscreen mode & interactive pin markers'
          },
        ],
        'keywords': [
          'sizer',
          'caliper',
          'ruler',
          'ring sizer',
          'ring size',
          'ring',
          'hollow circle',
          'ring diameter',
          'ring circumference',
          'ring formula',
          '6.1*3.140',
          'c = d * 3.1416',
          'finger size',
          'bangle sizer',
          'bangle size',
          'bangle',
          'kangan',
          'kada',
          'bangle diameter',
          'knuckle tape formula',
          'watch strap',
          'strap',
          'strap size',
          'lug width',
          'strap visualizer',
          'leather strap',
          'buckle',
          'stitching',
          'phone edge ruler',
          'flush ruler',
          'edge ruler',
          'full screen ruler',
          'scrollable ruler',
          'scroll ruler',
          'tape measure',
          '100cm',
          '200cm',
          '300cm',
          '320cm',
          'meter banner',
          'inch scale',
          'millimeter',
          'mm',
          'centimeter',
          'cm',
          'meter',
          'inch',
          'pin point',
          'drop pin',
          'checkpoint',
          'screen calibration',
          'naap',
          'scale',
          'paimana',
        ],
        'builder': (context) => SizerScreen(theme: widget.theme),
      },
      {
        'id': 'counters',
        'title': 'Tally Counters',
        'subtitle': 'Multi-counter tracking with step counts',
        'category': 'Calculate',
        'tag': 'Persistent',
        'iconType': 'counters',
        'isFeatured': false,
        'features': [
          {
            'name': 'Multi-Counter System',
            'desc':
                'Create and manage multiple named tally counters simultaneously'
          },
          {
            'name': 'Custom Step Increments',
            'desc': 'Tap +1, +5, +10 or custom step values with haptic clicks'
          },
          {
            'name': 'Persistent Local Storage',
            'desc':
                'Counts automatically saved and preserved across app sessions'
          },
        ],
        'keywords': [
          'tally counters',
          'tally counter',
          'counter',
          'clicker',
          'multi counter',
          'step counter',
          'tasbeeh',
          'mantra counter',
          'attendance counter',
          'lap counter',
          'persistent count',
          'counting',
          'ginti',
          'ginna',
        ],
        'builder': (context) => CountersScreen(theme: widget.theme),
      },
      {
        'id': 'tasks',
        'title': 'Tasks & Notes',
        'subtitle': 'Clean checklist & quick daily memo',
        'category': 'Time & Tasks',
        'tag': 'Checklist',
        'iconType': 'tasks',
        'isFeatured': false,
        'features': [
          {
            'name': 'Clean Checklist',
            'desc':
                'Add, complete, and organize daily tasks with strike-through animations'
          },
          {
            'name': 'Daily Quick Memo',
            'desc': 'Fast scratchpad notes with timestamped entries'
          },
          {
            'name': 'Active & Completed Filters',
            'desc': 'Easily filter completed items or clear finished tasks'
          },
        ],
        'keywords': [
          'tasks',
          'notes',
          'todo',
          'to-do',
          'checklist',
          'daily memo',
          'task organizer',
          'memo',
          'quick notes',
          'scratchpad',
          'completed tasks',
          'productivity',
          'planner',
          'reminders',
          'suchi',
          'kaam',
        ],
        'builder': (context) => TasksScreen(theme: widget.theme),
      },
      {
        'id': 'calendar',
        'title': 'Calendar',
        'subtitle': 'International days, swipe navigation & reminders',
        'category': 'Time & Tasks',
        'tag': 'Global & Personal',
        'iconType': 'calendar',
        'isFeatured': true,
        'features': [
          {
            'name': 'Horizontal Month Swipe',
            'desc':
                'Slide smoothly between months with exact mathematical weekday alignment'
          },
          {
            'name': 'Pure Red Sundays',
            'desc':
                'All Sunday dates rendered in striking pure red typography matching calendar conventions'
          },
          {
            'name': 'Universal Celebration Days',
            'desc':
                'Fixed annual worldwide international days with vector icons & themed containers'
          },
          {
            'name': 'Personal Event & Note Reminders',
            'desc':
                'Add birthdays, anniversaries, meetings with alarm notifications and repeat cycles'
          },
          {
            'name': 'Annual & Monthly Recurrence',
            'desc':
                'Configurable repeat rules (yearly, monthly, weekly) for recurring events'
          },
          {
            'name': 'Tasks Checklist Synchronization',
            'desc':
                'Personal calendar events automatically sync with your Tasks & Notes checklist'
          },
        ],
        'keywords': [
          'calendar',
          'calender',
          'date',
          'month',
          'year',
          'swipe calendar',
          'horizontal swipe',
          'sunday',
          'pure red sunday',
          'red sunday',
          'international days',
          'world days',
          'un days',
          'celebration',
          'observance',
          'birthday',
          'anniversary',
          'reminder',
          'personal note',
          'instruction',
          'repeat',
          'annual reminder',
          'monthly reminder',
          'task sync',
          'schedule',
          'panchang',
          'tarikh',
          'mahina',
          'sal',
          'din',
          'event reminder',
        ],
        'builder': (context) => CalendarScreen(theme: widget.theme),
      },
      {
        'id': 'currency',
        'title': 'Currency Converter',
        'subtitle': 'Live forex rates, vector symbols & last updated',
        'category': 'Convert',
        'tag': 'Forex',
        'iconType': 'currency',
        'isFeatured': false,
        'features': [
          {
            'name': 'Real-Time Forex API',
            'desc':
                'Live exchange rates automatically synced when device has active internet'
          },
          {
            'name': 'Last Updated Timestamp',
            'desc':
                'Clean small font timestamp displaying exact last sync time & date'
          },
          {
            'name': 'Currency Names & SVG Symbols',
            'desc':
                'Full currency names with stylized vector SVG symbols (\$, ₹, €, £, ¥, ₩)'
          },
          {
            'name': 'Global Currency Exchange',
            'desc':
                'USD, INR, EUR, GBP, JPY, AUD, CAD, CNY, SGD, CHF, AED & 30+ currencies'
          },
        ],
        'keywords': [
          'currency converter',
          'currency',
          'forex',
          'exchange rate',
          'foreign exchange',
          'live rate',
          'real time currency',
          'real time exchange',
          'forex api',
          'last updated',
          'currency name',
          'currency sign',
          'svg symbol',
          'usd',
          'dollar',
          'inr',
          'rupee',
          'eur',
          'euro',
          'gbp',
          'pound',
          'jpy',
          'yen',
          'aud',
          'cad',
          'cny',
          'sgd',
          'chf',
          'aed',
          'dirham',
          'money',
          'cash',
          'rate',
          'money converter',
          'paisa',
          'mudra',
        ],
        'builder': (context) => CurrencyScreen(theme: widget.theme),
      },
      {
        'id': 'password',
        'title': 'Password Generator',
        'subtitle': 'Cryptographic entropy & custom rules',
        'category': 'Time & Tasks',
        'tag': 'Security',
        'iconType': 'password',
        'isFeatured': false,
        'features': [
          {
            'name': 'Cryptographic Random Generator',
            'desc': 'High-entropy secure password generation using CSPRNG'
          },
          {
            'name': 'Custom Rule Sliders',
            'desc':
                'Configure uppercase, lowercase, numbers, special symbols & length (4-64 chars)'
          },
          {
            'name': 'Password Strength Meter',
            'desc': 'Real-time bit-entropy evaluation and visual strength bar'
          },
          {
            'name': 'One-Tap Secure Copy',
            'desc': 'Instant clipboard copy with safety clearing'
          },
        ],
        'keywords': [
          'password generator',
          'password',
          'secure password',
          'random password',
          'security',
          'cryptographic entropy',
          'entropy',
          'pin generator',
          'strong password',
          'custom rules',
          'symbols',
          'digits',
          'copy password',
          'credentials',
          'passcode',
          'suraksha',
          'chabhi',
        ],
        'builder': (context) => PasswordGeneratorScreen(theme: widget.theme),
      },
      {
        'id': 'browser',
        'title': 'Browser',
        'subtitle': 'Fast web search, built-in VPN, full-screen & zero history',
        'category': 'Time & Tasks',
        'tag': 'Web Utility',
        'iconType': 'browser',
        'isFeatured': false,
        'features': [
          {
            'name': 'Direct Web Search',
            'desc':
                'Enlarged address bar with instant search and responsive send action button'
          },
          {
            'name': 'Built-in Encrypted VPN',
            'desc':
                'Ultra-fast private relay tunnel with encrypted DNS, masked virtual IP and zero device history'
          },
          {
            'name': 'Full Screen & Hover Modes',
            'desc':
                'Toggle instantly between sleek hover bottom sheet and edge-to-edge full device screen'
          },
          {
            'name': 'Web Media Downloader',
            'desc':
                'Direct device downloader to stream and save videos, images, and files with live download manager'
          },
        ],
        'keywords': [
          'browser',
          'web browser',
          'web search',
          'search web',
          'web',
          'internet',
          'vpn',
          'encrypted vpn',
          'private relay',
          'full screen browser',
          'secure browser',
          'url',
          'search engine',
          'google',
          'download video',
          'download image',
          'video downloader',
          'image downloader',
          'media downloader',
          'download manager',
          'save to device',
          'save to files',
          'save image',
          'save video',
          'clean browser',
          'no suggestions',
          'private browsing',
          'incognito',
          'zero history',
          'webview',
          'surf',
          'net',
        ],
        'builder': (context) => BrowserScreen(theme: widget.theme),
      },
      {
        'id': 'games',
        'title': 'Games',
        'subtitle': 'Ludo, UNO, Snake & Ladder, Tic-Tac-Toe, Tetris & Snake',
        'category': 'Time & Tasks',
        'tag': 'Arcade & Board',
        'iconType': 'games',
        'isFeatured': false,
        'features': [
          {
            'name': 'Ludo Board Game',
            'desc':
                'Classic board game with animated token movement paths, animated dice roll & multi-color pawns'
          },
          {
            'name': 'UNO Card Game',
            'desc':
                'Full card deck with animated card drops, draw 2, draw 4, skip, reverse & opponent animations'
          },
          {
            'name': 'Snake & Ladder',
            'desc':
                'Realistic SVG snakes with defined mouths & tails, authentic step ladders, and animated piece movement'
          },
          {
            'name': 'Tic-Tac-Toe',
            'desc':
                'Clean 3x3 grid with win/lose/draw modal popups, custom player icons & bot difficulty'
          },
          {
            'name': 'Retro Snake Arcade',
            'desc':
                'Classic arcade snake with golden apple power-ups, smooth controls & score tracking'
          },
          {
            'name': 'Tetris Block Puzzle',
            'desc':
                'Block falling puzzle arcade with line clearing and score levels'
          },
          {
            'name': 'Player Selection & Options',
            'desc':
                'Pick your player side, bot vs human mode & toggle game options with hide/unhide button'
          },
        ],
        'keywords': [
          'game',
          'games',
          'mini game',
          'ludo',
          'uno',
          'snake and ladder',
          'snakes and ladders',
          'saanp seedhi',
          'snake & ladder',
          'tic tac toe',
          'tic-tac-toe',
          'noughts and crosses',
          'xo',
          'tetris',
          'brick game',
          'retro snake',
          'snake game',
          'snake',
          'golden apple',
          'arcade',
          'board game',
          'dice',
          'dice roll',
          'animated tokens',
          'opponent animation',
          'card animation',
          'svg snake',
          'svg ladder',
          'win popup',
          'lose popup',
          'draw popup',
          'player selection',
          'hide unhide options',
          'bot',
          'multiplayer',
          'khel',
          'maza',
        ],
        'builder': (context) => GamesScreen(theme: widget.theme),
      },
      {
        'id': 'recorder',
        'title': 'Noise Capture',
        'subtitle': 'Live dB gauge, noise safety & audio capture',
        'category': 'Time & Tasks',
        'tag': 'Acoustic dB',
        'iconType': 'recorder',
        'isFeatured': false,
        'features': [
          {
            'name': 'Live Decibel (dB) Meter',
            'desc':
                'Real-time acoustic loudness measurement with circular needle gauge'
          },
          {
            'name': 'Noise Safety & Harm Levels',
            'desc':
                'Color-coded safety zones (Quiet <40dB, Normal 40-70dB, Loud 70-85dB, Dangerous >85dB)'
          },
          {
            'name': 'Live Waveform Visualizer',
            'desc':
                'Dynamic sound wave visualizer reflecting ambient microphone amplitude'
          },
          {
            'name': 'High-Fidelity Audio Recorder',
            'desc':
                'Crystal clear voice and audio recording with pause, resume & instant playback'
          },
        ],
        'keywords': [
          'noisecapture',
          'noise capture',
          'noise meter',
          'decibel meter',
          'decibel',
          'db',
          'sound level',
          'noise check',
          'sound meter',
          'audio recorder',
          'voice recorder',
          'microphone',
          'mic',
          'sound wave',
          'waveform',
          'harm level',
          'safe level',
          'hearing protection',
          'acoustic',
          'loudness',
          'volume meter',
          'audio recording',
          'voice memo',
          'awaaz',
          'shor',
          'dhwani',
        ],
        'builder': (context) => SoundRecorderScreen(theme: widget.theme),
      },
      {
        'id': 'radio',
        'title': 'FM Radio',
        'subtitle':
            'Retro FM tuner, area auto-scan, recording & 3D Global Globe',
        'category': 'Time & Tasks',
        'tag': 'Global FM',
        'iconType': 'radio',
        'isFeatured': false,
        'features': [
          {
            'name': 'Retro 2D FM Radio Deck',
            'desc':
                'Theme-matched retro radio with telescopic antenna, analog 87.5-108 MHz dial & channel switches'
          },
          {
            'name': 'Area Auto-Scan & Manual Add',
            'desc':
                'One-tap area station finder, direct station switch, manual station add & favorites'
          },
          {
            'name': 'Wired Antenna / BT / Speaker Routing',
            'desc':
                'Live output routing between wired earphone antenna, Bluetooth headset & phone speaker'
          },
          {
            'name': 'Global 3D Globe & Live Recorder',
            'desc':
                'Interactive rotating 3D Earth map with live worldwide radio API & direct MP3 stream recorder'
          },
        ],
        'keywords': [
          'fm radio',
          'radio',
          'fm',
          'tuner',
          'antenna',
          'wired radio',
          'bluetooth radio',
          'global radio',
          'world radio',
          '3d globe',
          'globe',
          'stations',
          'auto scan',
          'record radio',
          'mirchi',
          'red fm',
          'radio city',
          'akashvani',
          'vividh bharati',
          'music',
          'live radio',
          'gaana',
          'channel',
        ],
        'builder': (context) => FmRadioScreen(theme: widget.theme),
      },
      {
        'id': 'finance_kit',
        'title': 'Finance Kit',
        'subtitle': 'GST, EMI, SIP/FD, Discount & Split Bill calculator',
        'category': 'Calculate',
        'tag': 'Money',
        'iconType': 'finance_kit',
        'isFeatured': true,
        'features': [
          {
            'name': 'GST & Tax Breakdown',
            'desc':
                'Add or remove GST (5/12/18/28% or custom) with CGST, SGST & IGST split'
          },
          {
            'name': 'Loan EMI & Amortization',
            'desc':
                'Monthly EMI, principal vs interest donut chart & yearly payoff schedule'
          },
          {
            'name': 'SIP, FD, RD, Discount & Split Bill',
            'desc':
                'Step-up SIP, compounding FD/RD, stacked discounts & group bill splitter'
          },
        ],
        'keywords': [
          'finance kit',
          'finance',
          'money',
          'gst',
          'tax',
          'cgst',
          'sgst',
          'igst',
          'emi',
          'loan',
          'interest',
          'sip',
          'fd',
          'rd',
          'mutual fund',
          'discount',
          'sale',
          'coupon',
          'split bill',
          'bill split',
          'tip',
          'udhar',
          'paisa',
          'hisab',
        ],
        'builder': (context) => FinanceKitScreen(theme: widget.theme),
      },
      {
        'id': 'steps',
        'title': 'Step Counter',
        'subtitle': 'Hardware-synced pedometer, distance, speed & walk trail',
        'category': 'Time & Tasks',
        'tag': 'Pedometer',
        'iconType': 'steps',
        'isFeatured': true,
        'features': [
          {
            'name': 'Hardware Step Tracking',
            'desc':
                'Real-time step counter synced with device accelerometer & pedometer sensors'
          },
          {
            'name': 'Distance & Avg Speed',
            'desc':
                'Precision walking distance, active calories burned & average walking speed'
          },
          {
            'name': 'Historical Activity Graph',
            'desc':
                'Clean single-bar toggle for 7D, 1M, 3M, 6M & 1Y activity trends'
          },
          {
            'name': 'Walk Trail Map',
            'desc':
                'Precision GPS street trail with speed-colored segments & waypoints'
          },
        ],
        'keywords': [
          'step counter',
          'steps',
          'pedometer',
          'walk',
          'walking',
          'distance',
          'speed',
          'calories',
          'fitness',
          'health',
          'tracker',
          'walk trail',
          'route map',
          'trajectory',
          'gps',
          'kadam',
          'chalna',
          'speed meter',
        ],
        'builder': (context) => StepCounterScreen(theme: widget.theme),
      },
      {
        'id': 'weather',
        'title': 'Weather',
        'subtitle': 'Live weather, 14-day trend, AQI mascot & lunar trajectory',
        'category': 'Time & Tasks',
        'tag': 'Weather & AQI',
        'iconType': 'weather',
        'isFeatured': true,
        'features': [
          {
            'name': 'Atmospheric Dynamic Landscape',
            'desc':
                'Bold SVG Sun trajectory, 8-phase lunar cycle, gently drifting scattered clouds, rain streaks, lightning bolts & tornado disasters'
          },
          {
            'name': 'AQI Reactive Tooler Character',
            'desc':
                'Custom vector character reacting to AQI (Smiling -> Coughing -> N95 Mask -> Oxygen Cylinder & Mask)'
          },
          {
            'name': '14-Day Past & Forecast Visualizer',
            'desc':
                'Interactive 7-day past history + 7-day future weather trends with °C and °F unit toggle'
          },
          {
            'name': 'Astronomical Moon Phase Engine',
            'desc':
                'Accurate moon phase rendering (New Moon, Crescents, Quarters, Gibbous, Full Moon) with illumination %'
          },
          {
            'name': 'Dynamic Ecology & AQI Trees',
            'desc':
                'Lush swaying trees & flying birds during clean air vs. bare dry branches & heavy smog during high AQI'
          },
        ],
        'keywords': [
          'weather',
          'mausam',
          'climate',
          'temperature',
          'aqi',
          'air quality',
          'forecast',
          'sun',
          'moon',
          'moon phase',
          'rain',
          'clouds',
          'thunder',
          'lightning',
          'tornado',
          'twister',
          'disaster',
          'atmosphere',
          'hawa',
          'badal',
          'garaj',
        ],
        'builder': (context) => WeatherScreen(theme: widget.theme),
      },
      {
        'id': 'number',
        'title': 'Number',
        'subtitle': 'Count Words, Roman, Binary & Properties',
        'category': 'Calculate',
        'tag': 'Numerals',
        'iconType': 'number',
        'isFeatured': true,
        'features': [
          {
            'name': 'Proper Count Names (Indian & International)',
            'desc':
                'Instant Ten, Hundred, Thousand, Lakh, Crore, Arab, Kharab & Million/Billion word readout'
          },
          {
            'name': 'Roman Numeral Converter',
            'desc':
                'Standard Roman numerals plus vinculum overline notation for large numbers'
          },
          {
            'name': 'Binary & Base Conversion',
            'desc':
                'Grouped Base-2 Binary, Octal, Hexadecimal, Base 36, Scientific Notation & Ordinals'
          },
          {
            'name': 'Math & Cultural Forms',
            'desc':
                'Prime factorization, exact roots, digit sum, Hindi Devanagari, Morse code & Tally marks'
          },
        ],
        'keywords': [
          'number',
          'numbers',
          'number system',
          'count',
          'count name',
          'words',
          'spelling',
          'ten',
          'hundred',
          'thousand',
          'lakh',
          'crore',
          'million',
          'billion',
          'roman',
          'roman numeral',
          'binary',
          'hex',
          'hexadecimal',
          'octal',
          'prime',
          'factors',
          'scientific notation',
          'hindi',
          'devanagari',
          'morse',
          'tally',
          'ginti',
          'ank',
          'sankhya',
        ],
        'builder': (context) => NumberScreen(theme: widget.theme),
      },
      {
        'id': 'nfc',
        'title': 'NFC Reader',
        'subtitle': 'Read, Write, Clone, Memory HEX & Tasks',
        'category': 'Hardware',
        'tag': 'Hardware',
        'iconType': 'nfc',
        'isFeatured': true,
        'features': [
          {
            'name': 'Full Tag Hardware Reader',
            'desc':
                'Reads ISO 14443-A/B, NTAG213/215/216, UID, ATQA, SAK, Memory Pages & NDEF Records'
          },
          {
            'name': 'Universal NDEF Writer',
            'desc':
                'Write URLs, Text, Wi-Fi auto-join (WFA), Business Cards (vCard), Phone, SMS, Email & Apps'
          },
          {
            'name': 'Tag Tools & Raw Memory HEX',
            'desc':
                'Copy Tag, Copy to Infinity, Erase, Lock Read-Only, NTAG Password, Raw HEX Dump & APDU'
          },
          {
            'name': 'NFC Task Automations',
            'desc':
                'Conditional scan counter routines, URL triggers, clipboard & tooler:// task launcher tags'
          },
        ],
        'keywords': [
          'nfc',
          'nfc reader',
          'nfc writer',
          'rfid',
          'tag',
          'ndef',
          'ntag',
          'ntag213',
          'ntag215',
          'business card',
          'vcard',
          'wifi tag',
          'clone',
          'copy tag',
          'hex',
          'memory dump',
          'apdu',
          'password lock',
          'contactless',
          'smart card',
          'task tag',
        ],
        'builder': (context) => NfcReaderScreen(theme: widget.theme),
      },
      {
        'id': 'ir_remote',
        'title': 'IR Remote',
        'subtitle': 'Sync IR Sensor & Control Any Home Brand',
        'category': 'Hardware',
        'tag': 'IR Blaster',
        'iconType': 'ir_remote',
        'isFeatured': true,
        'features': [
          {
            'name': 'Hardware IR Sensor Sync',
            'desc':
                'Detects & syncs device IR Blaster (30-60 kHz ConsumerIrManager) with 1-tap diode test'
          },
          {
            'name': 'Universal Home Brand Catalog',
            'desc':
                'Controls TV, AC, Set-Top Box, BLDC Fan, Soundbar, Projector, LED & DSLR across 55+ brands'
          },
          {
            'name': 'Cloud IRDB & Flipper-IRDB API',
            'desc':
                'Live sync with global probonopd/irdb & Flipper-IRDB APIs plus offline profile caching'
          },
          {
            'name': 'Wi-Fi IR Bridge & Code Importer',
            'desc':
                'Custom REST/Webhook API relay, Pair Wizard & Pronto/Flipper .ir/CSV/Hex code import'
          },
        ],
        'keywords': [
          'ir remote',
          'ir',
          'remote',
          'infrared',
          'ir blaster',
          'ir sensor',
          'universal remote',
          'tv remote',
          'ac remote',
          'fan remote',
          'set top box',
          'dth',
          'projector',
          'soundbar',
          'samsung',
          'lg',
          'sony',
          'mi',
          'xiaomi',
          'redmi',
          'tcl',
          'hisense',
          'panasonic',
          'daikin',
          'voltas',
          'bluestar',
          'lloyd',
          'carrier',
          'hitachi',
          'haier',
          'whirlpool',
          'godrej',
          'atomberg',
          'orient',
          'crompton',
          'havells',
          'tata play',
          'airtel',
          'dish tv',
          'jio',
          'epson',
          'benq',
          'jbl',
          'boat',
          'rgb led',
          'canon',
          'nikon',
          'irdb',
          'flipper',
        ],
        'builder': (context) => IrRemoteScreen(theme: widget.theme),
      },
      {
        'id': 'device_test',
        'title': 'Device Test',
        'subtitle': 'Speakers, Screen, Flash, Cam, Biometrics & Sensors',
        'category': 'Hardware',
        'tag': 'Hardware',
        'iconType': 'device_test',
        'isFeatured': true,
        'features': [
          {
            'name': 'Main Speaker & Earpiece Test',
            'desc':
                'Plays randomized chime tones routed distinctly to main speaker or call earpiece'
          },
          {
            'name': 'Screen, Pixel, Touch & Refresh Bar',
            'desc':
                'Color banding, dead/stuck pixel check, multi-touch grid & scrollable FPS rate verify'
          },
          {
            'name': 'Flash, Camera & Biometrics',
            'desc':
                'Torch Blink/Pulse/SOS patterns, real Back & Front Camera previews, Fingerprint & Face Lock'
          },
          {
            'name': 'Full Sensor Audit & Haptics',
            'desc':
                'Start audit checks Gyro, Accel, GPS, BT, Wi-Fi, NFC, IR, Temp, Light, Vibration & Fold hinge'
          },
        ],
        'keywords': [
          'device test',
          'hardware test',
          'phone check',
          'speaker test',
          'earpiece',
          'screen test',
          'color banding',
          'dead pixel',
          'stuck pixel',
          'touch test',
          'refresh rate',
          'hz test',
          'fps',
          'flash test',
          'torch',
          'sos flash',
          'camera test',
          'front camera',
          'back camera',
          'fingerprint',
          'face lock',
          'sensor test',
          'gyroscope',
          'accelerometer',
          'gps test',
          'bluetooth',
          'wifi',
          'nfc sensor',
          'ir blaster',
          'temp sensor',
          'light sensor',
          'fold test',
          'hinge',
          'vibration',
          'haptics',
        ],
        'builder': (context) => DeviceTestScreen(theme: widget.theme),
      },
      {
        'id': 'sos',
        'title': 'SOS',
        'subtitle': 'Hold Siren, Morse Flash, Cyber Cell & Emergency Contacts',
        'category': 'Safety',
        'tag': 'Safety',
        'iconType': 'sos',
        'isFeatured': true,
        'features': [
          {
            'name': 'First-Open Country Emergency Sync',
            'desc':
                'Syncs once on app open to show local Police, Fire, Ambulance, Cyber Cell & US 911'
          },
          {
            'name': 'Hold-to-Siren Big Red SOS Button',
            'desc':
                'Hold for loud max-volume alarm siren, perimeter screen glow & Slide-to-Stop lock'
          },
          {
            'name': 'Flash & Morse Signal Toggle',
            'desc':
                'Continuous blink, SOS, HELP, or DANGER patterns via camera torch & screen blink'
          },
          {
            'name': 'Auto Location .TXT Download',
            'desc':
                'Automatically saves your last coordinates and Maps link into Downloads/Tooler_SOS'
          },
        ],
        'keywords': [
          'sos',
          'emergency',
          'help',
          'danger',
          'police',
          'ambulance',
          'fire',
          '911',
          '112',
          '100',
          'cyber cell',
          'cyber crime',
          '1930',
          'cert-in',
          'siren',
          'alarm',
          'morse code',
          'flash sos',
          'screen glow',
          'location txt',
          'safety',
          'bacchao',
          'madad',
          'women helpline',
          'child helpline',
        ],
        'builder': (context) => SosScreen(theme: widget.theme),
      },
      {
        'id': 'table',
        'title': 'Table',
        'subtitle':
            'Multiply 1–1L, Periodic 118, Roman, Binary, Greek & Science',
        'category': 'Calculate',
        'tag': 'Reference',
        'iconType': 'table',
        'isFeatured': true,
        'features': [
          {
            'name': 'Multiplication Tables (1 to 1,00,000)',
            'desc':
                'Type any digit or pick suggestions for instant clean Material list tables'
          },
          {
            'name': 'Interactive 118 Periodic Table + Blocks',
            'desc':
                'Side-swipe chart with s/p/d/f block filters, category highlights & Bohr electron shells'
          },
          {
            'name': 'Roman, Binary, Greek & Even/Odd Tables',
            'desc':
                'Alpha-Beta-Gamma-Delta letters, Binary bases, Logic Gates & Parity pairs up to 1 Lakh'
          },
          {
            'name': 'Math, Physics & Biology Reference',
            'desc':
                'Squares/Cubes, Trig, Primes, CODATA Constants, EM Spectrum, Blood Groups & Vitamins'
          },
        ],
        'keywords': [
          'table',
          'tables',
          'pahada',
          'multiplication',
          'multiply',
          '1 lakh',
          '100000',
          'periodic table',
          'chemistry',
          'elements',
          's block',
          'p block',
          'd block',
          'f block',
          'electron shell',
          'bohr',
          'roman table',
          'binary table',
          'greek',
          'alpha',
          'beta',
          'gamma',
          'delta',
          'omega',
          'even odd',
          'math table',
          'physics constants',
          'biology',
          'blood group',
          'vitamins',
          'dna',
          'trig table',
          'squares',
          'cubes',
        ],
        'builder': (context) => TableScreen(theme: widget.theme),
      },
      {
        'id': 'qr_scan',
        'title': 'QR Scan',
        'subtitle': 'API Scanner, Browser Push & Free QR Studio',
        'category': 'Utilities',
        'tag': 'Scanner',
        'iconType': 'qr_scan',
        'isFeatured': true,
        'features': [
          {
            'name': 'Animated Laser Scanner + Internet API',
            'desc':
                'Hardware Camera2 + ZXing decoder with redirect resolution & OpenFoodFacts lookup'
          },
          {
            'name': 'Direct Browser Push & Universal Payloads',
            'desc':
                'Instantly moves scanned websites, UPI, Wi-Fi, contacts & events into action'
          },
          {
            'name': 'QR Generator (Link, Text, Wi-Fi, Contact, UPI, Event)',
            'desc':
                'Full payload creation with Share, Save, Gallery Export & Copy Text actions'
          },
          {
            'name': 'Free Custom QR Style Studio',
            'desc':
                'Custom colours, dot shapes, center logo/image & 4K high-resolution PNG unlocked free'
          },
        ],
        'keywords': [
          'qr',
          'qr scan',
          'qr code',
          'scanner',
          'barcode',
          'qr generator',
          'make qr',
          'create qr',
          'wifi qr',
          'upi qr',
          'vcard',
          'link qr',
          'browser push',
          'api scanner',
          'custom logo qr',
          'free style',
        ],
        'builder': (context) => QrScanScreen(theme: widget.theme),
      },
      {
        'id': 'clone',
        'title': 'Clone',
        'subtitle': 'Fake Call & Direct Message Notification Assign',
        'category': 'Utilities',
        'tag': 'Simulator',
        'iconType': 'clone',
        'isFeatured': true,
        'features': [
          {
            'name': 'Fake Call Assign & Exact Scheduler',
            'desc':
                'Schedule fake incoming calls for any date & time with Google, Apple, Samsung & Tooler Call UIs'
          },
          {
            'name': 'Multiple Fake Users with DP & Call BG',
            'desc':
                'Create 1 or multiple fake profiles with custom Fake Name, Fake Number, DP avatar & Call BG wallpaper'
          },
          {
            'name': 'Full Working In-Call Screen',
            'desc':
                'Live duration timer, DTMF Keypad, Mute, Speaker, Hold, Record, Bluetooth, Notes & Proximity ear screen-off'
          },
          {
            'name': 'Fake Message Direct Notification',
            'desc':
                'Direct notification only with DP, Mark as read & inline Reply without opening any app'
          },
        ],
        'keywords': [
          'clone',
          'fake call',
          'fake message',
          'fake sms',
          'prank call',
          'call assign',
          'message assign',
          'schedule call',
          'google dialer',
          'apple call ui',
          'samsung call ui',
          'caller dp',
          'background image',
          'mark read',
          'reply notification',
          'simulator',
        ],
        'builder': (context) => CloneScreen(theme: widget.theme),
      },
      {
        'id': 'ocr_scanner',
        'title': 'OCR Scanner',
        'subtitle': 'On-device image text extractor & Notes export',
        'category': 'Text & Media',
        'tag': 'Offline OCR',
        'iconType': 'ocr_scanner',
        'isFeatured': true,
        'features': [
          {
            'name': 'Camera & Gallery OCR',
            'desc': 'Extract printed text locally on Android with zero cloud upload'
          },
          {
            'name': 'Copy & Save to Tasks & Notes',
            'desc': 'Edit recognized text and save straight into your notes'
          },
        ],
        'keywords': [
          'ocr',
          'text scanner',
          'scan text',
          'image to text',
          'extract text',
          'document scan',
          'receipt scan',
        ],
        'builder': (context) => OcrScannerScreen(theme: widget.theme),
      },
      {
        'id': 'color_picker',
        'title': 'Color Picker',
        'subtitle': 'Eyedropper, HEX/RGB/HSL & palette extractor',
        'category': 'Text & Media',
        'tag': 'Design',
        'iconType': 'color_picker',
        'isFeatured': true,
        'features': [
          {
            'name': 'Image Eyedropper & Dominant Palette',
            'desc': 'Sample exact pixels and extract 6-color swatches from photos'
          },
          {
            'name': 'HEX / RGB / HSL & Harmonies',
            'desc': 'Copy CSS variables, Dart tokens & check WCAG contrast'
          },
        ],
        'keywords': [
          'color picker',
          'colour picker',
          'eyedropper',
          'hex',
          'rgb',
          'hsl',
          'palette',
          'swatch',
          'wcag',
        ],
        'builder': (context) => ColorPickerScreen(theme: widget.theme),
      },
    ];
    _appendIntegratedKeywords();
  }

  void _appendIntegratedKeywords() {
    const extras = <String, List<String>>{
      'secure_folder': ['exif', 'metadata', 'strip exif', 'gps metadata', 'xmp', 'iptc'],
      'tasks': ['text diff', 'diff', 'dedupe', 'deduplicator', 'duplicate lines', 'compare text'],
      'recorder': ['metronome', 'bpm', 'pitch tuner', 'tuner', 'guitar tuner', 'a440', 'reference tone'],
      'speed_test': ['subnet', 'cidr', 'ipv4', 'ipv6', 'netmask', 'network calculator', 'wildcard'],
      'sizer': ['dpi', 'ppi', 'aspect ratio', 'screen ruler', 'diagonal', 'display density'],
      'device_test': ['wifi signal', 'bluetooth signal', 'rssi', 'dbm', 'signal meter', 'ble scan', 'dpi'],
    };
    for (final t in _tools) {
      final add = extras[t['id']];
      if (add != null) {
        final kws = List<String>.from((t['keywords'] as List<dynamic>?)?.map((e) => e.toString()) ?? const []);
        for (final k in add) {
          if (!kws.contains(k)) kws.add(k);
        }
        t['keywords'] = kws;
      }
    }
  }

  SearchCalcSuggestion? get _searchCalcSuggestion => _searchQuery.isEmpty
      ? null
      : CalculatorMath.tryEvaluateSearch(_searchController.text);

  UnitConversionResult? get _searchUnitSuggestion => _searchQuery.isEmpty
      ? null
      : UnitSearchConverter.tryConvert(_searchController.text);

  bool get _isSearchMathQuery =>
      _searchQuery.isNotEmpty &&
      CalculatorMath.isSearchMathCandidate(_searchController.text);

  List<Map<String, dynamic>> get _filteredTools {
    final Map<String, Map<String, dynamic>> byId = {
      for (final t in _tools) t['id'] as String: t,
    };
    final orderedTools = _orderedToolIds
        .map((id) => byId[id])
        .whereType<Map<String, dynamic>>()
        .toList();

    if (_searchQuery.isEmpty) {
      return orderedTools
          .where((t) => !_hiddenToolIds.contains(t['id'] as String))
          .map((t) => Map<String, dynamic>.from(t))
          .toList();
    }

    final query = _searchQuery.trim().toLowerCase();
    final queryTokens =
        query.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();

    final List<Map<String, dynamic>> scored = [];

    for (final rawTool in orderedTools) {
      final tool = Map<String, dynamic>.from(rawTool);
      final title = (tool['title'] as String? ?? '').toLowerCase();
      final subtitle = (tool['subtitle'] as String? ?? '').toLowerCase();
      final tag = (tool['tag'] as String? ?? '').toLowerCase();
      final keywords = (tool['keywords'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList();
      final features = (tool['features'] as List<dynamic>? ?? [])
          .cast<Map<String, String>>();

      int score = 0;
      String? matchedSnippet;

      // 1. Direct Title Match
      if (title == query) {
        score += 2000;
        matchedSnippet = 'Direct tool title match';
      } else if (title.startsWith(query)) {
        score += 1200;
        matchedSnippet = 'Tool: ${tool['title']}';
      } else if (title.contains(query)) {
        score += 800;
        matchedSnippet = 'Tool: ${tool['title']}';
      }

      // 2. Sub-Feature Deep Scan
      for (final feat in features) {
        final featName = (feat['name'] ?? '').toLowerCase();
        final featDesc = (feat['desc'] ?? '').toLowerCase();

        if (featName == query) {
          score += 1500;
          matchedSnippet ??= 'Feature: ${feat['name']}';
        } else if (featName.contains(query)) {
          score += 1000;
          matchedSnippet ??= 'Feature: ${feat['name']}';
        } else if (featDesc.contains(query)) {
          score += 650;
          matchedSnippet ??= '${feat['name']} (${feat['desc']})';
        } else if (queryTokens.isNotEmpty &&
            queryTokens
                .every((t) => featName.contains(t) || featDesc.contains(t))) {
          score += 550;
          matchedSnippet ??= '${feat['name']}';
        }
      }

      // 3. Keyword / Alias Scan
      for (final kw in keywords) {
        final kwLower = kw.toLowerCase();
        if (kwLower == query) {
          score += 900;
          matchedSnippet ??= 'Matches: $kw';
        } else if (kwLower.contains(query)) {
          score += 450;
          matchedSnippet ??= 'Matches: $kw';
        }
      }

      // 4. Subtitle and Tag Scan
      if (subtitle.contains(query)) {
        score += 300;
        matchedSnippet ??= tool['subtitle'];
      }
      if (tag.contains(query)) {
        score += 250;
        matchedSnippet ??= 'Tag: ${tool['tag']}';
      }

      // 5. Multi-token partial matches
      if (queryTokens.length > 1) {
        int tokenMatches = 0;
        for (final token in queryTokens) {
          if (title.contains(token) ||
              subtitle.contains(token) ||
              tag.contains(token) ||
              keywords.any((kw) => kw.toLowerCase().contains(token)) ||
              features.any((f) =>
                  (f['name'] ?? '').toLowerCase().contains(token) ||
                  (f['desc'] ?? '').toLowerCase().contains(token))) {
            tokenMatches++;
          }
        }
        if (tokenMatches == queryTokens.length) {
          score += 600;
        } else if (tokenMatches > 0) {
          score += tokenMatches * 100;
        }
      }

      if (score > 0) {
        tool['_score'] = score;
        tool['searchHighlight'] = matchedSnippet;
        scored.add(tool);
      }
    }

    if (_isSearchMathQuery) {
      final calcRaw = byId['calc'];
      if (calcRaw != null) {
        final String calcHighlight = _searchCalcSuggestion != null
            ? 'Open in Calculator'
            : 'Calculate in Calculator';
        final existingIdx = scored.indexWhere((t) => t['id'] == 'calc');
        if (existingIdx != -1) {
          scored[existingIdx]['_score'] = 2500;
          scored[existingIdx]['searchHighlight'] ??= calcHighlight;
        } else {
          final calcTool = Map<String, dynamic>.from(calcRaw);
          calcTool['_score'] = 2500;
          calcTool['searchHighlight'] = calcHighlight;
          scored.add(calcTool);
        }
      }
    }

    scored.sort((a, b) => (b['_score'] as int).compareTo(a['_score'] as int));
    return scored;
  }

  /// Opens any tool in the sleek Pop-up Hover Page
  void _openTool(Map<String, dynamic> tool, {Widget? childOverride}) {
    SoundService().playClick();
    _searchFocusNode.unfocus();
    FocusScope.of(context).unfocus();
    final toolId = tool['id'] as String?;
    if (toolId != null && toolId.isNotEmpty) {
      _recordRecentTool(toolId);
    }

    Widget? resolvedChild = childOverride;
    if (resolvedChild == null && tool['id'] == 'calc' && _isSearchMathQuery) {
      final String? expr = _searchCalcSuggestion?.expression ??
          CalculatorMath.normalizeSearchExpression(_searchController.text);
      if (expr != null && expr.isNotEmpty) {
        resolvedChild = CalculatorScreen(
          theme: widget.theme,
          initialExpression: expr,
        );
      }
    }

    _isRouteVisible = false;
    _syncHomeBackgroundActivity();
    ToolerHoverSheet.show(
      context: context,
      title: tool['title'],
      subtitle: tool['subtitle'],
      tag: tool['tag'],
      theme: widget.theme,
      child: resolvedChild ?? (tool['builder'] as WidgetBuilder)(context),
    ).then((_) {
      if (mounted) {
        _isRouteVisible = true;
        _syncHomeBackgroundActivity();
        _searchFocusNode.unfocus();
        FocusScope.of(context).unfocus();
      }
    });
  }

  void _openSettings() {
    SoundService().playClick();
    _searchFocusNode.unfocus();
    FocusScope.of(context).unfocus();
    _isRouteVisible = false;
    _syncHomeBackgroundActivity();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => SettingsScreen(
          theme: widget.theme,
          onThemeChanged: widget.onThemeChanged,
          onRestartToWelcome: widget.onRestartToWelcome,
          onOpenCustomizeHome: _openCustomizeHomeSheet,
          onOpenHomeLayout: (hostCtx, hostTheme) => _openCustomizeHomeSheet(
            hostContext: hostCtx,
            hostTheme: hostTheme,
          ),
        ),
      ),
    ).then((_) {
      if (mounted) {
        _isRouteVisible = true;
        _syncHomeBackgroundActivity();
        _handleAppUpdateChanged();
        unawaited(_refreshOnlineStatus());
        unawaited(_loadToolOrder());
        _searchFocusNode.unfocus();
        FocusScope.of(context).unfocus();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final isDark = theme.isDark;
    final mqPadding = MediaQuery.paddingOf(context);
    final mqViewPadding = MediaQuery.viewPaddingOf(context);
    final double topInset = math.max(mqPadding.top, mqViewPadding.top);
    final double bottomInset = mqPadding.bottom;

    return GestureDetector(
      onTap: () {
        if (_searchFocusNode.hasFocus) {
          _searchFocusNode.unfocus();
        }
        FocusScope.of(context).unfocus();
      },
      behavior: HitTestBehavior.translucent,
      child: Scaffold(
        backgroundColor: theme.bg,
        body: Stack(
          children: [
            // Edge-to-edge scrollable content passing cleanly behind status bar & blurred Tooler header
            Positioned.fill(
              child: NotificationListener<ScrollNotification>(
                key: const ValueKey<String>('home_pull_to_refresh'),
                onNotification: _handleScrollNotification,
                child: CustomScrollView(
                  controller: _scrollController,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(
                      decelerationRate: ScrollDecelerationRate.normal,
                    ),
                  ),
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        20,
                        topInset + 92.0,
                        20,
                        bottomInset + 40.0,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // A. Hero Banner Card with 2D Artwork (Lamp & Desk) & Search Bar
                            RepaintBoundary(
                              child: _buildHeroBanner(isDark),
                            ),

                            const SizedBox(height: 14),

                            // B. Unified 2-Column Side-by-Side Reorderable Grid of ALL Sections
                            RepaintBoundary(
                              child: _buildToolsGrid(isDark),
                            ),

                            const SizedBox(height: 12),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // 1. Auto-hiding Floating Header: Progressive Soft Blur & Fade + Slide Up/Down
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: AnimatedBuilder(
                animation: _headerAnimController,
                builder: (context, child) {
                  return IgnorePointer(
                    ignoring: _headerAnimController.value < 0.08,
                    child: child,
                  );
                },
                child: SlideTransition(
                  position: _headerSlideAnim,
                  child: FadeTransition(
                    opacity: _headerFadeAnim,
                    child: _buildTopBar(isDark, topInset: topInset),
                  ),
                ),
              ),
            ),

            // 2. Upgraded Top Pull-to-Refresh Floating Pill (centered below header)
            Positioned(
              top: topInset + 54.0,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Center(
                  child: ValueListenableBuilder<_HomePullRefreshState>(
                    valueListenable: _pullRefreshNotifier,
                    builder: (context, refreshState, _) {
                      return _HomePullRefreshPill(
                        state: refreshState,
                        theme: theme,
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Strictly non-overlapping horizontal blur slices sharing one BackdropGroup snapshot
  // (avoids cascading 7-layer GPU saveLayer blur passes per scroll frame).
  static const List<({double topFrac, double bottomFrac, double sigma})>
      _headerBlurBands = [
    (topFrac: 0.00, bottomFrac: 0.44, sigma: 8.5),
    (topFrac: 0.44, bottomFrac: 0.58, sigma: 6.2),
    (topFrac: 0.58, bottomFrac: 0.70, sigma: 4.4),
    (topFrac: 0.70, bottomFrac: 0.81, sigma: 3.0),
    (topFrac: 0.81, bottomFrac: 0.91, sigma: 1.8),
    (topFrac: 0.91, bottomFrac: 1.00, sigma: 0.9),
  ];

  /// -------------------------------------------------------------------------
  /// 1. Floating Header: Progressive Soft Blur + Seamless Bottom Fade + Logo
  /// -------------------------------------------------------------------------
  Widget _buildTopBar(bool isDark, {required double topInset}) {
    final theme = widget.theme;

    return RepaintBoundary(
      child: Stack(
        key: const ValueKey<String>('home_blurred_header'),
        clipBehavior: Clip.none,
        children: [
          // Disjoint progressive frosted blur backdrop sharing ONE BackdropGroup snapshot
          Positioned.fill(
            child: IgnorePointer(
              child: BackdropGroup(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final double h = constraints.maxHeight.isFinite
                        ? constraints.maxHeight
                        : 110.0;
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        for (final band in _headerBlurBands)
                          Positioned(
                            top: h * band.topFrac,
                            left: 0,
                            right: 0,
                            bottom: h * (1.0 - band.bottomFrac),
                            child: ClipRect(
                              child: BackdropFilter.grouped(
                                filter: ui.ImageFilter.blur(
                                  sigmaX: band.sigma,
                                  sigmaY: band.sigma,
                                ),
                                child:
                                    const ColoredBox(color: Colors.transparent),
                              ),
                            ),
                          ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                theme.bg
                                    .withValues(alpha: isDark ? 0.74 : 0.80),
                                theme.bg
                                    .withValues(alpha: isDark ? 0.64 : 0.70),
                                theme.bg
                                    .withValues(alpha: isDark ? 0.50 : 0.56),
                                theme.bg
                                    .withValues(alpha: isDark ? 0.34 : 0.40),
                                theme.bg
                                    .withValues(alpha: isDark ? 0.20 : 0.25),
                                theme.bg
                                    .withValues(alpha: isDark ? 0.10 : 0.13),
                                theme.bg
                                    .withValues(alpha: isDark ? 0.035 : 0.05),
                                theme.bg
                                    .withValues(alpha: isDark ? 0.01 : 0.015),
                                theme.bg.withValues(alpha: 0.0),
                              ],
                              stops: const [
                                0.0,
                                0.18,
                                0.36,
                                0.52,
                                0.66,
                                0.78,
                                0.88,
                                0.95,
                                1.0,
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),

          // Crisp Tooler Monogram & Settings Control floating above the progressive fade
          Padding(
            padding: EdgeInsets.fromLTRB(20, topInset + 10, 20, 30),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                ToolerLogo(
                  height: 36,
                  color: theme.text,
                  accentColor: theme.primary,
                  onTap: () {
                    _setHeaderVisible(true);
                    if (_scrollController.hasClients) {
                      _scrollController.animateTo(
                        0,
                        duration: const Duration(milliseconds: 320),
                        curve: Curves.easeOutCubic,
                      );
                    }
                  },
                ),

                // Settings Action Button (avoids nested duplicate BackdropFilter inside blurred header)
                BouncyTap(
                  onTap: _openSettings,
                  scaleFraction: 0.88,
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color:
                          theme.cardBg.withValues(alpha: isDark ? 0.78 : 0.88),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: theme.border.withValues(alpha: 0.78),
                        width: 1.2,
                      ),
                    ),
                    child: Center(
                      child: SettingsStatusSvgIcon(
                        key: const ValueKey<String>('home_settings_status_icon'),
                        size: 20,
                        lineColor: theme.text,
                        isDark: isDark,
                        isOnline: _isDeviceOnline,
                        hasUpdate: _hasAppUpdate,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// -------------------------------------------------------------------------
  /// 2. Hero Banner Card with 2D Artwork (Desk & Plant) + Search Bar
  /// -------------------------------------------------------------------------
  Widget _buildHeroBanner(bool isDark) {
    final theme = widget.theme;

    return Container(
      key: const ValueKey<String>('home_hero_clock_card'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
      decoration: BoxDecoration(
        color: theme.lavenderCard,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: isDark ? const Color(0xFF27272A) : theme.lavenderBubble,
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 1 & 2. Isolated Live Real-Time Clock & Date (Digital or Analog per Home Layout)
                    if (_homeClockConfig.style == 'analog') ...[
                      Row(
                        children: [
                          ToolerClockWidgetPreview(
                            key: const ValueKey<String>('home_analog_clock_dial'),
                            clockStyle: 'circular',
                            showDate: false,
                            showWeather: false,
                            showSteps: false,
                            dialMarkers: _homeClockConfig.dialMarkers,
                            showDayWindow: _homeClockConfig.showDayWindow,
                            showDateWindow: _homeClockConfig.showDateWindow,
                            windowPosition: _homeClockConfig.windowPosition,
                            showDayNightPhase:
                                _homeClockConfig.showDayNightPhase,
                            cardBg: theme.cardBg,
                            bubbleBg: theme.lavenderBubble,
                            primary: theme.primary,
                            ink: theme.text,
                            border: theme.border,
                            isDark: isDark,
                            dialSize: 108,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: RepaintBoundary(
                              child: ValueListenableBuilder<DateTime>(
                                valueListenable: _clockNotifier,
                                builder: (context, now, _) {
                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        DateFormat('EEEE').format(now),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w800,
                                          color: theme.text,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        DateFormat('dd MMM yyyy').format(now),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: theme.textSecondary,
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ] else
                      RepaintBoundary(
                        child: ValueListenableBuilder<DateTime>(
                          valueListenable: _clockNotifier,
                          builder: (context, now, _) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        DateFormat('hh:mm').format(now),
                                        style: GoogleFonts.jetBrainsMono(
                                          fontSize: 27,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: -1.0,
                                          color: theme.text,
                                        ),
                                      ),
                                      Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 2.5),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            AnimatedOpacity(
                                              duration: const Duration(
                                                  milliseconds: 250),
                                              opacity: now.second % 2 == 0
                                                  ? 1.0
                                                  : 0.4,
                                              child: Text(
                                                ':',
                                                style: GoogleFonts.jetBrainsMono(
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.w800,
                                                  color: theme.primary,
                                                ),
                                              ),
                                            ),
                                            ClipRect(
                                              child: AnimatedSwitcher(
                                                duration: const Duration(
                                                    milliseconds: 320),
                                                transitionBuilder:
                                                    (child, animation) {
                                                  return SlideTransition(
                                                    position: Tween<Offset>(
                                                      begin: const Offset(
                                                          0.0, -0.45),
                                                      end: Offset.zero,
                                                    ).animate(CurvedAnimation(
                                                      parent: animation,
                                                      curve: Curves.easeOutBack,
                                                    )),
                                                    child: FadeTransition(
                                                      opacity: animation,
                                                      child: child,
                                                    ),
                                                  );
                                                },
                                                child: Text(
                                                  DateFormat('ss').format(now),
                                                  key: ValueKey<int>(now.second),
                                                  style:
                                                      GoogleFonts.jetBrainsMono(
                                                    fontSize: 15.5,
                                                    fontWeight: FontWeight.w800,
                                                    color: theme.primary,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 4.5),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 5, vertical: 1.5),
                                          decoration: BoxDecoration(
                                            color: theme.primary
                                                .withValues(alpha: 0.12),
                                            borderRadius:
                                                BorderRadius.circular(5),
                                          ),
                                          child: Text(
                                            DateFormat('a').format(now),
                                            style: GoogleFonts.jetBrainsMono(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w800,
                                              color: theme.primary,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 3),

                                // 2. Date, Day & Year
                                Text(
                                  DateFormat('EEEE • dd MMMM yyyy').format(now),
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.2,
                                    color: theme.textSecondary,
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    if (_homeClockConfig.showWeather) ...[
                    const SizedBox(height: 7),

                    // 3. Live Weather, Location & AQI Pill Row
                    AnimatedBuilder(
                      animation: WeatherTelemetryService(),
                      builder: (context, _) {
                        final weather = WeatherTelemetryService().data;

                        return FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: BouncyTap(
                            key: const ValueKey<String>('home_weather_pill'),
                            onTap: () {
                              SoundService().playTap();
                              WeatherTelemetryService().fetchTelemetry();
                              final weatherTool = _tools.firstWhere(
                                (t) => t['id'] == 'weather',
                                orElse: () => {},
                              );
                              if (weatherTool.isNotEmpty) {
                                _openTool(weatherTool);
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(0xFF1E1E22)
                                    : Colors.white.withValues(alpha: 0.85),
                                borderRadius: BorderRadius.circular(10),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.03),
                                    blurRadius: 4,
                                    offset: const Offset(0, 1),
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  // Pulsing Weather Icon
                                  Icon(
                                    WeatherTelemetryService().getWeatherIcon(
                                        weather.weatherCode, weather.isDay),
                                    size: 14,
                                    color: weather.isDay
                                        ? const Color(0xFFF59E0B)
                                        : theme.primary,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    '${weather.temperatureC.round()}°C',
                                    style: GoogleFonts.jetBrainsMono(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: theme.text,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    '•',
                                    style: TextStyle(
                                        fontSize: 10,
                                        color: theme.textSecondary),
                                  ),
                                  const SizedBox(width: 4),
                                  // Location City
                                  ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 126),
                                    child: Text(
                                      weather.formattedLocation,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: theme.text,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    '•',
                                    style: TextStyle(
                                        fontSize: 10,
                                        color: theme.textSecondary),
                                  ),
                                  const SizedBox(width: 4),
                                  // Real-time Open AQI Data (open text, borderless)
                                  Text(
                                    'AQI ${weather.aqi}',
                                    style: GoogleFonts.jetBrainsMono(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: weather.aqiColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    ],
                    if (_homeClockConfig.showSteps) ...[
                    const SizedBox(height: 5),

                    // 4. Isolated Live Steps, Distance & Calories Pill Row (Synced with Real Pedometer Sensor)
                    RepaintBoundary(
                      child: ValueListenableBuilder<int>(
                        valueListenable: _stepTickNotifier,
                        builder: (context, _, __) {
                          return FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: BouncyTap(
                              key: const ValueKey<String>('home_steps_pill'),
                              onTap: () {
                                SoundService().playTap();
                                final stepTool = _tools.firstWhere(
                                  (t) => t['id'] == 'steps',
                                  orElse: () => {},
                                );
                                if (stepTool.isNotEmpty) {
                                  _openTool(stepTool);
                                }
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF1E1E22)
                                      : Colors.white.withValues(alpha: 0.85),
                                  borderRadius: BorderRadius.circular(10),
                                  boxShadow: [
                                    BoxShadow(
                                      color:
                                          Colors.black.withValues(alpha: 0.03),
                                      blurRadius: 4,
                                      offset: const Offset(0, 1),
                                    ),
                                  ],
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    // Steps Icon & Live Steps Count
                                    const Icon(
                                      Icons.directions_walk_rounded,
                                      size: 14,
                                      color: Color(0xFF10B981),
                                    ),
                                    const SizedBox(width: 3.5),
                                    Text(
                                      NumberFormat('#,###').format(
                                          PedometerSensorService().todaySteps),
                                      style: GoogleFonts.jetBrainsMono(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: theme.text,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      '•',
                                      style: TextStyle(
                                          fontSize: 10,
                                          color: theme.textSecondary),
                                    ),
                                    const SizedBox(width: 4),

                                    // Distance Icon & Real Distance in km
                                    const Icon(
                                      Icons.straighten_rounded,
                                      size: 12.5,
                                      color: Color(0xFF3B82F6),
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      '${PedometerSensorService().distanceKm.toStringAsFixed(1)}km',
                                      style: GoogleFonts.jetBrainsMono(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                        color: theme.text,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      '•',
                                      style: TextStyle(
                                          fontSize: 10,
                                          color: theme.textSecondary),
                                    ),
                                    const SizedBox(width: 4),

                                    // Open Calories Data (Matching open format, borderless)
                                    const Icon(
                                      Icons.local_fire_department_rounded,
                                      size: 11.5,
                                      color: Color(0xFFF97316),
                                    ),
                                    const SizedBox(width: 2.5),
                                    Text(
                                      '${PedometerSensorService().caloriesKcal} kcal',
                                      style: GoogleFonts.jetBrainsMono(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                        color: const Color(0xFFF97316),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    ],
                    if (_homeClockConfig.showCurrency) ...[
                    const SizedBox(height: 5),

                    // 5. Live Currency Value Pill Row (Synced with last Currency Converter pair & pull-to-refresh)
                    AnimatedBuilder(
                      animation: CurrencyRateService(),
                      builder: (context, _) {
                        final fx = CurrencyRateService();
                        final String fromCode = fx.fromCurrency;
                        final String toCode = fx.toCurrency;
                        final fromInfo = kCurrencies[fromCode];
                        final toInfo = kCurrencies[toCode];
                        final double pairRate = fx.rateFor(fromCode, toCode);
                        final String rateText =
                            (pairRate > 0 && pairRate < 0.1)
                                ? pairRate.toStringAsFixed(4)
                                : pairRate.toStringAsFixed(2);
                        final bool symbolsDistinct = fromInfo != null &&
                            toInfo != null &&
                            (fromInfo.symbol != toInfo.symbol ||
                                fromCode == toCode);
                        final String pairLabel = symbolsDistinct
                            ? '${fromInfo.symbol}1 = ${toInfo.symbol}$rateText'
                            : '1 $fromCode = $rateText $toCode';
                        return FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: BouncyTap(
                            key: const ValueKey<String>('home_currency_pill'),
                            onTap: () {
                              SoundService().playTap();
                              final currencyTool = _tools.firstWhere(
                                (t) => t['id'] == 'currency',
                                orElse: () => {},
                              );
                              if (currencyTool.isNotEmpty) {
                                _openTool(currencyTool);
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(0xFF1E1E22)
                                    : Colors.white.withValues(alpha: 0.85),
                                borderRadius: BorderRadius.circular(10),
                                boxShadow: [
                                  BoxShadow(
                                    color:
                                        Colors.black.withValues(alpha: 0.03),
                                    blurRadius: 4,
                                    offset: const Offset(0, 1),
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.currency_exchange_rounded,
                                    size: 13,
                                    color: theme.primary,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    pairLabel,
                                    style: GoogleFonts.jetBrainsMono(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: theme.text,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // Interactive Themed Vector Character (Tap to Cycle Poses; pauses during scroll/cover)
              BouncyTap(
                onTap: _cycleHeroPose,
                scaleFraction: 0.94,
                child: Container(
                  padding: EdgeInsets.zero,
                  decoration: const BoxDecoration(
                    color: Colors.transparent,
                  ),
                  child: ValueListenableBuilder<bool>(
                    valueListenable: _heroAnimateNotifier,
                    builder: (context, shouldAnimate, _) {
                      return ToolerCharacter(
                        pose: _heroPose,
                        width: 140,
                        height: 115,
                        theme: theme,
                        animate: shouldAnimate,
                      );
                    },
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 11),

          // Enhanced Clean Search Bar (Image 2 style)
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            height: 48,
            decoration: BoxDecoration(
              color: theme.cardBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: _isSearchFocused ? theme.primary : theme.border,
                width: _isSearchFocused ? 1.6 : 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.03),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                Icon(
                  Icons.search_rounded,
                  size: 20,
                  color: _isSearchFocused ? theme.primary : theme.textSecondary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    focusNode: _searchFocusNode,
                    textInputAction: TextInputAction.search,
                    onTapOutside: (_) {
                      _searchFocusNode.unfocus();
                    },
                    onSubmitted: (_) {
                      _searchFocusNode.unfocus();
                      FocusScope.of(context).unfocus();
                    },
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: theme.text,
                    ),
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      hintText: 'Search tools',
                      hintStyle: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w400,
                        color: theme.textSecondary.withValues(alpha: 0.7),
                      ),
                      isDense: true,
                    ),
                  ),
                ),
                if (_searchQuery.isNotEmpty)
                  BouncyTap(
                    onTap: () {
                      SoundService().playClick();
                      _searchController.clear();
                      _searchFocusNode.unfocus();
                      FocusScope.of(context).unfocus();
                    },
                    scaleFraction: 0.85,
                    child: Padding(
                      padding: const EdgeInsets.all(4.0),
                      child: Icon(
                        Icons.cancel_rounded,
                        size: 18,
                        color: theme.textSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// -------------------------------------------------------------------------
  /// 3. Unified 2-Column Side-by-Side Reorderable Grid (All Sections)
  ///    - Long-press & drag any tile (including top 4) with live animations
  ///    - Smooth AnimatedPositioned slot gliding & auto-scroll near edges
  /// -------------------------------------------------------------------------
  void _handleGridDragStarted(String toolId) {
    SoundService().playSpecialClick();
    HapticFeedback.mediumImpact();
    _searchFocusNode.unfocus();
    FocusScope.of(context).unfocus();
    setState(() {
      _enableGridSlideAnim = true;
      _draggingToolId = toolId;
    });
  }

  void _updateAutoScroll(double globalY) {
    final mq = MediaQuery.maybeOf(context);
    if (mq == null || !_scrollController.hasClients) {
      _stopAutoScroll();
      return;
    }
    final topThreshold = mq.padding.top + 88.0;
    final bottomThreshold = mq.size.height - 84.0;
    if (globalY < topThreshold) {
      final ratio = ((topThreshold - globalY) / topThreshold).clamp(0.2, 1.0);
      _autoScrollVelocity = -10.0 * ratio;
    } else if (globalY > bottomThreshold) {
      final ratio = ((globalY - bottomThreshold) / 84.0).clamp(0.2, 1.0);
      _autoScrollVelocity = 10.0 * ratio;
    } else {
      _autoScrollVelocity = 0.0;
    }

    if (_autoScrollVelocity == 0.0) {
      _stopAutoScroll();
      return;
    }

    _autoScrollTimer ??= Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (!mounted ||
          !_scrollController.hasClients ||
          _autoScrollVelocity == 0.0) {
        _stopAutoScroll();
        return;
      }
      final pos = _scrollController.position;
      final next = (_scrollController.offset + _autoScrollVelocity)
          .clamp(pos.minScrollExtent, pos.maxScrollExtent);
      if (next != _scrollController.offset) {
        _scrollController.jumpTo(next);
      }
    });
  }

  void _stopAutoScroll() {
    _autoScrollVelocity = 0.0;
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
  }

  void _handleGridDragUpdate(
    DragUpdateDetails details,
    String draggedId,
    double itemWidth,
    double itemHeight,
    double spacing,
    int itemCount,
  ) {
    _updateAutoScroll(details.globalPosition.dy);
    final box = _gridKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || itemCount <= 1) return;

    final local = box.globalToLocal(details.globalPosition);
    final int totalRows = (itemCount / 2.0).ceil();
    final int col = local.dx < (itemWidth + spacing * 0.5) ? 0 : 1;
    final int row = (local.dy / (itemHeight + spacing))
        .floor()
        .clamp(0, math.max(0, totalRows - 1));
    final int targetIndex = (row * 2 + col).clamp(0, itemCount - 1);
    final int currentIndex = _orderedToolIds.indexOf(draggedId);

    if (currentIndex != -1 && targetIndex != currentIndex) {
      HapticFeedback.selectionClick();
      setState(() {
        final moved = _orderedToolIds.removeAt(currentIndex);
        _orderedToolIds.insert(targetIndex, moved);
      });
    }
  }

  void _handleGridDragFinished() {
    _stopAutoScroll();
    if (mounted) {
      setState(() {
        _draggingToolId = null;
      });
    }
    StorageService().saveToolOrder(List<String>.from(_orderedToolIds));
  }

  Widget _buildToolsGrid(bool isDark) {
    final theme = widget.theme;
    final list = _filteredTools;

    if (list.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(32),
        alignment: Alignment.center,
        child: Column(
          children: [
            ToolerCharacter.thinking(
              theme: theme,
              width: 150,
              height: 130,
              animate: true,
            ),
            const SizedBox(height: 12),
            Text(
              'No utility tools found',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: theme.textSecondary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Try searching with different keywords',
              style: TextStyle(
                fontSize: 12,
                color: theme.textSecondary.withValues(alpha: 0.7),
              ),
            ),
          ],
        ),
      );
    }

    const double spacing = 12.0;

    // When searching: show live calculation answer container (if valid math)
    // followed cleanly by 2-column suggested tool cards (including Calculator)
    if (_searchQuery.isNotEmpty) {
      const double searchItemHeight = 88.0;
      final calcSuggestion = _searchQuery.isNotEmpty ? _searchCalcSuggestion : null;
      final unitSuggestion = _searchQuery.isNotEmpty ? _searchUnitSuggestion : null;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (unitSuggestion != null) ...[
            _buildSearchUnitSuggestionCard(unitSuggestion, isDark),
            const SizedBox(height: spacing),
          ],
          if (calcSuggestion != null) ...[
            _buildSearchCalcSuggestionCard(calcSuggestion, isDark),
            const SizedBox(height: spacing),
          ],
          LayoutBuilder(
            builder: (context, constraints) {
              final double itemWidth = (constraints.maxWidth - spacing) / 2.0;
              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: list.map((tool) {
                  return KeyedSubtree(
                    key: ValueKey<String>('tool_card_${tool['id']}'),
                    child: _buildSideBySideToolTile(
                      tool,
                      width: itemWidth,
                      height: searchItemHeight,
                      highlight: tool['searchHighlight'] as String?,
                      isAnyDragging: false,
                    ),
                  );
                }).toList(),
              );
            },
          ),
        ],
      );
    }

    // Main screen: ALL sections side-by-side in one animated drag-and-drop 2-column grid
    const double itemHeight = 84.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final double itemWidth = (constraints.maxWidth - spacing) / 2.0;
        final int rows = (list.length / 2.0).ceil();
        final double totalHeight =
            rows == 0 ? 0.0 : (rows * itemHeight) + ((rows - 1) * spacing);

        return SizedBox(
          height: totalHeight,
          width: constraints.maxWidth,
          child: Stack(
            key: _gridKey,
            clipBehavior: Clip.none,
            children: list.asMap().entries.map((entry) {
              final int index = entry.key;
              final tool = entry.value;
              final String id = tool['id'] as String;
              final int row = index ~/ 2;
              final int col = index % 2;
              final double left = col * (itemWidth + spacing);
              final double top = row * (itemHeight + spacing);
              final bool isAnyDragging = _draggingToolId != null;
              final bool isSelfDragging = _draggingToolId == id;

              return AnimatedPositioned(
                key: ValueKey<String>('tool_slot_$id'),
                duration: _enableGridSlideAnim
                    ? const Duration(milliseconds: 260)
                    : Duration.zero,
                curve: Curves.easeOutCubic,
                left: left,
                top: top,
                width: itemWidth,
                height: itemHeight,
                child: RepaintBoundary(
                  child: LongPressDraggable<String>(
                    key: ValueKey<String>('tool_card_$id'),
                    data: id,
                    delay: const Duration(milliseconds: 260),
                    hapticFeedbackOnStart: false,
                    onDragStarted: () => _handleGridDragStarted(id),
                    onDragUpdate: (details) => _handleGridDragUpdate(
                      details,
                      id,
                      itemWidth,
                      itemHeight,
                      spacing,
                      list.length,
                    ),
                    onDragEnd: (_) => _handleGridDragFinished(),
                    onDraggableCanceled: (_, __) => _handleGridDragFinished(),
                    feedback: Material(
                      color: Colors.transparent,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween<double>(begin: 0.96, end: 1.05),
                        duration: const Duration(milliseconds: 180),
                        curve: Curves.easeOutBack,
                        builder: (_, scale, child) =>
                            Transform.scale(scale: scale, child: child),
                        child: _buildSideBySideToolTile(
                          tool,
                          width: itemWidth,
                          height: itemHeight,
                          isDraggingFeedback: true,
                          isAnyDragging: true,
                        ),
                      ),
                    ),
                    childWhenDragging: _buildDragPlaceholderSlot(
                      theme,
                      width: itemWidth,
                      height: itemHeight,
                    ),
                    child: AnimatedScale(
                      scale: (isAnyDragging && !isSelfDragging) ? 0.965 : 1.0,
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      child: _buildSideBySideToolTile(
                        tool,
                        width: itemWidth,
                        height: itemHeight,
                        isAnyDragging: isAnyDragging,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        );
      },
    );
  }

  Widget _buildDragPlaceholderSlot(
    StationeryTheme theme, {
    required double width,
    required double height,
  }) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: theme.primary.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: theme.primary.withValues(alpha: 0.55),
          width: 1.5,
        ),
      ),
      child: Center(
        child: Icon(
          Icons.drag_indicator_rounded,
          color: theme.primary.withValues(alpha: 0.65),
          size: 22,
        ),
      ),
    );
  }

  Widget _buildSearchCalcSuggestionCard(
    SearchCalcSuggestion calc,
    bool isDark,
  ) {
    final theme = widget.theme;
    final calcTool = _tools.firstWhere(
      (t) => t['id'] == 'calc',
      orElse: () => <String, dynamic>{},
    );

    void openInCalculator() {
      if (calcTool.isEmpty) return;
      _openTool(
        calcTool,
        childOverride: CalculatorScreen(
          theme: theme,
          initialExpression: calc.expression,
        ),
      );
    }

    return BouncyTap(
      key: const ValueKey<String>('home_search_calc_card'),
      onTap: openInCalculator,
      scaleFraction: 0.97,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: theme.cardBg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: theme.primary.withValues(alpha: isDark ? 0.50 : 0.40),
            width: 1.4,
          ),
          boxShadow: [
            BoxShadow(
              color: theme.primary.withValues(alpha: isDark ? 0.14 : 0.08),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    calc.expression,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: theme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '= ${calc.answer}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      height: 1.12,
                      color: theme.primary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Row(
              key: const ValueKey<String>('home_search_calc_icon'),
              mainAxisSize: MainAxisSize.min,
              children: [
                Minimal2DIcon(
                  type: 'calc',
                  size: 44,
                  bubbleColor: theme.lavenderBubble,
                  accentColor: theme.primary,
                  isDark: isDark,
                ),
                const SizedBox(width: 6),
                Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: 14,
                  color: theme.primary,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchUnitSuggestionCard(
    UnitConversionResult unit,
    bool isDark,
  ) {
    final theme = widget.theme;
    final convTool = _tools.firstWhere(
      (t) => t['id'] == 'converters',
      orElse: () => <String, dynamic>{},
    );

    void copyResult() {
      SoundService().playTap();
      if (SoundService().hapticsEnabled) HapticFeedback.lightImpact();
      Clipboard.setData(ClipboardData(text: unit.formattedResult));
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text('Copied ${unit.formattedResult}'),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(milliseconds: 1400),
        ),
      );
    }

    return BouncyTap(
      key: const ValueKey<String>('home_search_unit_card'),
      onTap: () {
        if (convTool.isNotEmpty) {
          _openTool(convTool);
        } else {
          copyResult();
        }
      },
      scaleFraction: 0.97,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: theme.cardBg,
          borderRadius: BorderRadius.circular(ToolerTokens.radiusCard),
          border: Border.all(
            color: theme.primary.withValues(alpha: isDark ? 0.50 : 0.40),
            width: 1.4,
          ),
          boxShadow: [
            BoxShadow(
              color: theme.primary.withValues(alpha: isDark ? 0.14 : 0.08),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${unit.category} • ${unit.expressionText}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: theme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '= ${unit.formattedResult}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      height: 1.12,
                      color: theme.primary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            BouncyTap(
              key: const ValueKey<String>('home_search_unit_copy_btn'),
              onTap: copyResult,
              scaleFraction: 0.88,
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: theme.lavenderCard,
                  borderRadius: BorderRadius.circular(ToolerTokens.radiusChip),
                  border: Border.all(color: theme.border, width: 1),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.copy_rounded,
                  size: 16,
                  color: theme.primary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Minimal2DIcon(
              type: 'converters',
              size: 40,
              bubbleColor: theme.lavenderBubble,
              accentColor: theme.primary,
              isDark: isDark,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSideBySideToolTile(
    Map<String, dynamic> tool, {
    required double width,
    required double height,
    String? highlight,
    bool isDraggingFeedback = false,
    bool isAnyDragging = false,
  }) {
    final theme = widget.theme;
    final isDark = theme.isDark;
    final title = tool['title'] as String;

    final decoration = BoxDecoration(
      color: isDraggingFeedback
          ? (isDark ? theme.cardBg : theme.lavenderCard)
          : theme.cardBg,
      borderRadius: BorderRadius.circular(ToolerTokens.radiusCard),
      border: Border.all(
        color: isDraggingFeedback
            ? theme.primary
            : (isAnyDragging
                ? theme.border.withValues(alpha: 0.75)
                : theme.border),
        width: isDraggingFeedback ? 1.8 : ToolerTokens.cardBorderWidth,
      ),
      boxShadow: isDraggingFeedback
          ? [
              BoxShadow(
                color: theme.primary.withValues(alpha: 0.28),
                blurRadius: 20,
                spreadRadius: 1.0,
                offset: const Offset(0, 8),
              ),
            ]
          : [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.16 : 0.03),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
    );

    final rowContent = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Minimal2DIcon(
          type: tool['iconType'],
          size: 40,
          bubbleColor: theme.lavenderBubble,
          accentColor: theme.primary,
          isDark: isDark,
        ),
        const SizedBox(width: ToolerTokens.spaceMd),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13.8,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                  color: theme.text,
                ),
              ),
              if (_searchQuery.isNotEmpty && highlight != null) ...[
                const SizedBox(height: 3),
                Text(
                  highlight,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: theme.primary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );

    return BouncyTap(
      onTap:
          isDraggingFeedback || isAnyDragging ? () {} : () => _openTool(tool),
      scaleFraction: 0.94,
      child: (isDraggingFeedback || isAnyDragging)
          ? AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: width,
              height: height,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: decoration,
              child: rowContent,
            )
          : Container(
              width: width,
              height: height,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: decoration,
              child: rowContent,
            ),
    );
  }
}

enum _HomePullRefreshPhase {
  idle,
  pulling,
  armed,
  refreshing,
  done,
}

class _HomePullRefreshState {
  final double progress;
  final _HomePullRefreshPhase phase;

  const _HomePullRefreshState({
    this.progress = 0.0,
    this.phase = _HomePullRefreshPhase.idle,
  });
}

/// Sleek circular floating pull-to-refresh indicator for HomeScreen.
/// Text-free: progressive radial pull arc -> glowing armed ring -> smooth
/// rotating dual-arc loader -> spring-animated emerald checkmark tick.
class _HomePullRefreshPill extends StatefulWidget {
  final _HomePullRefreshState state;
  final StationeryTheme theme;

  const _HomePullRefreshPill({
    required this.state,
    required this.theme,
  });

  @override
  State<_HomePullRefreshPill> createState() => _HomePullRefreshPillState();
}

class _HomePullRefreshPillState extends State<_HomePullRefreshPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spinController;

  @override
  void initState() {
    super.initState();
    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 820),
    );
    _syncSpinner();
  }

  @override
  void didUpdateWidget(covariant _HomePullRefreshPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state.phase != widget.state.phase) {
      _syncSpinner();
    }
  }

  void _syncSpinner() {
    if (widget.state.phase == _HomePullRefreshPhase.refreshing) {
      if (!_spinController.isAnimating) {
        _spinController.repeat();
      }
    } else {
      _spinController.stop();
      _spinController.value = 0.0;
    }
  }

  @override
  void dispose() {
    _spinController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final isDark = theme.isDark;
    final state = widget.state;
    final phase = state.phase;
    final bool visible = phase != _HomePullRefreshPhase.idle;
    final bool isDone = phase == _HomePullRefreshPhase.done;
    final bool isArmed = phase == _HomePullRefreshPhase.armed;
    final bool isRefreshing = phase == _HomePullRefreshPhase.refreshing;

    const Color successColor = Color(0xFF10B981);
    final Color accentColor = isDone ? successColor : theme.primary;
    final Color bgColor = isDone
        ? (isDark ? const Color(0xFF0E2A22) : const Color(0xFFECFDF5))
        : theme.cardBg.withValues(alpha: isDark ? 0.97 : 0.99);
    final Color borderColor = (isDone || isArmed || isRefreshing)
        ? accentColor.withValues(alpha: isDark ? 0.72 : 0.62)
        : theme.border.withValues(alpha: isDark ? 0.88 : 0.92);

    final double visibilityOpacity = !visible
        ? 0.0
        : (phase == _HomePullRefreshPhase.pulling
            ? (0.28 + 0.72 * state.progress).clamp(0.0, 1.0)
            : 1.0);
    final double scale = !visible
        ? 0.68
        : (isArmed
            ? 1.08
            : (isDone
                ? 1.06
                : (phase == _HomePullRefreshPhase.pulling
                    ? (0.82 + 0.18 * state.progress)
                    : 1.0)));
    final double translateY = !visible
        ? -18.0
        : (phase == _HomePullRefreshPhase.pulling
            ? (-12.0 * (1.0 - state.progress))
            : 0.0);

    return AnimatedSlide(
      duration: phase == _HomePullRefreshPhase.pulling
          ? Duration.zero
          : const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      offset: Offset(0, translateY / 42.0),
      child: AnimatedScale(
        duration: phase == _HomePullRefreshPhase.pulling
            ? Duration.zero
            : const Duration(milliseconds: 240),
        curve: Curves.easeOutBack,
        scale: scale,
        child: AnimatedOpacity(
          duration: phase == _HomePullRefreshPhase.pulling
              ? Duration.zero
              : const Duration(milliseconds: 180),
          opacity: visibilityOpacity,
          child: AnimatedContainer(
            key: const ValueKey<String>('home_refresh_pill'),
            duration: const Duration(milliseconds: 220),
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: bgColor,
              shape: BoxShape.circle,
              border: Border.all(color: borderColor, width: 1.4),
              boxShadow: [
                BoxShadow(
                  color: (isDone || isArmed || isRefreshing)
                      ? accentColor.withValues(alpha: isDark ? 0.34 : 0.24)
                      : Colors.black.withValues(alpha: isDark ? 0.38 : 0.11),
                  blurRadius: (isDone || isArmed || isRefreshing) ? 16 : 12,
                  spreadRadius: isDone ? 1.5 : 0.0,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            alignment: Alignment.center,
            child: SizedBox(
              width: 24,
              height: 24,
              child: RepaintBoundary(
                child: isRefreshing
                    ? AnimatedBuilder(
                        animation: _spinController,
                        builder: (context, _) {
                          return CustomPaint(
                            painter: _PullRefreshRingPainter(
                              progress: 0.68,
                              rotation: _spinController.value * math.pi * 2.0,
                              color: accentColor,
                              trackColor: theme.border.withValues(alpha: 0.42),
                              isSpinning: true,
                            ),
                          );
                        },
                      )
                    : Stack(
                        alignment: Alignment.center,
                        children: [
                          CustomPaint(
                            size: const Size(24, 24),
                            painter: _PullRefreshRingPainter(
                              progress: isDone
                                  ? 1.0
                                  : state.progress.clamp(0.0, 1.0),
                              rotation: -math.pi / 2.0,
                              color: accentColor,
                              trackColor: isDone
                                  ? successColor.withValues(alpha: 0.25)
                                  : theme.border.withValues(alpha: 0.42),
                              isSpinning: false,
                            ),
                          ),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 220),
                            transitionBuilder: (child, anim) => ScaleTransition(
                              scale: CurvedAnimation(
                                parent: anim,
                                curve: Curves.easeOutBack,
                              ),
                              child: FadeTransition(opacity: anim, child: child),
                            ),
                            child: isDone
                                ? const Icon(
                                    Icons.check_rounded,
                                    key: ValueKey<String>('done_icon'),
                                    size: 16,
                                    color: successColor,
                                  )
                                : Transform.rotate(
                                    key: const ValueKey<String>('pull_icon'),
                                    angle: isArmed
                                        ? math.pi
                                        : (state.progress * math.pi * 0.9),
                                    child: Icon(
                                      Icons.arrow_downward_rounded,
                                      size: 13.5,
                                      color: isArmed
                                          ? accentColor
                                          : theme.textSecondary,
                                    ),
                                  ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PullRefreshRingPainter extends CustomPainter {
  final double progress;
  final double rotation;
  final Color color;
  final Color trackColor;
  final bool isSpinning;

  const _PullRefreshRingPainter({
    required this.progress,
    required this.rotation,
    required this.color,
    required this.trackColor,
    required this.isSpinning,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double radius = math.min(size.width, size.height) / 2 - 1.8;
    const double strokeWidth = 2.6;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, trackPaint);

    if (progress <= 0.01) return;

    final Rect rect = Rect.fromCircle(center: center, radius: radius);
    final double sweep = (isSpinning ? 0.68 : progress.clamp(0.0, 1.0)) *
        math.pi *
        2.0;

    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..color = color;

    if (isSpinning) {
      arcPaint.shader = SweepGradient(
        startAngle: 0.0,
        endAngle: math.pi * 2.0,
        colors: [
          color.withValues(alpha: 0.12),
          color,
        ],
        transform: GradientRotation(rotation),
      ).createShader(rect);
    }

    canvas.drawArc(rect, rotation, sweep, false, arcPaint);
  }

  @override
  bool shouldRepaint(covariant _PullRefreshRingPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.rotation != rotation ||
        oldDelegate.color != color ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.isSpinning != isSpinning;
  }
}
