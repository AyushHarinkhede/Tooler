import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:permission_handler/permission_handler.dart';
import '../data/legal_documents.dart';
import '../theme/stationery_theme.dart';
import '../services/storage_service.dart';
import '../services/sound_service.dart';
import '../services/widget_service.dart';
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
  final Function(StationeryTheme theme) onOnboardingComplete;

  const WelcomeScreen({
    super.key,
    this.initialTheme,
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

  // Theme selection state
  bool _isDarkMode = true;
  ToolerAccent _selectedAccent = ToolerAccent.lilac;
  bool _useMaterialYou = false;
  MaterialYouPalette? _materialYouPalette;

  // Privacy state
  bool _privacyAccepted = false;
  bool _termsAccepted = false;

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
                      onNext: _nextStep,
                      onBack: _previousStep,
                    ),
                    _WelcomeStep4(
                      theme: theme,
                      privacyAccepted: _privacyAccepted,
                      termsAccepted: _termsAccepted,
                      onPrivacyChanged: (value) {
                        setState(() => _privacyAccepted = value);
                      },
                      onTermsChanged: (value) {
                        setState(() => _termsAccepted = value);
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
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Icon(
                    Icons.arrow_forward_rounded,
                    color: Colors.white,
                    size: 24,
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // Page Indicator
          _PageIndicator(current: 0, total: 5, theme: theme),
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
      padding: const EdgeInsets.all(32),
      child: Column(
        children: [
          const SizedBox(height: 18),

          Text(
            'Permissions',
            style: GoogleFonts.fredoka(
              fontSize: 32,
              fontWeight: FontWeight.w600,
              color: theme.text,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Optional access for the tools that need it',
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 14,
              color: theme.textSecondary,
            ),
          ),

          const SizedBox(height: 32),

          // Permissions List
          Expanded(
            child: ListView.separated(
              itemCount: permissions.length + 1,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                if (index == permissions.length) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'NFC and infrared tools use compatible device hardware. You can change permissions later in Android Settings.',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        height: 1.45,
                        color: theme.textSecondary,
                      ),
                    ),
                  );
                }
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

          const SizedBox(height: 24),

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
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),
          _PageIndicator(current: 1, total: 5, theme: theme),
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
  final Function(bool) onMaterialYouChanged;
  final Function(bool) onDarkModeChanged;
  final Function(ToolerAccent) onAccentChanged;
  final VoidCallback onNext;
  final VoidCallback onBack;

  const _WelcomeStep3({
    required this.theme,
    required this.isDarkMode,
    required this.selectedAccent,
    required this.useMaterialYou,
    required this.onMaterialYouChanged,
    required this.onDarkModeChanged,
    required this.onAccentChanged,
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
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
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
              padding: const EdgeInsets.symmetric(vertical: 18),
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
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Dark Mode',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: theme.text,
                              ),
                            ),
                            Text(
                              isDarkMode ? 'Midnight Obsidian' : 'Clean Pure White',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12,
                                color: theme.textSecondary,
                              ),
                            ),
                          ],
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
                const SizedBox(height: 18),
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
                      const SizedBox(height: 14),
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
                                color: activeColor.computeLuminance() > 0.55
                                    ? Colors.black87
                                    : Colors.white,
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
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 62,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: ToolerAccent.values.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(width: 12),
                          itemBuilder: (context, index) {
                            final accent = ToolerAccent.values[index];
                            final selected =
                                !useMaterialYou && accent == selectedAccent;
                            return Center(
                              child: GestureDetector(
                                onTap: useMaterialYou
                                    ? null
                                    : () => onAccentChanged(accent),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 240),
                                  curve: Curves.easeOutCubic,
                                  width: selected ? 52 : 42,
                                  height: selected ? 52 : 42,
                                  decoration: BoxDecoration(
                                    color: accent.swatchColor,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: selected
                                          ? Colors.white
                                          : theme.border,
                                      width: selected ? 3 : 1,
                                    ),
                                    boxShadow: selected
                                        ? [
                                            BoxShadow(
                                              color: accent.swatchColor
                                                  .withValues(alpha: 0.4),
                                              blurRadius: 12,
                                            ),
                                          ]
                                        : null,
                                  ),
                                  child: selected
                                      ? const Icon(Icons.check_rounded,
                                          color: Colors.white, size: 22)
                                      : null,
                                ),
                              ),
                            );
                          },
                        ),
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
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _PageIndicator(current: 2, total: 5, theme: theme),
        ],
      ),
    );
  }
}

