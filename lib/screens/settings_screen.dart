import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';
import '../data/legal_documents.dart';
import '../theme/stationery_theme.dart';
import '../services/sound_service.dart';
import '../services/storage_service.dart';
import '../services/notification_service.dart';
import '../services/widget_service.dart';
import '../services/app_update_service.dart';
import '../widgets_3d/tooler_logo.dart';
import '../widgets_3d/bouncy_tap.dart';
import '../widgets_3d/tooler_character.dart';
import '../widgets_3d/tooler_svg_icons.dart';
import '../widgets_3d/app_update_hover_sheet.dart';
import '../widgets_3d/backup_restore_sheet.dart';
import 'widget_settings_screen.dart';

class _RestartConfirmationDialog extends StatefulWidget {
  final StationeryTheme theme;

  const _RestartConfirmationDialog({required this.theme});

  @override
  State<_RestartConfirmationDialog> createState() =>
      _RestartConfirmationDialogState();
}

class _RestartConfirmationDialogState
    extends State<_RestartConfirmationDialog> {
  static const _holdDuration = Duration(seconds: 5);
  Timer? _holdTimer;
  DateTime? _holdStarted;
  double _progress = 0;
  bool _ready = false;

  void _startHold(PointerDownEvent event) {
    if (_ready || _holdTimer != null) return;
    _holdStarted = DateTime.now();
    _holdTimer = Timer.periodic(const Duration(milliseconds: 50), (timer) {
      final elapsed = DateTime.now().difference(_holdStarted!);
      final progress = (elapsed.inMilliseconds / _holdDuration.inMilliseconds)
          .clamp(0.0, 1.0);
      if (!mounted) return;
      setState(() {
        _progress = progress;
        if (progress >= 1) _ready = true;
      });
      if (_ready) timer.cancel();
    });
  }

  void _endHold(PointerEvent event) {
    _holdTimer?.cancel();
    _holdTimer = null;
    _holdStarted = null;
    if (!_ready && mounted) setState(() => _progress = 0);
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    return AlertDialog(
      backgroundColor: theme.cardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: theme.border),
      ),
      title: Text(
        'Restart to Welcome?',
        style: GoogleFonts.plusJakartaSans(
          fontSize: 18,
          fontWeight: FontWeight.w800,
          color: theme.text,
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Tooler will return to its welcome and setup screens. Your saved tools, notes and settings will remain.',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 14,
              height: 1.45,
              color: theme.textSecondary,
            ),
          ),
          const SizedBox(height: 18),
          Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: _startHold,
            onPointerUp: _endHold,
            onPointerCancel: _endHold,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: theme.lavenderCard,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: theme.border),
              ),
              child: Column(
                children: [
                  Text(
                    _ready
                        ? 'Restart is ready'
                        : 'Press and hold here for 5 seconds',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: theme.text,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: _progress,
                      minHeight: 6,
                      backgroundColor: theme.border,
                      color: theme.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text('Cancel', style: TextStyle(color: theme.textSecondary)),
        ),
        FilledButton(
          onPressed: _ready ? () => Navigator.of(context).pop(true) : null,
          style: FilledButton.styleFrom(
            backgroundColor: theme.primary,
            foregroundColor: ToolerTokens.onColor(theme.primary),
            disabledBackgroundColor: theme.border,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          child: const Text('Restart'),
        ),
      ],
    );
  }
}

/// ---------------------------------------------------------------------------
/// REDESIGNED MINIMAL SETTINGS SCREEN
/// - Pure Tooler identity
/// - Modern Dark Mode switch
/// - Compact Color Accent bars with round color preview dots
/// - Tactile Sound & Haptic Vibration toggles
/// - Notifications & Background persistence toggle
/// - Terms and Conditions & Privacy Policy dialogs
/// - About Developer (Ayush Harinkhede) and dedicated Send Feedback email launch
/// ---------------------------------------------------------------------------

class SettingsScreen extends StatefulWidget {
  final StationeryTheme theme;
  final Function(StationeryThemeMode mode) onThemeChanged;
  final Future<void> Function()? onRestartToWelcome;
  final VoidCallback? onOpenCustomizeHome;

