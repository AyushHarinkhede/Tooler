import 'dart:async';
import 'dart:math' as math;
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
import '../services/floating_calc_service.dart';
import '../widgets_3d/animated_color_palette_slider.dart';
import '../widgets_3d/donate_support_sheet.dart';
import '../widgets_3d/tooler_hover_sheet.dart';
import '../widgets_3d/tooler_logo.dart';
import '../widgets_3d/bouncy_tap.dart';
import '../widgets_3d/tooler_character.dart';
import '../widgets_3d/tooler_svg_icons.dart';
import '../widgets_3d/app_update_hover_sheet.dart';
import '../widgets_3d/backup_restore_sheet.dart';
import '../widgets_3d/smooth_radial_gauge.dart';
import 'widget_settings_screen.dart';

class _RestartHoverSheet extends StatefulWidget {
  final StationeryTheme theme;

  const _RestartHoverSheet({required this.theme});

  @override
  State<_RestartHoverSheet> createState() => _RestartHoverSheetState();
}

class _RestartHoverSheetState extends State<_RestartHoverSheet> {
  static const _holdDuration = Duration(seconds: 5);
  Timer? _holdTimer;
  DateTime? _holdStarted;
  double _progress = 0;
  bool _isHolding = false;
  bool _ready = false;

  void _startHold(PointerDownEvent event) {
    if (_ready || _holdTimer != null) return;
    HapticFeedback.lightImpact();
    _holdStarted = DateTime.now();
    if (mounted) setState(() => _isHolding = true);
    _holdTimer = Timer.periodic(const Duration(milliseconds: 33), (timer) {
      final elapsed = DateTime.now().difference(_holdStarted!);
      final progress = (elapsed.inMilliseconds / _holdDuration.inMilliseconds)
          .clamp(0.0, 1.0);
      if (!mounted) return;
      setState(() {
        _progress = progress;
        if (progress >= 1) {
          _ready = true;
          _isHolding = false;
          HapticFeedback.heavyImpact();
          SoundService().playSpecialClick();
        }
      });
      if (_ready) timer.cancel();
    });
  }