// ============================================================================
// STEP 4: PRIVACY POLICY & TERMS
// ============================================================================

class _WelcomeStep4 extends StatelessWidget {
  final StationeryTheme theme;
  final bool privacyAccepted;
  final bool termsAccepted;
  final Function(bool) onPrivacyChanged;
  final Function(bool) onTermsChanged;
  final VoidCallback onNext;
  final VoidCallback onBack;

  const _WelcomeStep4({
    required this.theme,
    required this.privacyAccepted,
    required this.termsAccepted,
    required this.onPrivacyChanged,
    required this.onTermsChanged,
    required this.onNext,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final canProceed = privacyAccepted && termsAccepted;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
      child: Column(
        children: [
          Text(
            'Privacy & Terms',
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
                _LegalDocumentCard(
                  document: LegalDocuments.privacy,
                  accepted: privacyAccepted,
                  onAccepted: onPrivacyChanged,
                  theme: theme,
                ),
                const SizedBox(height: 16),
                _LegalDocumentCard(
                  document: LegalDocuments.terms,
                  accepted: termsAccepted,
                  onAccepted: onTermsChanged,
                  theme: theme,
                ),
              ],
            ),
          ),
          Row(
            children: [
              Expanded(
                child: BouncyTap(
                  onTap: onBack,
                  child: _OnboardingActionButton(
                    label: 'Back',
                    theme: theme,
                    secondary: true,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: BouncyTap(
                  onTap: canProceed ? onNext : null,
                  child: _OnboardingActionButton(
                    label: canProceed ? 'Accept & Continue' : 'Review both',
                    theme: theme,
                    enabled: canProceed,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _PageIndicator(current: 3, total: 5, theme: theme),
        ],
      ),
    );
  }
}

class _LegalDocumentCard extends StatelessWidget {
  final LegalDocument document;
  final bool accepted;
  final ValueChanged<bool> onAccepted;
  final StationeryTheme theme;

  const _LegalDocumentCard({
    required this.document,
    required this.accepted,
    required this.onAccepted,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: accepted ? const Color(0xFF10B981) : theme.border,
          width: accepted ? 2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            document.title,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: theme.text,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Updated ${document.lastUpdated}',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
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
          const Divider(),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            activeColor: const Color(0xFF10B981),
            value: accepted,
            onChanged: (value) => onAccepted(value ?? false),
            title: Text(
              'I have read and agree to this document',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: theme.text,
              ),
            ),
          ),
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
          color: active ? Colors.white : theme.textSecondary,
        ),
      ),
    );
  }
}

// ============================================================================
// STEP 5: EXPLORE TOOLER
// ============================================================================
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 54,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: ToolerAccent.values.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final accent = ToolerAccent.values[index];
                final isSelected = selectedAccent == accent;
                return GestureDetector(
                  onTap: () => onAccentChanged(accent),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: accent.swatchColor,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isSelected ? theme.text : theme.border,
                        width: isSelected ? 3 : 1,
                      ),
                      boxShadow: isSelected
                          ? [
                              BoxShadow(
                                color:
                                    accent.swatchColor.withValues(alpha: 0.45),
                                blurRadius: 10,
                              ),
                            ]
                          : null,
                    ),
                    child: isSelected
                        ? const Icon(Icons.check_rounded,
                            color: Colors.white, size: 22)
                        : null,
                  ),
                );
              },
            ),
          ),

          const SizedBox(height: 24),

          // Buttons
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
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),
          _PageIndicator(current: 2, total: 5, theme: theme),
        ],
      ),
    );
  }
}

