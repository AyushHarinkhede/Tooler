import 'dart:ui';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'theme/stationery_theme.dart';
import 'services/storage_service.dart';
import 'services/security_service.dart';
import 'services/notification_service.dart';
import 'services/sound_service.dart';
import 'services/tooler_input_service.dart';
import 'screens/home_screen.dart';
import 'screens/widget_popup_screen.dart';
import 'screens/welcome_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Synchronize asynchronous Android touch samples to display VSync timestamps (60/90/120Hz)
  // to eliminate scroll drag and fling phase jitter.
  GestureBinding.instance.resamplingEnabled = true;

  // Detect if launched via transparent Home Screen Widget Popup Activity
  final String defaultRoute = PlatformDispatcher.instance.defaultRouteName;
  String? popupToolId;
  if (defaultRoute.startsWith('/widget_popup/')) {
    popupToolId = defaultRoute.substring('/widget_popup/'.length);
  }

  // Hydrate tamper-protection state & HMAC key, theme, and native sound quickly
  await SecurityService().ensureInitialized();
  final initialTheme = await StorageService().loadTheme();
  await SoundService().init();
  if (popupToolId == null) {
    await NotificationService().init();
  } else {
    NotificationService().init();
  }

  // True full-screen edge-to-edge display (draws seamlessly behind notch/punch-hole & nav bar)
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  _applySystemUiStyle(initialTheme.isDark);

  runApp(ToolerApp(initialTheme: initialTheme, popupToolId: popupToolId));
}

void _applySystemUiStyle(bool isDark) {
  SystemChrome.setSystemUIOverlayStyle(
    SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness:
          isDark ? Brightness.light : Brightness.dark,
      systemNavigationBarContrastEnforced: false,
      systemStatusBarContrastEnforced: false,
    ),
  );
}

class ToolerApp extends StatefulWidget {
  final StationeryTheme? initialTheme;
  final StationeryThemeMode? initialThemeMode;
  final String? popupToolId;

  const ToolerApp({
    super.key,
    this.initialTheme,
    this.initialThemeMode,
    this.popupToolId,
  });

  @override
  State<ToolerApp> createState() => _ToolerAppState();
}

class _ToolerAppState extends State<ToolerApp> {
  late StationeryTheme _currentTheme;
  bool _showOnboarding = false;
  bool _isRestartedOnboarding = false;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _currentTheme = widget.initialTheme ??
        StationeryTheme(
            widget.initialThemeMode ?? StationeryThemeMode.classicDoodle);
    ToolerPointerBridge.syncTheme(_currentTheme);
    _checkOnboardingStatus();
  }

  Future<void> _checkOnboardingStatus() async {
    // Skip onboarding if launched via widget popup
    if (widget.popupToolId != null && widget.popupToolId!.isNotEmpty) {
      setState(() {
        _showOnboarding = false;
        _isRestartedOnboarding = false;
        _isLoading = false;
      });
      return;
    }

    final storage = StorageService();
    final completed = await storage.loadOnboardingCompleted();
    final restarted = !completed && await storage.loadOnboardingRestarted();
    if (!mounted) return;
    setState(() {
      _showOnboarding = !completed;
      _isRestartedOnboarding = restarted;
      _isLoading = false;
    });
  }

  void _onOnboardingComplete(StationeryTheme theme) {
    setState(() {
      _currentTheme = theme;
      _showOnboarding = false;
      _isRestartedOnboarding = false;
    });
    ToolerPointerBridge.syncTheme(_currentTheme);
  }

  Future<void> _restartToWelcome() async {
    final storage = StorageService();
    await storage.setOnboardingRestarted(true);
    await storage.setOnboardingCompleted(false);
    if (!mounted) return;
    setState(() {
      _isRestartedOnboarding = true;
      _showOnboarding = true;
    });
  }

  void _onThemeChanged(StationeryThemeMode mode) async {
    final theme = await StorageService().loadTheme();
    if (!mounted) return;
    _applySystemUiStyle(theme.isDark);
    ToolerPointerBridge.syncTheme(theme);
    setState(() {
      _currentTheme = theme;
    });
  }

  @override
  Widget build(BuildContext context) {
    ToolerPointerBridge.syncTheme(_currentTheme);
    final bool isPopup =
        widget.popupToolId != null && widget.popupToolId!.isNotEmpty;
    final bool isDark = _currentTheme.isDark;
    final overlayStyle = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness:
          isDark ? Brightness.light : Brightness.dark,
      systemNavigationBarContrastEnforced: false,
      systemStatusBarContrastEnforced: false,
    );

    final themeData = ThemeData(
      useMaterial3: true,
      canvasColor: isPopup ? Colors.transparent : _currentTheme.bg,
      scaffoldBackgroundColor: isPopup ? Colors.transparent : _currentTheme.bg,
      colorScheme: ColorScheme.fromSeed(
        seedColor: _currentTheme.primary,
        surface: _currentTheme.cardBg,
        onSurface: _currentTheme.text,
        brightness: isDark ? Brightness.dark : Brightness.light,
      ),
    );

    if (_isLoading) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: themeData,
        home: Scaffold(
          backgroundColor: _currentTheme.bg,
          body: Center(
            child: CircularProgressIndicator(color: _currentTheme.primary),
          ),
        ),
      );
    }

    if (_showOnboarding) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: themeData,
        home: WelcomeScreen(
          initialTheme: _currentTheme,
          isRestarted: _isRestartedOnboarding,
          onOnboardingComplete: _onOnboardingComplete,
        ),
      );
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: MaterialApp(
        title: 'Tooler',
        debugShowCheckedModeBanner: false,
        color: isPopup ? Colors.transparent : null,
        scrollBehavior: const _ToolerScrollBehavior(),
        theme: themeData,
        home: isPopup
            ? WidgetPopupScreen(
                initialToolId: widget.popupToolId!,
                theme: _currentTheme,
              )
            : AnimatedTheme(
                data: themeData,
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeInOutCubic,
                child: HomeScreen(
                  theme: _currentTheme,
                  onThemeChanged: _onThemeChanged,
                  onRestartToWelcome: _restartToWelcome,
                ),
              ),
      ),
    );
  }
}

class _ToolerScrollBehavior extends MaterialScrollBehavior {
  const _ToolerScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
      };

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return const BouncingScrollPhysics(
      decelerationRate: ScrollDecelerationRate.normal,
      parent: AlwaysScrollableScrollPhysics(),
    );
  }
}
