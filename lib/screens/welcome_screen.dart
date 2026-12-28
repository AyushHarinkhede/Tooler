import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:permission_handler/permission_handler.dart';
import '../data/legal_documents.dart';
import '../theme/stationery_theme.dart';
import '../services/storage_service.dart';
import '../services/sound_service.dart';
import '../services/notification_service.dart';
import '../services/widget_service.dart';
import '../widgets_3d/animated_color_palette_slider.dart';
import '../widgets_3d/tooler_logo.dart';
import '../widgets_3d/bouncy_tap.dart';

enum WelcomeStep {
  welcome,
  permissions,
  theme,
  privacy,
  explore,
} 

class WelcomeScreen extends StatefulWidget {
  final StationeryTheme? initialTheme;
  final bool isRestarted;
  final Function(StationeryTheme theme) onOnboardingComplete;

  const WelcomeScreen({
    super.key,
    this.initialTheme,
    this.isRestarted = false,
    required this.onOnboardingComplete,
  });

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen>
    with TickerProviderStateMixin {
  late final PageController _pageController;
  late final AnimationController _slideController;
  late final AnimationController _fadeController;
  late final AnimationController _logoController;

  int _currentPage = 0;

  // Theme & alert preferences state
  bool _isDarkMode = true;
  ToolerAccent _selectedAccent = ToolerAccent.lilac;
  bool _useMaterialYou = false;
  MaterialYouPalette? _materialYouPalette;
  late bool _soundOn;
  late bool _hapticsOn;
  bool _notificationsOn = true;

  // Privacy & Terms explicit review tracking + unified consent checkbox
  bool _privacyReviewed = false;
  bool _termsReviewed = false;
  bool _consentAccepted = false;

  // Permissions state
  final Map<String, bool> _permissions = {
    'Camera': false,
    'Microphone': false,
    'Storage': false,
    'Location': false,
    'Notifications': false,
    'Activity': false,
    'Bluetooth': false,
    'Phone': false,
    'Display over apps': false,
    'Exact alarms': false,
    'Install updates': false,
    'Background use': false,
  };

  @override
  void initState() {
    super.initState();
    final initial = widget.initialTheme;
    if (initial != null) {
      _isDarkMode = initial.isDark;
      _selectedAccent = initial.accentPalette;
      _useMaterialYou = initial.useMaterialYou;
      _materialYouPalette = initial.materialYouPalette;
    }
    _soundOn = SoundService().soundEnabled;
    _hapticsOn = SoundService().hapticsEnabled;
    _loadNotificationPref();
    _pageController = PageController(initialPage: 0);
    _slideController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _logoController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );

    _fadeController.forward();
    _logoController.forward();
    _refreshPermissionStatuses();
    _loadMaterialYouPalette();
  }

  Future<void> _loadNotificationPref() async {
    final enabled = await StorageService().loadNotificationsEnabled();
    if (mounted) {
      setState(() => _notificationsOn = enabled);
    }
  }

  Future<void> _loadMaterialYouPalette() async {
    final palette = await WidgetService().getMaterialYouPalette(
      isDark: _isDarkMode,
    );
    if (mounted) {
      setState(() => _materialYouPalette = palette);
    }
  }

  Future<void> _refreshPermissionStatuses() async {
    try {
      final statuses = await Future.wait([
        Permission.camera.status,
        Permission.microphone.status,
        Permission.storage.status,
        Permission.manageExternalStorage.status,
        Permission.location.status,
        Permission.notification.status,
        Permission.activityRecognition.status,
        Permission.bluetoothScan.status,
        Permission.bluetoothConnect.status,
        Permission.phone.status,
        Permission.systemAlertWindow.status,
        Permission.scheduleExactAlarm.status,
        Permission.requestInstallPackages.status,
        Permission.ignoreBatteryOptimizations.status,
      ]);
      if (!mounted) return;
      setState(() {
        _permissions['Camera'] = statuses[0].isGranted;
        _permissions['Microphone'] = statuses[1].isGranted;
        _permissions['Storage'] =
            statuses[2].isGranted || statuses[3].isGranted;
        _permissions['Location'] = statuses[4].isGranted;
        _permissions['Notifications'] = statuses[5].isGranted;
        _permissions['Activity'] = statuses[6].isGranted;
        _permissions['Bluetooth'] =
            statuses[7].isGranted && statuses[8].isGranted;
        _permissions['Phone'] = statuses[9].isGranted;
        _permissions['Display over apps'] = statuses[10].isGranted;
        _permissions['Exact alarms'] = statuses[11].isGranted;
        _permissions['Install updates'] = statuses[12].isGranted;
        _permissions['Background use'] = statuses[13].isGranted;
      });
    } catch (_) {
      // Permission checks are optional; feature screens can request again.
    }
  }