class _ThemeModeTile extends StatelessWidget {
  final StationeryThemeMode mode;
  final bool isSelected;
  final StationeryTheme theme;
  final VoidCallback onTap;

  const _ThemeModeTile({
    required this.mode,
    required this.isSelected,
    required this.theme,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final previewTheme = StationeryTheme(mode);

    return BouncyTap(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              previewTheme.primary.withValues(alpha: 0.15),
              previewTheme.primary.withValues(alpha: 0.05),
              theme.cardBg,
            ],
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? previewTheme.primary : theme.border,
            width: isSelected ? 2.5 : 1.5,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: previewTheme.primary.withValues(alpha: 0.3),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: previewTheme.primary,
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              _getThemeName(mode),
              style: GoogleFonts.plusJakartaSans(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: theme.text,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _getThemeName(StationeryThemeMode mode) {
    switch (mode) {
      case StationeryThemeMode.classicDoodle:
        return 'Classic Doodle';
      case StationeryThemeMode.blueprintChalkboard:
        return 'Blueprint Chalkboard';
      case StationeryThemeMode.neonHighlighter:
        return 'Neon Highlighter';
    }
  }
}

// ============================================================================
// STEP 4: PRIVACY POLICY & TERMS
// ============================================================================

class _WelcomeStep4 extends StatelessWidget {
  final StationeryTheme theme;
  final bool privacyAccepted;
  final bool termsAccepted;
  final Function(bool) onPrivacyChanged;
  final Function(bool) onTermsChanged;
  final VoidCallback onNext;
  final VoidCallback onBack;

  const _WelcomeStep4({
    required this.theme,
    required this.privacyAccepted,
    required this.termsAccepted,
    required this.onPrivacyChanged,
    required this.onTermsChanged,
    required this.onNext,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final canProceed = privacyAccepted && termsAccepted;

    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        children: [
          const SizedBox(height: 40),

          // Header
          Text(
            'Legal & Privacy',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 32,
              fontWeight: FontWeight.w800,
              color: theme.text,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Please review and accept to continue',
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 14,
              color: theme.textSecondary,
            ),
          ),

          const SizedBox(height: 24),

          // Privacy Policy
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                children: [
                  _LegalSection(
                    title: 'Privacy Policy',
                    icon: Icons.privacy_tip_rounded,
                    theme: theme,
                    accepted: privacyAccepted,
                    onAccept: onPrivacyChanged,
                    content: '''
We value your privacy. Tooler collects minimal data necessary for app functionality:

• Camera: For QR scanning and document capture
• Microphone: For voice recording features
• Storage: To save your files and encrypted vault data
• Location: For weather and compass features
• Notifications: For alarms and reminders

Your data is stored locally on your device. We do not sell or share your personal information with third parties.
                    ''',
                  ),
                  const SizedBox(height: 16),
                  _LegalSection(
                    title: 'Terms & Conditions',
                    icon: Icons.gavel_rounded,
                    theme: theme,
                    accepted: termsAccepted,
                    onAccept: onTermsChanged,
                    content: '''
By using Tooler, you agree to:

• Use the app for personal, non-commercial purposes
• Not attempt to reverse engineer or modify the app
• Respect intellectual property rights
• Report bugs and issues to help improve the app

Tooler is provided "as is" without warranties of any kind. The developers are not liable for any damages arising from the use of this application.
                    ''',
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // Buttons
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
                  onTap: canProceed ? onNext : null,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    decoration: BoxDecoration(
                      gradient: canProceed
                          ? LinearGradient(
                              colors: [theme.primary, theme.primaryDark],
                            )
                          : null,
                      color: canProceed
                          ? null
                          : theme.border.withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      'Accept & Continue',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: canProceed ? Colors.white : theme.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),
          _PageIndicator(current: 3, total: 5, theme: theme),
        ],
      ),
    );
  }
}

class _LegalSection extends StatefulWidget {
  final String title;
  final IconData icon;
  final StationeryTheme theme;
  final bool accepted;
  final Function(bool) onAccept;
  final String content;

  const _LegalSection({
    required this.title,
    required this.icon,
    required this.theme,
    required this.accepted,
    required this.onAccept,
    required this.content,
  });

  @override
  State<_LegalSection> createState() => _LegalSectionState();
}

class _LegalSectionState extends State<_LegalSection> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: widget.theme.cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color:
              widget.accepted ? const Color(0xFF10B981) : widget.theme.border,
          width: widget.accepted ? 2 : 1,
        ),
      ),
      child: Column(
        children: [
          ListTile(
            leading: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: widget.accepted
                    ? const Color(0xFF10B981).withValues(alpha: 0.2)
                    : widget.theme.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                widget.icon,
                color: widget.accepted
                    ? const Color(0xFF10B981)
                    : widget.theme.primary,
                size: 22,
              ),
            ),
            title: Text(
              widget.title,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: widget.theme.text,
              ),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Checkbox(
                  value: widget.accepted,
                  activeColor: const Color(0xFF10B981),
                  onChanged: (value) => widget.onAccept(value ?? false),
                ),
                IconButton(
                  icon: Icon(
                    _expanded ? Icons.expand_less : Icons.expand_more,
                    color: widget.theme.textSecondary,
                  ),
                  onPressed: () {
                    setState(() => _expanded = !_expanded);
                  },
                ),
              ],
            ),
          ),
          if (_expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Text(
                widget.content,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  color: widget.theme.textSecondary,
                  height: 1.5,
                ),
              ),
            ),
        ],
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

          // Ready Text
          Text(
            'You\'re All Set!',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 32,
              fontWeight: FontWeight.w800,
              color: widget.theme.text,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Your personalized Tooler experience is ready',
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 16,
              color: widget.theme.textSecondary,
            ),
          ),

          const SizedBox(height: 48),

          // Explore Button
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
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Icon(
                        Icons.rocket_launch_rounded,
                        color: Colors.white,
                        size: 28,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),

          const Spacer(),

          _PageIndicator(current: 4, total: 5, theme: widget.theme),
        ],
      ),
    );
  }
}