  void _endHold(PointerEvent event) {
    _holdTimer?.cancel();
    _holdTimer = null;
    _holdStarted = null;
    if (!_ready && mounted) {
      setState(() {
        _isHolding = false;
        _progress = 0;
      });
    }
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    const danger = Color(0xFFDC2626);
    final remainingSec =
        ((1.0 - _progress) * _holdDuration.inSeconds).ceil().clamp(0, 5);

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        MediaQuery.paddingOf(context).bottom + 24,
      ),
      children: [
        Center(
          child: Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: danger.withValues(alpha: theme.isDark ? 0.18 : 0.11),
              shape: BoxShape.circle,
              border: Border.all(
                color: danger.withValues(alpha: 0.40),
                width: 1.5,
              ),
            ),
            child: const Icon(
              Icons.warning_amber_rounded,
              size: 34,
              color: danger,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: danger.withValues(alpha: theme.isDark ? 0.12 : 0.06),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: danger.withValues(alpha: 0.28)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.info_outline_rounded, size: 18, color: danger),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Setup will restart from the Welcome screen.',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: danger,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Press and hold the gauge below for 5 seconds to unlock Restart. Your saved tools, notes, and data stay safe.',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12.5,
                        height: 1.4,
                        color: theme.textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Builder(
          builder: (context) {
            final double availableWidth =
                math.max(240.0, MediaQuery.sizeOf(context).width - 40.0);
            final double gaugeSize = math.min(238.0, availableWidth - 28.0);
            final double compactGaugeHeight = gaugeSize * 0.82;
            final Color accentColor =
                _ready ? const Color(0xFF10B981) : danger;
            final Color startArcColor =
                _ready ? const Color(0xFF34D399) : const Color(0xFFF87171);
            final Color resolvedTrackColor =
                ToolerTokens.contrastRatio(theme.border, theme.bg) < 1.35
                    ? Color.lerp(
                        theme.border,
                        theme.textSecondary,
                        theme.isDark ? 0.35 : 0.25,
                      )!
                        .withValues(alpha: theme.isDark ? 0.58 : 0.65)
                    : theme.border.withValues(alpha: theme.isDark ? 0.52 : 0.65);

            return Center(
              child: Listener(
                key: const ValueKey('restart_hold_target'),
                behavior: HitTestBehavior.opaque,
                onPointerDown: _startHold,
                onPointerUp: _endHold,
                onPointerCancel: _endHold,
                child: SizedBox(
                  height: compactGaugeHeight,
                  child: OverflowBox(
                    maxHeight: gaugeSize,
                    minHeight: gaugeSize,
                    alignment: Alignment.topCenter,
                    child: SmoothRadialGauge(
                      key: const ValueKey('restart_half_circle_gauge'),
                      size: gaugeSize,
                      progress: _progress,
                      gaugeColor: accentColor,
                      primaryColor: startArcColor,
                      trackColor: resolvedTrackColor,
                      endBenchmarkColor: const Color(0xFF10B981),
                      strokeWidth: 13.0,
                      smoothDamping: true,
                      enableAutoPeakHold: true,
                      showRestingPointer: true,
                      risingSpeed: 20.0,
                      fallingSpeed: 8.0,
                      center: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_ready)
                              const Icon(
                                Icons.check_circle_rounded,
                                size: 42,
                                color: Color(0xFF10B981),
                              )
                            else
                              Text(
                                '${remainingSec}s',
                                style: GoogleFonts.jetBrainsMono(
                                  fontSize: 36,
                                  fontWeight: FontWeight.w900,
                                  height: 1.0,
                                  letterSpacing: -0.8,
                                  color: _isHolding || _progress > 0
                                      ? danger
                                      : theme.text,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            const SizedBox(height: 5),
                            Text(
                              _ready
                                  ? 'Ready'
                                  : (_isHolding ? 'Keep holding' : 'Hold 5 sec'),
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: _ready
                                    ? const Color(0xFF10B981)
                                    : (_isHolding
                                        ? danger
                                        : theme.textSecondary),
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
          },
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.of(context).pop(false),
                style: OutlinedButton.styleFrom(
                  foregroundColor: theme.textSecondary,
                  side: BorderSide(color: theme.border, width: 1.2),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: Text(
                  'Cancel',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                key: const ValueKey('restart_confirm_btn'),
                onPressed:
                    _ready ? () => Navigator.of(context).pop(true) : null,
                style: FilledButton.styleFrom(
                  backgroundColor: danger,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: theme.border,
                  disabledForegroundColor: theme.textSecondary,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: Text(
                  'Restart',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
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
  final void Function(BuildContext context, StationeryTheme theme)?
      onOpenHomeLayout;

  const SettingsScreen({
    super.key,
    required this.theme,
    required this.onThemeChanged,
    this.onRestartToWelcome,
    this.onOpenCustomizeHome,
    this.onOpenHomeLayout,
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

  Future<void> _launchExternalLink(Uri uri, String label) async {
    SoundService().playSpecialClick();
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not open $label.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not open $label.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Widget _buildDevSocialButton({
    required Key key,
    required ToolerSvgKind iconKind,
    required String tooltip,
    required StationeryTheme theme,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: BouncyTap(
        key: key,
        onTap: onTap,
        scaleFraction: 0.88,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: theme.lavenderCard,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: theme.primary.withValues(alpha: 0.30),
              width: 1.15,
            ),
          ),
          alignment: Alignment.center,
          child: ToolerSvgIcon(
            kind: iconKind,
            size: 20,
            color: theme.primary,
          ),
        ),
      ),
    );
  }

  void _showAboutDialog() {
    SoundService().playSpecialClick();
    final theme = _currentTheme;
    ToolerHoverSheet.show<void>(
      context: context,
      title: 'About Developer',
      subtitle: '',
      tag: 'Info',
      theme: theme,
      child: Builder(
        builder: (sheetCtx) {
          return ListView(
            physics: const BouncingScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              22,
              14,
              22,
              MediaQuery.paddingOf(sheetCtx).bottom + 28,
            ),
            children: [
              Center(
                child: ToolerCharacter.designing(
                  theme: theme,
                  width: 148,
                  height: 112,
                  animate: true,
                ),
              ),
              const SizedBox(height: 12),
              Center(
                child: ToolerLogo(
                  height: 42,
                  color: theme.text,
                  accentColor: theme.primary,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'A clean, aesthetic, minimal multi-utility application offering precision calculators, unit converters, geometric sizers, live compass sensors, and productivity tools with zero clutter.',
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13.5,
                  height: 1.5,
                  color: theme.textSecondary,
                ),
              ),
              const SizedBox(height: 18),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                  color: theme.lavenderCard,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: theme.border, width: 1.1),
                ),
                child: Column(
                  children: [
                    Text(
                      'Created by',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: theme.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Ayush Harinkhede',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: theme.text,
                        letterSpacing: -0.25,
                      ),
                    ),
                    const SizedBox(height: 5),
                    ListenableBuilder(
                      listenable: _updateService,
                      builder: (context, _) => Text(
                        '${_updateService.displayVersionLabel} • Tooler Master Edition',
                        key: const ValueKey('about_dev_version_text'),
                        style: GoogleFonts.robotoMono(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: theme.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Row(
                key: const ValueKey('about_dev_social_row'),
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _buildDevSocialButton(
                    key: const ValueKey('about_dev_mail_btn'),
                    iconKind: ToolerSvgKind.brandMail,
                    tooltip: 'Email',
                    theme: theme,
                    onTap: () => _launchExternalLink(
                      Uri(
                        scheme: 'mailto',
                        path: 'ayushharinkhere2005@gmail.com',
                      ),
                      'email client',
                    ),
                  ),
                  const SizedBox(width: 12),
                  _buildDevSocialButton(
                    key: const ValueKey('about_dev_github_btn'),
                    iconKind: ToolerSvgKind.brandGithub,
                    tooltip: 'GitHub',
                    theme: theme,
                    onTap: () => _launchExternalLink(
                      Uri.parse('https://github.com/AyushHarinkhede'),
                      'GitHub',
                    ),
                  ),
                  const SizedBox(width: 12),
                  _buildDevSocialButton(
                    key: const ValueKey('about_dev_linkedin_btn'),
                    iconKind: ToolerSvgKind.brandLinkedin,
                    tooltip: 'LinkedIn',
                    theme: theme,
                    onTap: () => _launchExternalLink(
                      Uri.parse(
                        'https://www.linkedin.com/in/ayush-harinkhede-2280992b2?utm_source=share_via&utm_content=profile&utm_medium=member_android',
                      ),
                      'LinkedIn',
                    ),
                  ),
                  const SizedBox(width: 12),
                  _buildDevSocialButton(
                    key: const ValueKey('about_dev_instagram_btn'),
                    iconKind: ToolerSvgKind.brandInstagram,
                    tooltip: 'Instagram',
                    theme: theme,
                    onTap: () => _launchExternalLink(
                      Uri.parse(
                        'https://www.instagram.com/ayush.harinkhede_?gwpx=ZWUxNXM0MGd3ZmNu',
                      ),
                      'Instagram',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              BouncyTap(
                key: const ValueKey('about_dev_donate_btn'),
                onTap: () => DonateSupportSheet.show(sheetCtx, theme: theme),
                scaleFraction: 0.97,
                child: Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
                  decoration: BoxDecoration(
                    color: theme.primary,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                        color: theme.primary.withValues(alpha: 0.28),
                        blurRadius: 14,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.favorite_rounded,
                        size: 20,
                        color: ToolerTokens.onColor(theme.primary),
                      ),
                      const SizedBox(width: 9),
                      Text(
                        'Donate',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: ToolerTokens.onColor(theme.primary),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _openUpdateHoverPage() {
    AppUpdateHoverModal.show(context, theme: _currentTheme);
  }

  Widget _buildUpdateAppCard(StationeryTheme theme) {
    return _buildSectionCard(
      title: 'Update App',
      trailing: ListenableBuilder(
        listenable: _updateService,
        builder: (context, _) => Container(
          key: const ValueKey('settings_update_version_badge'),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: theme.lavenderCard,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: theme.border, width: 1),
          ),
          child: Text(
            'v${_updateService.displayVersionName}',
            style: GoogleFonts.jetBrainsMono(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: theme.primary,
            ),
          ),
        ),
      ),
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
    final theme = _currentTheme;
    final confirmed = await ToolerHoverSheet.show<bool>(
      context: context,
      title: 'Restart',
      subtitle: '',
      tag: 'Setup',
      theme: theme,
      child: _RestartHoverSheet(theme: theme),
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
                          child: Text(
                            'Dark Mode',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: theme.text,
                            ),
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
                      AnimatedColorPaletteSlider(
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
                            child: Text(
                              'Home Screen Widgets',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: theme.text,
                              ),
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

            if (widget.onOpenHomeLayout != null ||
                widget.onOpenCustomizeHome != null) ...[
              const SizedBox(height: 18),
              _buildSectionCard(
                title: 'Home Layout',
                child: BouncyTap(
                  key: const ValueKey('settings_customize_home_btn'),
                  onTap: () {
                    SoundService().playClick();
                    if (widget.onOpenHomeLayout != null) {
                      widget.onOpenHomeLayout!(context, _currentTheme);
                    } else {
                      Navigator.of(context).pop();
                      widget.onOpenCustomizeHome?.call();
                    }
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
                              child: Text(
                                'Customize Home Layout',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: theme.text,
                                ),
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

            // 2.6 Floating Window Permission Guide
            _buildSectionCard(
              title: 'Floating Window',
              child: BouncyTap(
                key: const ValueKey('settings_setup_floating_window_btn'),
                onTap: () async {
                  SoundService().playClick();
                  await FloatingCalcService().openOverlayPermissionGuide();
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
                              Icons.picture_in_picture_alt_rounded,
                              size: 21,
                              color: theme.primary,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Setup floating window',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: theme.text,
                              ),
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

            const SizedBox(height: 18),

            // 3. Audio, Haptics & Notifications
            _buildSectionCard(
              title: 'Sounds & Alerts',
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
                              child: Text(
                                'Background Notifications',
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
                              child: Text(
                                'App Data Tamper Protection',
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
                            'RSA-2048 Signed • Zero Cloud Leaks • Encrypted App Sandbox',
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
                            child: Text(
                              'Data Protection & Backup',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: theme.text,
                              ),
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
                    key: const ValueKey('settings_about_developer_btn'),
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
                                  child: Text(
                                    'About Developer',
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
                                const Icon(Icons.restart_alt_rounded,
                                    size: 20, color: Colors.red),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    'Restart',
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

            const SizedBox(height: 8),

            Center(
              child: ListenableBuilder(
                listenable: _updateService,
                builder: (context, _) => Text(
                  'Version ${_updateService.displayVersionName} (Build ${_updateService.displayVersionCode})',
                  key: const ValueKey('settings_footer_version_text'),
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: theme.textSecondary,
                  ),
                ),
              ),
            ),

            const SizedBox(height: 36),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionCard({
    required String title,
    Widget? trailing,
    required Widget child,
  }) {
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
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                    color: theme.text,
                  ),
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 8),
                trailing,
              ],
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