  const SettingsScreen({
    super.key,
    required this.theme,
    required this.onThemeChanged,
    this.onRestartToWelcome,
    this.onOpenCustomizeHome,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with WidgetsBindingObserver {
  final AppUpdateService _updateService = AppUpdateService();
  late bool _isDark;
  late ToolerAccent _accent;
  late bool _useMaterialYou;
  MaterialYouPalette? _materialYouPalette;
  late bool _soundOn;
  late bool _hapticsOn;
  bool _notificationsOn = true;
  bool _tamperProtection = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _updateService.ensureListening();
    _updateService.checkForUpdate();
    _isDark = widget.theme.isDark;
    _accent = widget.theme.accentPalette;
    _useMaterialYou = widget.theme.useMaterialYou;
    _materialYouPalette = widget.theme.materialYouPalette;
    _soundOn = SoundService().soundEnabled;
    _hapticsOn = SoundService().hapticsEnabled;
    _loadMaterialYouPalette();
    _loadNotificationPref();
    _loadTamperPref();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _updateService.status == AppUpdateStatus.needsPermission) {
      _checkAndResumePendingInstall();
    }
  }

  Future<void> _checkAndResumePendingInstall() async {
    final allowed = await _updateService.canInstallUnknownPackages();
    if (allowed) {
      await _updateService.launchPendingInstall();
    }
  }

  Future<void> _loadMaterialYouPalette() async {
    final palette =
        await WidgetService().getMaterialYouPalette(isDark: _isDark);
    if (mounted) {
      setState(() => _materialYouPalette = palette);
    }
  }

  void _loadNotificationPref() async {
    final enabled = await StorageService().loadNotificationsEnabled();
    if (mounted) {
      setState(() => _notificationsOn = enabled);
    }
  }

  void _loadTamperPref() async {
    final enabled = await StorageService().loadTamperProtection();
    if (mounted) {
      setState(() => _tamperProtection = enabled);
    }
  }

  void _onToggleTamperProtection(bool val) async {
    SoundService().playSpecialClick();
    setState(() => _tamperProtection = val);
    await StorageService().saveTamperProtection(val);
  }

  StationeryThemeMode _resolveThemeMode() {
    if (_isDark) return StationeryThemeMode.blueprintChalkboard;
    if (!_useMaterialYou && _accent == ToolerAccent.rose) {
      return StationeryThemeMode.neonHighlighter;
    }
    return StationeryThemeMode.classicDoodle;
  }

  void _onToggleDarkMode(bool val) async {
    SoundService().playClick();
    setState(() => _isDark = val);
    final sysPalette =
        await WidgetService().getMaterialYouPalette(isDark: _isDark);
    if (!mounted) return;
    setState(() => _materialYouPalette = sysPalette);
    await StorageService().saveTheme(
      _isDark,
      _accent,
      useMaterialYou: _useMaterialYou,
    );
    final updatedTheme = await StorageService().loadTheme();
    await WidgetService().syncToNative(updatedTheme);
    widget.onThemeChanged(_resolveThemeMode());
  }

  StationeryTheme get _currentTheme => StationeryTheme.custom(
        isDark: _isDark,
        accent: _accent,
        useMaterialYou: _useMaterialYou,
        materialYouPalette: _materialYouPalette,
      );

  void _onToggleMaterialYou(bool val) async {
    SoundService().playClick();
    HapticFeedback.selectionClick();
    setState(() => _useMaterialYou = val);
    if (val) {
      final sysPalette =
          await WidgetService().getMaterialYouPalette(isDark: _isDark);
      if (mounted) {
        setState(() => _materialYouPalette = sysPalette);
      }
    }
    await StorageService().saveTheme(
      _isDark,
      _accent,
      useMaterialYou: val,
    );
    final updatedTheme = await StorageService().loadTheme();
    await WidgetService().syncToNative(updatedTheme);
    widget.onThemeChanged(_resolveThemeMode());
  }

  void _onSelectAccent(ToolerAccent accent) async {
    SoundService().playClick();
    setState(() {
      _accent = accent;
      _useMaterialYou = false;
    });
    await StorageService().saveTheme(
      _isDark,
      _accent,
      useMaterialYou: false,
    );
    final updatedTheme = await StorageService().loadTheme();
    await WidgetService().syncToNative(updatedTheme);
    widget.onThemeChanged(_resolveThemeMode());
  }

  void _onToggleNotifications(bool val) async {
    SoundService().playSpecialClick();
    setState(() => _notificationsOn = val);
    await StorageService().saveNotificationsEnabled(val);
    if (val) {
      await NotificationService().init();
    }
  }

  void _launchSendFeedback() async {
    SoundService().playSpecialClick();
    final Uri emailLaunchUri = Uri(
      scheme: 'mailto',
      path: 'ayushharinkhere2005@gmail.com',
      queryParameters: {
        'subject': 'Tooler App Feedback & Suggestions',
        'body':
            'Hi Ayush,\n\nI have the following feedback regarding Tooler:\n\n',
      },
    );
    try {
      await launchUrl(emailLaunchUri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not open default email client.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  void _showTermsDialog() {
    SoundService().playClick();
    showDialog(
      context: context,
      builder: (context) {
        final theme = _currentTheme;
        return AlertDialog(
          backgroundColor: theme.cardBg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(color: theme.border, width: 1.2),
          ),
          title: Row(
            children: [
              Icon(Icons.gavel_rounded, color: theme.primary, size: 22),
              const SizedBox(width: 10),
              Text(
                'Terms & Conditions',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: theme.text,
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Last updated: ${LegalDocuments.terms.lastUpdated}',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: theme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (final section in LegalDocuments.terms.sections)
                    _buildLegalSection(
                      section.heading,
                      section.body,
                      theme,
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                SoundService().playClick();
                Navigator.pop(context);
              },
              child: Text(
                'Understood',
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.w700,
                  color: theme.primary,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  void _showPrivacyPolicyDialog() {
    SoundService().playClick();
    showDialog(
      context: context,
      builder: (context) {
        final theme = _currentTheme;
        return AlertDialog(
          backgroundColor: theme.cardBg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(color: theme.border, width: 1.2),
          ),
          title: Row(
            children: [
              Icon(Icons.privacy_tip_outlined, color: theme.primary, size: 22),
              const SizedBox(width: 10),
              Text(
                'Privacy Policy',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: theme.text,
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Updated: ${LegalDocuments.privacy.lastUpdated}',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: theme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (final section in LegalDocuments.privacy.sections)
                    _buildLegalSection(
                      section.heading,
                      section.body,
                      theme,
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                SoundService().playClick();
                Navigator.pop(context);
              },
              child: Text(
                'Close',
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.w700,
                  color: theme.primary,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildLegalSection(String title, String body, StationeryTheme theme) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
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
          const SizedBox(height: 4),
          Text(
            body,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              height: 1.45,
              color: theme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  void _showAboutDialog() {
    SoundService().playSpecialClick();
    showDialog(
      context: context,
      builder: (context) {
        final theme = _currentTheme;
        return AlertDialog(
          backgroundColor: theme.cardBg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(color: theme.border, width: 1.2),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              ToolerCharacter.designing(
                theme: theme,
                width: 140,
                height: 105,
                animate: true,
              ),
              const SizedBox(height: 12),
              ToolerLogo(
                height: 40,
                color: theme.text,
                accentColor: theme.primary,
              ),
              const SizedBox(height: 12),
              Text(
                'A clean, aesthetic, minimal multi-utility application offering precision calculators, unit converters, geometric sizers, live compass sensors, and productivity tools with zero clutter.',
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  height: 1.45,
                  color: theme.textSecondary,
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: theme.lavenderCard,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: theme.border, width: 1),
                ),
                child: Column(
                  children: [
                    Text(
                      'Created by',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: theme.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Ayush Harinkhede',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: theme.text,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _updateService.currentVersionName.isEmpty
                          ? 'Tooler Master Edition'
                          : 'v${_updateService.currentVersionName} • Tooler Master Edition',
                      style: GoogleFonts.robotoMono(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: theme.primary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                SoundService().playClick();
                Navigator.pop(context);
              },
              child: Text(
                'Close',
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.w700,
                  color: theme.textSecondary,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  void _openUpdateHoverPage() {
    AppUpdateHoverModal.show(context, theme: _currentTheme);
  }

  Widget _buildUpdateAppCard(StationeryTheme theme) {
    return _buildSectionCard(
      title: 'Update App',
      child: _buildUpdateActionRow(theme),
    );
  }

  Widget _buildUpdateActionRow(StationeryTheme theme) {
    final onPrimary = ToolerTokens.onColor(theme.primary);
    return BouncyTap(
      key: const ValueKey('update_action_hover_trigger'),
      onTap: _openUpdateHoverPage,
      scaleFraction: 0.98,
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: theme.primary,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            ToolerSvgIcon(
              kind: ToolerSvgKind.cloudDownload,
              size: 18,
              color: onPrimary,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                'Update',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: onPrimary,
                ),
              ),
            ),
            Flexible(
              flex: 2,
              child: ListenableBuilder(
                listenable: _updateService,
                builder: (context, _) {
                  if (!_updateService.updateAvailable ||
                      _updateService.remoteVersionName.isEmpty) {
                    return const SizedBox.shrink();
                  }
                  return Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Badge(
                      backgroundColor: onPrimary,
                      textColor: theme.primary,
                      label: Text(
                        'v${_updateService.remoteVersionName} available',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _confirmClearData() {
    SoundService().playClick();
    showDialog(
      context: context,
      builder: (context) {
        final theme = _currentTheme;
        return AlertDialog(
          backgroundColor: theme.cardBg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(color: theme.border, width: 1.2),
          ),
          title: Text(
            'Clear Local Data?',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: Colors.red,
            ),
          ),
          content: Text(
            'This will reset calculation history, custom counters, active timer/stopwatch states, and tasks.',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 14,
              color: theme.textSecondary,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child:
                  Text('Cancel', style: TextStyle(color: theme.textSecondary)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () async {
                SoundService().playClick();
                final nav = Navigator.of(context);
                final messenger = ScaffoldMessenger.of(context);
                await StorageService().clearAllData();
                await StorageService().clearTimerState();
                await StorageService().clearStopwatchState();
                if (mounted) {
                  nav.pop();
                  messenger.showSnackBar(
                    const SnackBar(
                      content: Text('All local data cleared successfully'),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              },
              child: const Text('Clear', style: TextStyle(color: Colors.white)),
            ),
          ],
        );
      },
    );
  }

  Future<void> _confirmRestartToWelcome() async {
    SoundService().playClick();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _RestartConfirmationDialog(theme: _currentTheme),
    );
    if (confirmed != true || !mounted) return;
    Navigator.of(context).pop();
    if (widget.onRestartToWelcome != null) {
      await widget.onRestartToWelcome!();
    } else {
      await StorageService().setOnboardingCompleted(false);
    }
  }

  void _openBackupSheet({String initialMode = 'both'}) {
    SoundService().playClick();
    BackupRestoreSheet.show(
      context: context,
      theme: _currentTheme,
      initialMode: initialMode,
      onRestored: () async {
        final storage = StorageService();
        final restoredTheme = await storage.loadTheme();
        final sound = await storage.loadSoundEnabled();
        final haptics = await storage.loadHapticsEnabled();
        SoundService().setSound(sound);
        SoundService().setHaptics(haptics);
        if (!mounted) return;
        setState(() {
          _isDark = restoredTheme.isDark;
          _accent = restoredTheme.accentPalette;
          _useMaterialYou = restoredTheme.useMaterialYou;
          _soundOn = sound;
          _hapticsOn = haptics;
        });
        _loadMaterialYouPalette();
        _loadNotificationPref();
        _loadTamperPref();
        widget.onThemeChanged(restoredTheme.mode);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = _currentTheme;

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
            child: Icon(Icons.arrow_back_ios_new_rounded,
                size: 19, color: theme.text),
          ),
        ),
        title: Text(
          'Settings',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
            color: theme.text,
          ),
        ),
      ),
      body: SafeArea(
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          children: [
            // 1. Dark Mode Toggle Card
            _buildSectionCard(
              title: 'Appearance',
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: theme.lavenderCard,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            _isDark
                                ? Icons.dark_mode_rounded
                                : Icons.light_mode_rounded,
                            size: 20,
                            color: theme.primary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Dark Mode',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: theme.text,
                                ),
                              ),
                              Text(
                                _isDark
                                    ? 'Midnight Obsidian'
                                    : 'Clean Pure White',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  color: theme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch.adaptive(
                    value: _isDark,
                    activeTrackColor: theme.primary,
                    onChanged: _onToggleDarkMode,
                  ),
                ],
              ),
            ),

            const SizedBox(height: 18),

            // 2. Color Accent Palette (Material You system toggle + animated gliding palette carousel)
            _buildSectionCard(
              title: 'Color Palette',
              child: Builder(
                builder: (context) {
                  final Color previewSwatch = _useMaterialYou
                      ? theme.accentColorDot
                      : _accent.swatchColor;
                  final Color swatchContrast =
                      ToolerTokens.onColor(previewSwatch);
                  final String activeLabel =
                      _useMaterialYou ? 'Material You' : _accent.displayName;

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Material You vs Custom Palette Switch Toggle
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 240),
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: theme.lavenderCard,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  _useMaterialYou
                                      ? Icons.auto_awesome_rounded
                                      : Icons.palette_outlined,
                                  size: 18,
                                  color: theme.primary,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Text(
                                'Material You',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                  color: theme.text,
                                ),
                              ),
                            ],
                          ),
                          Switch.adaptive(
                            key: const ValueKey('material_you_switch'),
                            value: _useMaterialYou,
                            activeTrackColor: theme.primary,
                            onChanged: _onToggleMaterialYou,
                          ),
                        ],
                      ),

                      const SizedBox(height: 12),

                      // Clean Active Color Banner (no captions, no ACTIVE badge, no Explore button)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOutCubic,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 14),
                        decoration: BoxDecoration(
                          color: theme.lavenderCard,
                          borderRadius:
                              BorderRadius.circular(ToolerTokens.radiusInner),
                          border: Border.all(
                            color: theme.primary.withValues(alpha: 0.38),
                            width: 1.4,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: theme.primary.withValues(alpha: 0.08),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 260),
                              curve: Curves.easeOutCubic,
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: previewSwatch,
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color:
                                        previewSwatch.withValues(alpha: 0.40),
                                    blurRadius: 10,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                                border: Border.all(
                                  color: previewSwatch.computeLuminance() > 0.65
                                      ? theme.text.withValues(alpha: 0.28)
                                      : (theme.isDark
                                          ? Colors.white.withValues(alpha: 0.85)
                                          : theme.cardBg),
                                  width: 2.2,
                                ),
                              ),
                              child: Center(
                                child: Icon(
                                  _useMaterialYou
                                      ? Icons.auto_awesome_rounded
                                      : Icons.check_rounded,
                                  size: _useMaterialYou ? 18 : 20,
                                  color: swatchContrast,
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 220),
                                switchInCurve: Curves.easeOutCubic,
                                switchOutCurve: Curves.easeInCubic,
                                transitionBuilder: (child, anim) =>
                                    SlideTransition(
                                  position: Tween<Offset>(
                                    begin: const Offset(0.10, 0),
                                    end: Offset.zero,
                                  ).animate(anim),
                                  child: FadeTransition(
                                      opacity: anim, child: child),
                                ),
                                child: Align(
                                  key: ValueKey<String>(activeLabel),
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    activeLabel,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w800,
                                      color: theme.text,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 12),

                      // Smooth Gliding Animated Color Dots Carousel
                      _AnimatedColorPaletteSlider(
                        accents: ToolerAccent.values,
                        selectedAccent: _accent,
                        isMaterialYouActive: _useMaterialYou,
                        theme: theme,
                        onAccentSelected: _onSelectAccent,
                      ),
                    ],
                  );
                },
              ),
            ),

            const SizedBox(height: 18),

            // 2.5 Home Screen Widgets (4x1 Quick Bar & 1x1 Quick Icon Shortcut)
            _buildSectionCard(
              title: 'Widgets',
              child: BouncyTap(
                onTap: () {
                  SoundService().playClick();
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => WidgetSettingsScreen(theme: theme),
                    ),
                  );
                },
                scaleFraction: 0.97,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: theme.lavenderCard,
                              borderRadius: BorderRadius.circular(13),
                            ),
                            child: Icon(
                              Icons.widgets_rounded,
                              size: 21,
                              color: theme.primary,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Home Screen Widgets',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: theme.text,
                                  ),
                                ),
                                Text(
                                  '4×1 Bar, Weather, Clock, Steps, Tasks & Tally',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11.5,
                                    color: theme.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.arrow_forward_ios_rounded,
                      size: 16,
                      color: theme.textSecondary,
                    ),
                  ],
                ),
              ),
            ),

            if (widget.onOpenCustomizeHome != null) ...[
              const SizedBox(height: 18),
              _buildSectionCard(
                title: 'Home Layout',
                child: BouncyTap(
                  key: const ValueKey('settings_customize_home_btn'),
                  onTap: () {
                    SoundService().playClick();
                    Navigator.of(context).pop();
                    widget.onOpenCustomizeHome?.call();
                  },
                  scaleFraction: 0.97,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: theme.lavenderCard,
                                borderRadius: BorderRadius.circular(13),
                              ),
                              child: Icon(
                                Icons.dashboard_customize_rounded,
                                size: 21,
                                color: theme.primary,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Customize Home Layout',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: theme.text,
                                    ),
                                  ),
                                  Text(
                                    'Pin quick-launch items, hide or reorder tools',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 11.5,
                                      color: theme.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.arrow_forward_ios_rounded,
                        size: 16,
                        color: theme.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            ],

            const SizedBox(height: 18),

            // 3. Audio, Haptics & Notifications
            _buildSectionCard(
              title: 'Feedback & Notifications',
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Icon(Icons.volume_up_outlined,
                                size: 20, color: theme.textSecondary),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Sound Click on Tap',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: theme.text,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch.adaptive(
                        value: _soundOn,
                        activeTrackColor: theme.primary,
                        onChanged: (val) {
                          setState(() {
                            _soundOn = val;
                            SoundService().setSound(val);
                          });
                          SoundService().playClick();
                        },
                      ),
                    ],
                  ),
                  Divider(color: theme.border, height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Icon(Icons.vibration_rounded,
                                size: 20, color: theme.textSecondary),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Haptic Vibration on Tap',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: theme.text,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch.adaptive(
                        value: _hapticsOn,
                        activeTrackColor: theme.primary,
                        onChanged: (val) {
                          setState(() {
                            _hapticsOn = val;
                            SoundService().setHaptics(val);
                          });
                          SoundService().playClick();
                        },
                      ),
                    ],
                  ),
                  Divider(color: theme.border, height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Icon(Icons.notifications_active_outlined,
                                size: 20, color: theme.textSecondary),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Background Notifications',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: theme.text,
                                    ),
                                  ),
                                  Text(
                                    'Timers, Stopwatch, Clock, Tasks, Tally, Weather & Steps',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 11,
                                      color: theme.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch.adaptive(
                        value: _notificationsOn,
                        activeTrackColor: theme.primary,
                        onChanged: _onToggleNotifications,
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 18),

            // 4. Security & Data Shield Card
            _buildSectionCard(
              title: 'Security & Data Shield',
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Icon(Icons.shield_outlined,
                                size: 20, color: theme.primary),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'App Data Tamper Protection',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: theme.text,
                                    ),
                                  ),
                                  Text(
                                    'SHA-256 cryptographic integrity verification',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 11,
                                      color: theme.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch.adaptive(
                        value: _tamperProtection,
                        activeTrackColor: theme.primary,
                        onChanged: _onToggleTamperProtection,
                      ),
                    ],
                  ),
                  Divider(color: theme.border, height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: theme.lavenderCard,
                      borderRadius:
                          BorderRadius.circular(ToolerTokens.radiusControl),
                      border: Border.all(color: theme.border, width: 1),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.verified_user_rounded,
                            size: 18, color: theme.primary),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Play Protect Verified • RSA-2048 Signed • Zero Cloud Leaks • Encrypted App Sandbox',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: theme.text,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(color: theme.border, height: 18),
                  BouncyTap(
                    key: const ValueKey('settings_backup_restore_btn'),
                    onTap: () => _openBackupSheet(initialMode: 'both'),
                    scaleFraction: 0.97,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Icon(Icons.enhanced_encryption_rounded,
                              size: 20, color: theme.primary),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Encrypted Backup & Restore',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: theme.text,
                                  ),
                                ),
                                Text(
                                  'Offline AES-256-GCM (.tooler) + V1 compatible',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11,
                                    color: theme.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.arrow_forward_ios_rounded,
                            size: 15,
                            color: theme.textSecondary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 18),

            // 5. Developer & Feedback Card
            _buildSectionCard(
              title: 'Developer & Support',
              child: Column(
                children: [
                  InkWell(
                    onTap: _showAboutDialog,
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Icon(Icons.person_pin_rounded,
                                    size: 20, color: theme.primary),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'About Developer',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: theme.text,
                                        ),
                                      ),
                                      Text(
                                        'Ayush Harinkhede',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 12,
                                          color: theme.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(Icons.chevron_right_rounded,
                              size: 20, color: theme.textSecondary),
                        ],
                      ),
                    ),
                  ),
                  Divider(color: theme.border, height: 16),
                  InkWell(
                    onTap: _launchSendFeedback,
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Icon(Icons.feedback_outlined,
                                    size: 20, color: theme.primary),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    'Send Feedback',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: theme.text,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(Icons.open_in_new_rounded,
                              size: 18, color: theme.textSecondary),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 18),

            // 5.5 Update App Card (Directly before Legal & Privacy, zero caption)
            _buildUpdateAppCard(theme),

            const SizedBox(height: 18),

            // 6. Legal & Policies Card
            _buildSectionCard(
              title: 'Legal & Privacy',
              child: Column(
                children: [
                  InkWell(
                    onTap: _showTermsDialog,
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Icon(Icons.gavel_outlined,
                                    size: 20, color: theme.textSecondary),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    'Terms & Conditions',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: theme.text,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(Icons.chevron_right_rounded,
                              size: 20, color: theme.textSecondary),
                        ],
                      ),
                    ),
                  ),
                  Divider(color: theme.border, height: 16),
                  InkWell(
                    onTap: _showPrivacyPolicyDialog,
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Icon(Icons.privacy_tip_outlined,
                                    size: 20, color: theme.textSecondary),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    'Privacy Policy',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: theme.text,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(Icons.chevron_right_rounded,
                              size: 20, color: theme.textSecondary),
                        ],
                      ),
                    ),
                  ),
                  Divider(color: theme.border, height: 16),
                  InkWell(
                    key: const ValueKey('settings_export_tooler_btn'),
                    onTap: () => _openBackupSheet(initialMode: 'export'),
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Icon(Icons.file_upload_outlined,
                                    size: 20, color: theme.primary),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    'Export Encrypted Backup (.tooler)',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: theme.text,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(Icons.chevron_right_rounded,
                              size: 20, color: theme.textSecondary),
                        ],
                      ),
                    ),
                  ),
                  Divider(color: theme.border, height: 16),
                  InkWell(
                    key: const ValueKey('settings_import_tooler_btn'),
                    onTap: () => _openBackupSheet(initialMode: 'import'),
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Icon(Icons.file_download_outlined,
                                    size: 20, color: theme.primary),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    'Import / Restore Backup (.tooler)',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: theme.text,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(Icons.chevron_right_rounded,
                              size: 20, color: theme.textSecondary),
                        ],
                      ),
                    ),
                  ),
                  Divider(color: theme.border, height: 16),
                  InkWell(
                    onTap: _confirmClearData,
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                const Icon(Icons.delete_outline_rounded,
                                    size: 20, color: Colors.red),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    'Clear Local Saved Data',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.red,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(Icons.chevron_right_rounded,
                              size: 20, color: Colors.red),
                        ],
                      ),
                    ),
                  ),
                  Divider(color: theme.border, height: 16),
                  InkWell(
                    onTap: _confirmRestartToWelcome,
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Icon(Icons.restart_alt_rounded,
                                    size: 20, color: theme.primary),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    'Restart to Welcome',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: theme.text,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(Icons.chevron_right_rounded,
                              size: 20, color: theme.textSecondary),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            Center(
              child: ToolerLogo(
                height: 30,
                color: theme.text,
                accentColor: theme.primary,
              ),
            ),

            const SizedBox(height: 36),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionCard({required String title, required Widget child}) {
    final theme = _currentTheme;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: theme.border, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              color: theme.text,
            ),
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

/// ---------------------------------------------------------------------------
/// ANIMATED GLIDING COLOR PALETTE CAROUSEL
/// - Scroll-driven curved scale, floating arc lift, and horizontal convergence
/// - Supports smooth touch/mouse slide-to-select & tap-to-glide centering
/// ---------------------------------------------------------------------------
class _AnimatedColorPaletteSlider extends StatefulWidget {
  final List<ToolerAccent> accents;
  final ToolerAccent selectedAccent;
  final bool isMaterialYouActive;
  final StationeryTheme theme;
  final ValueChanged<ToolerAccent> onAccentSelected;

  const _AnimatedColorPaletteSlider({
    required this.accents,
    required this.selectedAccent,
    required this.isMaterialYouActive,
    required this.theme,
    required this.onAccentSelected,
  });

  @override
  State<_AnimatedColorPaletteSlider> createState() =>
      _AnimatedColorPaletteSliderState();
}

class _AnimatedColorPaletteSliderState
    extends State<_AnimatedColorPaletteSlider> {
  late PageController _pageController;
  int? _programmaticTargetPage;

  @override
  void initState() {
    super.initState();
    final initialIdx = widget.accents
        .indexOf(widget.selectedAccent)
        .clamp(0, widget.accents.length - 1);
    _pageController = PageController(
      initialPage: initialIdx,
      viewportFraction: 0.20,
    );
  }

  @override
  void didUpdateWidget(covariant _AnimatedColorPaletteSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedAccent != widget.selectedAccent &&
        _programmaticTargetPage == null &&
        _pageController.hasClients) {
      final target = widget.accents.indexOf(widget.selectedAccent);
      final current = _pageController.page?.round();
      if (target != -1 && current != target) {
        _animateToIndex(target);
      }
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _animateToIndex(int index) async {
    _programmaticTargetPage = index;
    try {
      await _pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      );
    } finally {
      if (mounted && _programmaticTargetPage == index) {
        _programmaticTargetPage = null;
      }
    }
  }

  void _handleDotTap(int index) {
    final accent = widget.accents[index];
    if (SoundService().hapticsEnabled) HapticFeedback.selectionClick();
    widget.onAccentSelected(accent);
    _animateToIndex(index);
  }

  void _handlePageChanged(int index) {
    if (_programmaticTargetPage != null) {
      if (index == _programmaticTargetPage) {
        _programmaticTargetPage = null;
      }
      return;
    }
    final accent = widget.accents[index];
    if (accent != widget.selectedAccent || widget.isMaterialYouActive) {
      if (SoundService().hapticsEnabled) HapticFeedback.selectionClick();
      widget.onAccentSelected(accent);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 76,
          child: ShaderMask(
            shaderCallback: (Rect bounds) {
              return const LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  Colors.transparent,
                  Colors.black,
                  Colors.black,
                  Colors.transparent,
                ],
                stops: [0.0, 0.08, 0.92, 1.0],
              ).createShader(bounds);
            },
            blendMode: BlendMode.dstIn,
            child: ScrollConfiguration(
              behavior: const MaterialScrollBehavior().copyWith(
                dragDevices: {
                  PointerDeviceKind.touch,
                  PointerDeviceKind.mouse,
                  PointerDeviceKind.trackpad,
                },
              ),
              child: PageView.builder(
                key: const ValueKey('color_palette_slider'),
                controller: _pageController,
                physics: const BouncingScrollPhysics(),
                onPageChanged: _handlePageChanged,
                itemCount: widget.accents.length,
                itemBuilder: (context, index) {
                  final accent = widget.accents[index];
                  return AnimatedBuilder(
                    animation: _pageController,
                    builder: (context, _) {
                      double currentPage = widget.accents
                          .indexOf(widget.selectedAccent)
                          .clamp(0, widget.accents.length - 1)
                          .toDouble();
                      if (_pageController.hasClients &&
                          _pageController.position.haveDimensions) {
                        currentPage = _pageController.page ??
                            _pageController.initialPage.toDouble();
                      }

                      final double delta = index - currentPage;
                      final double absDelta = delta.abs();
                      final double focus =
                          (1.0 - (absDelta / 2.3)).clamp(0.0, 1.0);
                      final double smoothFocus =
                          Curves.easeOutCubic.transform(focus);

                      // Smooth scroll-driven scale, floating arc lift & glide drift
                      final double scale = 0.80 + (0.34 * smoothFocus);
                      final double arcOffsetY = -5.5 * smoothFocus;
                      final double glideOffsetX =
                          -delta * (1.0 - smoothFocus) * 3.0;
                      final double opacity = widget.isMaterialYouActive
                          ? (0.45 + 0.27 * smoothFocus)
                          : (0.60 + 0.40 * smoothFocus);

                      final bool isSelected = !widget.isMaterialYouActive &&
                          widget.selectedAccent == accent;
                      final Color dotColor = accent.swatchColor;
                      final Color checkColor = ToolerTokens.onColor(dotColor);
                      final bool isBrightSwatch =
                          dotColor.computeLuminance() > 0.62;

                      return Transform.translate(
                        offset: Offset(glideOffsetX, arcOffsetY),
                        child: Transform.scale(
                          scale: scale,
                          child: Opacity(
                            opacity: opacity.clamp(0.0, 1.0),
                            child: Center(
                              child: BouncyTap(
                                onTap: () => _handleDotTap(index),
                                scaleFraction: 0.86,
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 220),
                                  curve: Curves.easeOutCubic,
                                  padding:
                                      EdgeInsets.all(isSelected ? 3.5 : 2.5),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: isSelected
                                          ? widget.theme.primary
                                          : Colors.transparent,
                                      width: 2.2,
                                    ),
                                  ),
                                  child: Container(
                                    width: 34,
                                    height: 34,
                                    decoration: BoxDecoration(
                                      color: dotColor,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: isBrightSwatch
                                            ? widget.theme.text
                                                .withValues(alpha: 0.28)
                                            : (isSelected
                                                ? (widget.theme.isDark
                                                    ? Colors.white
                                                    : widget.theme.cardBg)
                                                : Colors.white
                                                    .withValues(alpha: 0.50)),
                                        width: isSelected ? 1.8 : 1.1,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: dotColor.withValues(
                                            alpha: isSelected
                                                ? 0.45
                                                : (0.16 + 0.16 * smoothFocus),
                                          ),
                                          blurRadius: isSelected
                                              ? 10
                                              : (3 + 5 * smoothFocus),
                                          offset:
                                              Offset(0, 2 + 1.5 * smoothFocus),
                                        ),
                                      ],
                                    ),
                                    child: AnimatedOpacity(
                                      opacity: isSelected ? 1.0 : 0.0,
                                      duration:
                                          const Duration(milliseconds: 160),
                                      child: AnimatedScale(
                                        scale: isSelected ? 1.0 : 0.4,
                                        duration:
                                            const Duration(milliseconds: 200),
                                        curve: Curves.easeOutBack,
                                        child: Icon(
                                          Icons.check_rounded,
                                          size: 16,
                                          color: checkColor,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ),
        const SizedBox(height: 2),
        Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            width: widget.isMaterialYouActive ? 14 : 26,
            height: 3.5,
            decoration: BoxDecoration(
              color: widget.theme.primary.withValues(
                alpha: widget.isMaterialYouActive ? 0.22 : 0.65,
              ),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
      ],
    );
  }
}