// ============================================================================
// PAGE INDICATOR
// ============================================================================

class _PageIndicator extends StatelessWidget {
  final int current;
  final int total;
  final StationeryTheme theme;

  const _PageIndicator({
    required this.current,
    required this.total,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(total, (index) {
        final isActive = index == current;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          margin: const EdgeInsets.symmetric(horizontal: 4),
          width: isActive ? 24 : 8,
          height: 8,
          decoration: BoxDecoration(
            color: isActive ? theme.primary : theme.border,
            borderRadius: BorderRadius.circular(4),
          ),
        );
      }),
    );
  }
}

// ============================================================================
// ONBOARDING PROGRESS INDICATOR
// ============================================================================

class _OnboardingProgress extends StatelessWidget {
  final int current;
  final StationeryTheme theme;

  const _OnboardingProgress({required this.current, required this.theme});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 10, 24, 4),
      child: Row(
        children: List.generate(5, (index) {
          final isActive = index <= current;
          return Expanded(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 320),
              curve: Curves.easeOutCubic,
              height: 4,
              margin: EdgeInsets.only(right: index == 4 ? 0 : 6),
              decoration: BoxDecoration(
                color: isActive
                    ? theme.primary
                    : theme.border.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(999),
                boxShadow: isActive
                    ? [
                        BoxShadow(
                          color: theme.primary.withValues(alpha: 0.28),
                          blurRadius: 8,
                        ),
                      ]
                    : null,
              ),
            ),
          );
        }),
      ),
    );
  }
}