  Future<void> _requestPermission(String key) async {
    try {
      if (key == 'Storage') {
        final allFiles = await Permission.manageExternalStorage.request();
        final legacyStorage = await Permission.storage.request();
        if (allFiles.isGranted || legacyStorage.isGranted) {
          SoundService().playTap();
        }
        await _refreshPermissionStatuses();
        return;
      }
      if (key == 'Bluetooth') {
        await Permission.bluetoothScan.request();
        await Permission.bluetoothConnect.request();
        await _refreshPermissionStatuses();
        SoundService().playTap();
        return;
      }

      Permission permission;
      switch (key) {
        case 'Camera':
          permission = Permission.camera;
          break;
        case 'Microphone':
          permission = Permission.microphone;
          break;
        case 'Storage':
          permission = Permission.storage;
          break;
        case 'Location':
          permission = Permission.location;
          break;
        case 'Notifications':
          permission = Permission.notification;
          break;
        case 'Activity':
          permission = Permission.activityRecognition;
          break;
        case 'Bluetooth':
          permission = Permission.bluetoothConnect;
          break;
        case 'Phone':
          permission = Permission.phone;
          break;
        case 'Display over apps':
          permission = Permission.systemAlertWindow;
          break;
        case 'Exact alarms':
          permission = Permission.scheduleExactAlarm;
          break;
        case 'Install updates':
          permission = Permission.requestInstallPackages;
          break;
        case 'Background use':
          permission = Permission.ignoreBatteryOptimizations;
          break;
        default:
          return;
      }

      await permission.request();
      await _refreshPermissionStatuses();
      SoundService().playTap();
    } catch (_) {
      await _refreshPermissionStatuses();
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    _slideController.dispose();
    _fadeController.dispose();
    _logoController.dispose();
    super.dispose();
  }

  void _nextStep() {
    SoundService().playClick();
    if (_currentPage < 4) {
      _pageController.animateToPage(
        _currentPage + 1,
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeInOutCubic,
      );
    }
  }

  void _previousStep() {
    SoundService().playTap();
    if (_currentPage > 0) {
      _pageController.animateToPage(
        _currentPage - 1,
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeInOutCubic,
      );
    }
  }

  void _skipPermissions() {
    SoundService().playTap();
    _pageController.animateToPage(
      2,
      duration: const Duration(milliseconds: 500),
      curve: Curves.easeInOutCubic,
    );
  }

  void _completeOnboarding() async {
    SoundService().playSuccess();

    await StorageService().saveTheme(
      _isDarkMode,
      _selectedAccent,
      useMaterialYou: _useMaterialYou,
    );
    await StorageService().setOnboardingCompleted(true);

    final theme = StationeryTheme.custom(
      isDark: _isDarkMode,
      accent: _selectedAccent,
      useMaterialYou: _useMaterialYou,
      materialYouPalette: _materialYouPalette,
    );

    if (!mounted) return;
    widget.onOnboardingComplete(theme);
  }

  @override
  Widget build(BuildContext context) {
    final theme = StationeryTheme.custom(
      isDark: _isDarkMode,
      accent: _selectedAccent,
      useMaterialYou: _useMaterialYou,
      materialYouPalette: _materialYouPalette,
    );

    return Scaffold(
      backgroundColor: theme.bg,
      body: SafeArea(
        child: FadeTransition(
          opacity: _fadeController,
          child: Column(
            children: [
              _OnboardingProgress(current: _currentPage, theme: theme),
              Expanded(
                child: PageView(
                  controller: _pageController,
                  physics: const NeverScrollableScrollPhysics(),
                  onPageChanged: (index) {
                    setState(() {
                      _currentPage = index;
                    });
                  },
                  children: [
                    _WelcomeStep1(
                      theme: theme,
                      logoController: _logoController,
                      onNext: _nextStep,
                    ),
                    _WelcomeStep2(
                      theme: theme,
                      permissions: _permissions,
                      onPermissionToggle: (key, value) {
                        if (value) {
                          _requestPermission(key);
                        }
                      },
                      onNext: _nextStep,
                      onSkip: _skipPermissions,
                    ),
                    _WelcomeStep3(
                      theme: theme,
                      isDarkMode: _isDarkMode,
                      selectedAccent: _selectedAccent,
                      useMaterialYou: _useMaterialYou,
                      soundOn: _soundOn,
                      hapticsOn: _hapticsOn,
                      notificationsOn: _notificationsOn,
                      onMaterialYouChanged: (enabled) async {
                        if (enabled) await _loadMaterialYouPalette();
                        if (!mounted) return;
                        setState(() => _useMaterialYou = enabled);
                      },
                      onDarkModeChanged: (isDark) {
                        setState(() => _isDarkMode = isDark);
                        _loadMaterialYouPalette();
                      },
                      onAccentChanged: (accent) {
                        setState(() {
                          _selectedAccent = accent;
                          _useMaterialYou = false;
                        });
                      },
                      onSoundChanged: (val) {
                        setState(() {
                          _soundOn = val;
                          SoundService().setSound(val);
                        });
                        SoundService().playClick();
                      },
                      onHapticsChanged: (val) {
                        setState(() {
                          _hapticsOn = val;
                          SoundService().setHaptics(val);
                        });
                        SoundService().playClick();
                      },
                      onNotificationsChanged: (val) async {
                        SoundService().playSpecialClick();
                        setState(() => _notificationsOn = val);
                        await StorageService().saveNotificationsEnabled(val);
                        if (val) {
                          await NotificationService().init();
                        }
                      },
                      onNext: _nextStep,
                      onBack: _previousStep,
                    ),
                    _WelcomeStep4(
                      theme: theme,
                      privacyReviewed: _privacyReviewed,
                      termsReviewed: _termsReviewed,
                      consentAccepted: _consentAccepted,
                      onPrivacyReviewed: () {
                        if (!_privacyReviewed) {
                          setState(() => _privacyReviewed = true);
                        }
                      },
                      onTermsReviewed: () {
                        if (!_termsReviewed) {
                          setState(() => _termsReviewed = true);
                        }
                      },
                      onConsentChanged: (value) {
                        SoundService().playTap();
                        setState(() => _consentAccepted = value);
                      },
                      onNext: _nextStep,
                      onBack: _previousStep,
                    ),
                    _WelcomeStep5(
                      theme: theme,
                      onComplete: _completeOnboarding,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// STEP 1: WELCOME WITH LOGO ANIMATION
// ============================================================================

class _WelcomeStep1 extends StatelessWidget {
  final StationeryTheme theme;
  final AnimationController logoController;
  final VoidCallback onNext;

  const _WelcomeStep1({
    required this.theme,
    required this.logoController,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    final logoHeight =
        ((MediaQuery.sizeOf(context).width - 64) / 3.65).clamp(40.0, 76.0);
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Spacer(),
          AnimatedBuilder(
            animation: logoController,
            builder: (context, child) {
              final scale = 0.94 + 0.06 * logoController.value;
              final opacity = logoController.value;
              return Transform.scale(
                scale: scale,
                child: Opacity(
                  opacity: opacity,
                  child: Column(
                    children: [
                      Text(
                        'Welcome to',
                        style: GoogleFonts.fredoka(
                          fontSize: 34,
                          fontWeight: FontWeight.w600,
                          color: theme.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      ToolerLogo(
                        height: logoHeight,
                        color: theme.text,
                        accentColor: theme.primary,
                        interactive: false,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const Spacer(flex: 2),

          // Next Button
          BouncyTap(
            onTap: onNext,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 18),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [theme.primary, theme.primaryDark],
                ),
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: theme.primary.withValues(alpha: 0.4),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'Get Started',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: ToolerTokens.onColor(theme.primary),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Icon(
                    Icons.arrow_forward_rounded,
                    color: ToolerTokens.onColor(theme.primary),
                    size: 24,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// STEP 2: PERMISSIONS
// ============================================================================

class _WelcomeStep2 extends StatelessWidget {
  final StationeryTheme theme;
  final Map<String, bool> permissions;
  final Function(String, bool) onPermissionToggle;
  final VoidCallback onNext;
  final VoidCallback onSkip;

  const _WelcomeStep2({
    required this.theme,
    required this.permissions,
    required this.onPermissionToggle,
    required this.onNext,
    required this.onSkip,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        children: [
          const SizedBox(height: 12),

          Text(
            'Permissions',
            style: GoogleFonts.fredoka(
              fontSize: 32,
              fontWeight: FontWeight.w600,
              color: theme.text,
            ),
          ),

          const SizedBox(height: 22),

          // Permissions List
          Expanded(
            child: ListView.separated(
              itemCount: permissions.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final entry = permissions.entries.elementAt(index);
                return _PermissionTile(
                  title: entry.key,
                  granted: entry.value,
                  theme: theme,
                  onToggle: (value) => onPermissionToggle(entry.key, value),
                );
              },
            ),
          ),

          const SizedBox(height: 20),

          // Buttons
          Row(
            children: [
              Expanded(
                child: BouncyTap(
                  onTap: onSkip,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    decoration: BoxDecoration(
                      color: theme.cardBg,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: theme.border),
                    ),
                    child: Text(
                      'Skip for Now',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: theme.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: BouncyTap(
                  onTap: onNext,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [theme.primary, theme.primaryDark],
                      ),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      'Continue',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: ToolerTokens.onColor(theme.primary),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PermissionTile extends StatelessWidget {
  final String title;
  final bool granted;
  final StationeryTheme theme;
  final Function(bool) onToggle;

  const _PermissionTile({
    required this.title,
    required this.granted,
    required this.theme,
    required this.onToggle,
  });

  IconData _getIcon() {
    switch (title) {
      case 'Camera':
        return Icons.camera_alt_rounded;
      case 'Microphone':
        return Icons.mic_rounded;
      case 'Storage':
        return Icons.folder_rounded;
      case 'Location':
        return Icons.location_on_rounded;
      case 'Notifications':
        return Icons.notifications_rounded;
      case 'Activity':
        return Icons.directions_walk_rounded;
      case 'Bluetooth':
        return Icons.bluetooth_rounded;
      case 'Phone':
        return Icons.signal_cellular_alt_rounded;
      case 'Display over apps':
        return Icons.picture_in_picture_alt_rounded;
      case 'Exact alarms':
        return Icons.alarm_rounded;
      case 'Install updates':
        return Icons.system_update_alt_rounded;
      case 'Background use':
        return Icons.battery_saver_rounded;
      default:
        return Icons.perm_device_info_rounded;
    }
  }

  String _descriptionForPermission(String title) {
    switch (title) {
      case 'Camera':
        return 'QR scan, camera test & document tools';
      case 'Microphone':
        return 'Noise meter, voice notes & recordings';
      case 'Storage':
        return 'File exports and optional all-files access';
      case 'Location':
        return 'Weather, compass, SOS & step route';
      case 'Notifications':
        return 'Alarms, timers & reminders';
      case 'Activity':
        return 'Hardware step counter & walking activity';
      case 'Bluetooth':
        return 'Wireless remotes & Bluetooth tools';
      case 'Phone':
        return 'Mobile network details for Speed Test';
      case 'Display over apps':
        return 'Optional floating overlays and popup tools';
      case 'Exact alarms':
        return 'Schedule precise alarms where Android requires access';
      case 'Install updates':
        return 'Allow APK installs started from the app updater';
      case 'Background use':
        return 'Optional help keeping alarms reliable';
      default:
        return 'Optional for full functionality';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.border),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: granted
                  ? theme.primary.withValues(alpha: 0.2)
                  : theme.border.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              _getIcon(),
              color: granted ? theme.primary : theme.textSecondary,
              size: 24,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: theme.text,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  granted
                      ? 'Permission granted'
                      : _descriptionForPermission(title),
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    color:
                        granted ? const Color(0xFF10B981) : theme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          Switch(
            value: granted,
            onChanged: onToggle,
            activeThumbColor: theme.primary,
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// STEP 3: THEME SELECTION
// ============================================================================

class _WelcomeStep3 extends StatelessWidget {
  final StationeryTheme theme;
  final bool isDarkMode;
  final ToolerAccent selectedAccent;
  final bool useMaterialYou;
  final bool soundOn;
  final bool hapticsOn;
  final bool notificationsOn;
  final Function(bool) onMaterialYouChanged;
  final Function(bool) onDarkModeChanged;
  final Function(ToolerAccent) onAccentChanged;
  final ValueChanged<bool> onSoundChanged;
  final ValueChanged<bool> onHapticsChanged;
  final ValueChanged<bool> onNotificationsChanged;
  final VoidCallback onNext;
  final VoidCallback onBack;

  const _WelcomeStep3({
    required this.theme,
    required this.isDarkMode,
    required this.selectedAccent,
    required this.useMaterialYou,
    required this.soundOn,
    required this.hapticsOn,
    required this.notificationsOn,
    required this.onMaterialYouChanged,
    required this.onDarkModeChanged,
    required this.onAccentChanged,
    required this.onSoundChanged,
    required this.onHapticsChanged,
    required this.onNotificationsChanged,
    required this.onNext,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final activeColor =
        useMaterialYou ? theme.accentColorDot : selectedAccent.swatchColor;
    final activeLabel =
        useMaterialYou ? 'Material You' : selectedAccent.displayName;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 16),
      child: Column(
        children: [
          Text(
            'Customize',
            style: GoogleFonts.fredoka(
              fontSize: 32,
              fontWeight: FontWeight.w600,
              color: theme.text,
            ),
          ),
          Expanded(
            child: ListView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.symmetric(vertical: 16),
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: theme.cardBg,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: theme.border),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        isDarkMode
                            ? Icons.dark_mode_rounded
                            : Icons.light_mode_rounded,
                        color: theme.primary,
                        size: 24,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          'Dark Mode',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: theme.text,
                          ),
                        ),
                      ),
                      Switch.adaptive(
                        value: isDarkMode,
                        activeTrackColor: theme.primary,
                        onChanged: onDarkModeChanged,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: theme.cardBg,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: theme.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Color Palette',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: theme.text,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.palette_outlined,
                                  color: theme.primary, size: 22),
                              const SizedBox(width: 12),
                              Text(
                                'Material You',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: theme.text,
                                ),
                              ),
                            ],
                          ),
                          Switch.adaptive(
                            value: useMaterialYou,
                            activeTrackColor: theme.primary,
                            onChanged: onMaterialYouChanged,
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOutCubic,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: theme.lavenderCard,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: theme.primary.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          children: [
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 260),
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: activeColor,
                                shape: BoxShape.circle,
                                border: Border.all(
                                    color: Colors.white, width: 2),
                              ),
                              child: Icon(
                                useMaterialYou
                                    ? Icons.auto_awesome_rounded
                                    : Icons.check_rounded,
                                color: ToolerTokens.onColor(activeColor),
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 220),
                                transitionBuilder: (child, animation) =>
                                    SlideTransition(
                                  position: Tween<Offset>(
                                    begin: const Offset(0.1, 0),
                                    end: Offset.zero,
                                  ).animate(animation),
                                  child: FadeTransition(
                                      opacity: animation, child: child),
                                ),
                                child: Text(
                                  activeLabel,
                                  key: ValueKey(activeLabel),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    color: theme.text,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      AnimatedColorPaletteSlider(
                        accents: ToolerAccent.values,
                        selectedAccent: selectedAccent,
                        isMaterialYouActive: useMaterialYou,
                        theme: theme,
                        onAccentSelected: onAccentChanged,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  key: const ValueKey('welcome_sounds_alerts_card'),
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: theme.cardBg,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: theme.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Sounds & Alerts',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: theme.text,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _alertRow(
                        key: const ValueKey('welcome_sound_switch'),
                        icon: Icons.volume_up_outlined,
                        label: 'Sound Click on Tap',
                        value: soundOn,
                        onChanged: onSoundChanged,
                      ),
                      Divider(color: theme.border, height: 14),
                      _alertRow(
                        key: const ValueKey('welcome_haptics_switch'),
                        icon: Icons.vibration_rounded,
                        label: 'Haptic Vibration on Tap',
                        value: hapticsOn,
                        onChanged: onHapticsChanged,
                      ),
                      Divider(color: theme.border, height: 14),
                      _alertRow(
                        key: const ValueKey('welcome_notifications_switch'),
                        icon: Icons.notifications_active_outlined,
                        label: 'Background Notifications',
                        value: notificationsOn,
                        onChanged: onNotificationsChanged,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Row(
            children: [
              Expanded(
                child: BouncyTap(
                  onTap: onBack,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    decoration: BoxDecoration(
                      color: theme.cardBg,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: theme.border),
                    ),
                    child: Text(
                      'Back',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: theme.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: BouncyTap(
                  onTap: onNext,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [theme.primary, theme.primaryDark],
                      ),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      'Continue',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: ToolerTokens.onColor(theme.primary),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _alertRow({
    required Key key,
    required IconData icon,
    required String label,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Row(
      children: [
        Icon(icon, size: 20, color: theme.textSecondary),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: theme.text,
            ),
          ),
        ),
        Switch.adaptive(
          key: key,
          value: value,
          activeTrackColor: theme.primary,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

// ============================================================================
// STEP 4: PRIVACY POLICY & TERMS (CIRCULAR SCROLL PROGRESS + STICKY CONSENT)
// ============================================================================

class _WelcomeStep4 extends StatefulWidget {
  final StationeryTheme theme;
  final bool privacyReviewed;
  final bool termsReviewed;
  final bool consentAccepted;
  final VoidCallback onPrivacyReviewed;
  final VoidCallback onTermsReviewed;
  final ValueChanged<bool> onConsentChanged;
  final VoidCallback onNext;
  final VoidCallback onBack;

  const _WelcomeStep4({
    required this.theme,
    required this.privacyReviewed,
    required this.termsReviewed,
    required this.consentAccepted,
    required this.onPrivacyReviewed,
    required this.onTermsReviewed,
    required this.onConsentChanged,
    required this.onNext,
    required this.onBack,
  });

  @override
  State<_WelcomeStep4> createState() => _WelcomeStep4State();
}

class _WelcomeStep4State extends State<_WelcomeStep4> {
  final ScrollController _scrollController = ScrollController();
  double _scrollProgress = 0.0;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _handleScroll());
  }

  @override
  void dispose() {
    _scrollController.removeListener(_handleScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _handleScroll() {
    if (!_scrollController.hasClients || !mounted) return;
    final pos = _scrollController.position;
    final double nextProgress = pos.maxScrollExtent <= 0
        ? 1.0
        : (pos.pixels / pos.maxScrollExtent).clamp(0.0, 1.0);
    if ((nextProgress - _scrollProgress).abs() >= 0.005 ||
        nextProgress == 0.0 ||
        nextProgress >= 0.99) {
      setState(() => _scrollProgress = nextProgress);
    }
    if (nextProgress >= 0.40 && !widget.privacyReviewed) {
      widget.onPrivacyReviewed();
    }
    if (nextProgress >= 0.90 && !widget.termsReviewed) {
      widget.onPrivacyReviewed();
      widget.onTermsReviewed();
    }
  }

  void _jumpToBottom() {
    if (!_scrollController.hasClients) return;
    SoundService().playClick();
    _scrollController.animateTo(
      _scrollController.position.maxScrollExtent,
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final bothReviewed =
        (widget.privacyReviewed && widget.termsReviewed) ||
            _scrollProgress >= 0.90;
    final canProceed = bothReviewed && widget.consentAccepted;
    final ringValue = bothReviewed ? 1.0 : _scrollProgress;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 14, 24, 10),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Privacy & Terms',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.fredoka(
                    fontSize: 30,
                    fontWeight: FontWeight.w600,
                    color: theme.text,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              GestureDetector(
                key: const ValueKey('onboarding_scroll_progress_ring'),
                onTap: bothReviewed ? null : _jumpToBottom,
                child: _ScrollProgressRing(
                  progress: ringValue,
                  completed: bothReviewed,
                  theme: theme,
                ),
              ),
            ],
          ),
        ),
        // Scrollable legal document body
        Expanded(
          child: ListView(
            controller: _scrollController,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 20),
            children: [
              _LegalDocumentCard(
                document: LegalDocuments.privacy,
                reviewed: widget.privacyReviewed || _scrollProgress >= 0.40,
                theme: theme,
              ),
              const SizedBox(height: 16),
              _LegalDocumentCard(
                document: LegalDocuments.terms,
                reviewed: bothReviewed,
                theme: theme,
              ),
            ],
          ),
        ),
        // Fixed Sticky Bottom Consent Footer (clean, no Review Both bar)
        Container(
          key: const ValueKey('onboarding_sticky_consent_bar'),
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
          decoration: BoxDecoration(
            color: theme.cardBg,
            border: Border(
              top: BorderSide(color: theme.border, width: 1.2),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: theme.isDark ? 0.35 : 0.08),
                blurRadius: 14,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Material(
                color: Colors.transparent,
                child: InkWell(
                  key: const ValueKey('onboarding_consent_row'),
                  onTap: () => widget.onConsentChanged(!widget.consentAccepted),
                  borderRadius: BorderRadius.circular(12),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 4,
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 48,
                            height: 48,
                            child: Checkbox(
                              key: const ValueKey('onboarding_consent_checkbox'),
                              value: widget.consentAccepted,
                              activeColor: const Color(0xFF10B981),
                              onChanged: (value) =>
                                  widget.onConsentChanged(value ?? false),
                              materialTapTargetSize:
                                  MaterialTapTargetSize.padded,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'I have read and agree to the Privacy Policy and Terms & Conditions',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                height: 1.3,
                                color: theme.text,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: BouncyTap(
                      onTap: widget.onBack,
                      child: _OnboardingActionButton(
                        label: 'Back',
                        theme: theme,
                        secondary: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: BouncyTap(
                      key: const ValueKey('onboarding_accept_continue_btn'),
                      onTap: canProceed ? widget.onNext : null,
                      child: _OnboardingActionButton(
                        label: 'Accept & Continue',
                        theme: theme,
                        enabled: canProceed,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ScrollProgressRing extends StatelessWidget {
  final double progress;
  final bool completed;
  final StationeryTheme theme;

  const _ScrollProgressRing({
    required this.progress,
    required this.completed,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    final activeColor = completed ? const Color(0xFF10B981) : theme.primary;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: activeColor.withValues(alpha: completed ? 0.14 : 0.08),
        shape: BoxShape.circle,
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            width: 30,
            height: 30,
            child: CircularProgressIndicator(
              value: progress.clamp(0.0, 1.0),
              strokeWidth: 3.0,
              strokeCap: StrokeCap.round,
              backgroundColor: theme.border,
              valueColor: AlwaysStoppedAnimation<Color>(activeColor),
            ),
          ),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: completed
                ? const Icon(
                    Icons.check_rounded,
                    key: ValueKey('scroll_done_check'),
                    size: 16,
                    color: Color(0xFF10B981),
                  )
                : Icon(
                    Icons.arrow_downward_rounded,
                    key: const ValueKey('scroll_down_hint'),
                    size: 13,
                    color: theme.textSecondary,
                  ),
          ),
        ],
      ),
    );
  }
}

class _LegalDocumentCard extends StatelessWidget {
  final LegalDocument document;
  final bool reviewed;
  final StationeryTheme theme;

  const _LegalDocumentCard({
    required this.document,
    required this.reviewed,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    final reviewedColor = theme.isDark
        ? const Color(0xFF34D399)
        : const Color(0xFF047857);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: reviewed ? reviewedColor.withValues(alpha: 0.72) : theme.border,
          width: reviewed ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            document.title,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: theme.text,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'Updated ${document.lastUpdated}',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11.5,
              color: theme.textSecondary,
            ),
          ),
          const SizedBox(height: 14),
          for (final section in document.sections) ...[
            Text(
              section.heading,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: theme.text,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              section.body,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13,
                height: 1.5,
                color: theme.textSecondary,
              ),
            ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }
}

class _OnboardingActionButton extends StatelessWidget {
  final String label;
  final StationeryTheme theme;
  final bool enabled;
  final bool secondary;

  const _OnboardingActionButton({
    required this.label,
    required this.theme,
    this.enabled = true,
    this.secondary = false,
  });

  @override
  Widget build(BuildContext context) {
    final active = enabled && !secondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
      decoration: BoxDecoration(
        gradient: active
            ? LinearGradient(colors: [theme.primary, theme.primaryDark])
            : null,
        color: active
            ? null
            : secondary
                ? theme.cardBg
                : theme.border.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(16),
        border: secondary ? Border.all(color: theme.border) : null,
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: GoogleFonts.plusJakartaSans(
          fontSize: 15,
          fontWeight: FontWeight.w800,
          color: active
              ? ToolerTokens.onColor(theme.primary)
              : theme.textSecondary,
        ),
      ),
    );
  }
}

// ============================================================================
// STEP 5: EXPLORE TOOLER
// ============================================================================

class _WelcomeStep5 extends StatefulWidget {
  final StationeryTheme theme;
  final VoidCallback onComplete;

  const _WelcomeStep5({
    required this.theme,
    required this.onComplete,
  });

  @override
  State<_WelcomeStep5> createState() => _WelcomeStep5State();
}

class _WelcomeStep5State extends State<_WelcomeStep5>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnimation;
  late final Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    );
    _scaleAnimation = Tween<double>(begin: 0.8, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutBack),
    );
    _pulseAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Spacer(),

          // Success Icon
          AnimatedBuilder(
            animation: _scaleAnimation,
            builder: (context, child) {
              return Transform.scale(
                scale: _scaleAnimation.value,
                child: Container(
                  width: 120,
                  height: 120,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [
                        Color(0xFF10B981),
                        Color(0xFF059669),
                      ],
                    ),
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF10B981).withValues(alpha: 0.4),
                        blurRadius: 30,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.check_rounded,
                    color: Colors.white,
                    size: 64,
                  ),
                ),
              );
            },
          ),

          const SizedBox(height: 32),

          Text(
            'You\'re All Set!',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 32,
              fontWeight: FontWeight.w800,
              color: widget.theme.text,
            ),
          ),

          const SizedBox(height: 44),

          AnimatedBuilder(
            animation: _pulseAnimation,
            builder: (context, child) {
              return BouncyTap(
                onTap: widget.onComplete,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        widget.theme.primary,
                        widget.theme.primaryDark,
                      ],
                    ),
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: widget.theme.primary.withValues(
                          alpha: 0.4 + 0.2 * _pulseAnimation.value,
                        ),
                        blurRadius: 24,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        'Explore Tooler',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: ToolerTokens.onColor(widget.theme.primary),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Icon(
                        Icons.rocket_launch_rounded,
                        color: ToolerTokens.onColor(widget.theme.primary),
                        size: 28,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),

          const Spacer(),
        ],
      ),
    );
  }
}

// ============================================================================
// COMBINED TOP ONBOARDING PROGRESS INDICATOR (Line + Active Glowing Pill Dot)
// ============================================================================

class _OnboardingProgress extends StatelessWidget {
  final int current;
  final StationeryTheme theme;

  const _OnboardingProgress({required this.current, required this.theme});

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: const ValueKey('onboarding_top_progress'),
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: List.generate(5, (index) {
          final isCurrent = index == current;
          final isDone = index < current;
          return AnimatedContainer(
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutCubic,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            width: isCurrent ? 34 : (isDone ? 20 : 8),
            height: 7,
            decoration: BoxDecoration(
              gradient: isCurrent
                  ? LinearGradient(
                      colors: [theme.primary, theme.primaryDark],
                    )
                  : null,
              color: isCurrent
                  ? null
                  : (isDone
                      ? theme.primary.withValues(alpha: 0.72)
                      : theme.border.withValues(alpha: 0.75)),
              borderRadius: BorderRadius.circular(999),
              boxShadow: isCurrent
                  ? [
                      BoxShadow(
                        color: theme.primary.withValues(alpha: 0.42),
                        blurRadius: 10,
                        offset: const Offset(0, 2),
                      ),
                    ]
                  : null,
            ),
          );
        }),
      ),
    );
  }
}
