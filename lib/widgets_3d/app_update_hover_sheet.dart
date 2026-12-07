import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../services/app_update_service.dart';
import '../services/sound_service.dart';
import '../theme/stationery_theme.dart';
import 'bouncy_tap.dart';
import 'tooler_svg_icons.dart';

/// ---------------------------------------------------------------------------
/// COMPACT HALF-CIRCLE TOOLER UPDATE HOVER PAGE
/// ---------------------------------------------------------------------------
/// Shared by:
/// 1) Once-daily silent GitHub update check when Tooler opens on HomeScreen
/// 2) Settings -> Update App card
///
/// Always stays strictly compact (< 50% of screen height), rendering only the
/// essential Half-Circle Progress Gauge (center % + SVG), APK Size, Speed,
/// and direct Update / Install action.
/// ---------------------------------------------------------------------------

class AppUpdateHoverModal extends StatefulWidget {
  final StationeryTheme theme;

  const AppUpdateHoverModal({
    super.key,
    required this.theme,
  });

  static bool _isShowing = false;

  static bool get isShowing => _isShowing;

  @visibleForTesting
  static void resetForTest() {
    _isShowing = false;
  }

  static Future<void> show(
    BuildContext context, {
    required StationeryTheme theme,
  }) async {
    if (_isShowing) return;
    _isShowing = true;
    SoundService().playClick();
    HapticFeedback.lightImpact();

    try {
      await showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: 'Dismiss Update Hover',
        barrierColor: Colors.black.withValues(alpha: theme.isDark ? 0.60 : 0.36),
        transitionDuration: const Duration(milliseconds: 300),
        pageBuilder: (ctx, anim, secAnim) {
          return AppUpdateHoverModal(theme: theme);
        },
        transitionBuilder: (ctx, anim, secAnim, child) {
          final slideAnim = Tween<Offset>(
            begin: const Offset(0.0, 0.16),
            end: Offset.zero,
          ).animate(
            CurvedAnimation(
              parent: anim,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            ),
          );
          final scaleAnim = Tween<double>(begin: 0.94, end: 1.0).animate(
            CurvedAnimation(
              parent: anim,
              curve: Curves.easeOutBack,
              reverseCurve: Curves.easeIn,
            ),
          );
          final fadeAnim = CurvedAnimation(
            parent: anim,
            curve: Curves.easeOut,
          );
          return FadeTransition(
            opacity: fadeAnim,
            child: SlideTransition(
              position: slideAnim,
              child: ScaleTransition(
                scale: scaleAnim,
                alignment: Alignment.bottomCenter,
                child: child,
              ),
            ),
          );
        },
      );
    } finally {
      _isShowing = false;
    }
  }

  @override
  State<AppUpdateHoverModal> createState() => _AppUpdateHoverModalState();
}

class _AppUpdateHoverModalState extends State<AppUpdateHoverModal>
    with SingleTickerProviderStateMixin {
  final AppUpdateService _service = AppUpdateService();
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _service.ensureListening();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  ToolerSvgKind _statusSvg(AppUpdateStatus status) {
    switch (status) {
      case AppUpdateStatus.verifying:
      case AppUpdateStatus.replacing:
      case AppUpdateStatus.ready:
      case AppUpdateStatus.installing:
        return ToolerSvgKind.shieldCheck;
      case AppUpdateStatus.needsPermission:
        return ToolerSvgKind.shieldCheck;
      default:
        return ToolerSvgKind.cloudDownload;
    }
  }

  String _stageStatusWord(AppUpdateService service) {
    switch (service.status) {
      case AppUpdateStatus.checking:
        return 'Syncing GitHub';
      case AppUpdateStatus.downloading:
        return 'Downloading';
      case AppUpdateStatus.verifying:
        return 'Verifying';
      case AppUpdateStatus.replacing:
        return 'Preparing';
      case AppUpdateStatus.ready:
        return 'Verified';
      case AppUpdateStatus.installing:
        return 'Installing';
      case AppUpdateStatus.needsPermission:
        return 'Permission';
      case AppUpdateStatus.error:
        return 'Issue';
      case AppUpdateStatus.idle:
        return service.updateAvailable ? 'Update Ready' : 'Synced';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final isDark = theme.isDark;
    final mq = MediaQuery.of(context);
    final double screenHeight = mq.size.height;
    // Strictly under half screen height (< 50%) so it stays ultra compact
    final double maxSheetHeight = (screenHeight * 0.45).clamp(298.0, 396.0);

    return Align(
      alignment: Alignment.bottomCenter,
      child: Material(
        color: Colors.transparent,
        child: Padding(
          padding: EdgeInsets.fromLTRB(14, 12, 14, mq.padding.bottom + 14),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 420,
              maxHeight: maxSheetHeight,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                child: AnimatedBuilder(
                  animation: Listenable.merge([_service, _pulseCtrl]),
                  builder: (context, _) {
                    final status = _service.status;
                    final bool isBusy = _service.isBusy;
                    final bool isReadyToInstall =
                        status == AppUpdateStatus.ready ||
                            status == AppUpdateStatus.installing ||
                            status == AppUpdateStatus.needsPermission;
                    final bool isError = status == AppUpdateStatus.error;

                    final double rawProgress = status == AppUpdateStatus.downloading
                        ? _service.progress.clamp(0.0, 1.0)
                        : (isReadyToInstall ||
                                status == AppUpdateStatus.verifying ||
                                status == AppUpdateStatus.replacing)
                            ? 1.0
                            : (status == AppUpdateStatus.checking
                                ? 0.10 + 0.14 * _pulseCtrl.value
                                : 0.0);

                    final int displayPercent = (rawProgress * 100.0).round().clamp(0, 100);
                    final String sizeValue = _service.formatBytesProgress().isNotEmpty
                        ? _service.formatBytesProgress()
                        : (_service.formatTotalApkSize().isNotEmpty
                            ? _service.formatTotalApkSize()
                            : 'Checking...');
                    final String speedOnly = _service.formatSpeedOnly();
                    final String speedValue = speedOnly.isNotEmpty
                        ? speedOnly
                        : (status == AppUpdateStatus.checking
                            ? 'Connecting'
                            : (status == AppUpdateStatus.verifying ||
                                    status == AppUpdateStatus.replacing
                                ? 'SHA-256'
                                : (isReadyToInstall
                                    ? 'Verified'
                                    : (_service.etaSeconds > 0
                                        ? '~${_service.etaSeconds}s'
                                        : 'Ready'))));

                    final String versionBadge = _service.remoteVersionName.isNotEmpty
                        ? 'v${_service.currentVersionName} → v${_service.remoteVersionName}'
                        : 'v${_service.currentVersionName}';
                    final String sourceTag = _service.commitSha.isNotEmpty
                        ? '#${_service.commitSha}'
                        : (_service.localApkSource.isNotEmpty
                            ? _service.localApkSource
                            : 'GitHub Main');

                    final Color accentColor = isError
                        ? const Color(0xFFE11D48)
                        : (isReadyToInstall
                            ? const Color(0xFF10B981)
                            : theme.primary);

                    return Container(
                      key: const ValueKey<String>('app_update_hover_page'),
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color.lerp(
                              isDark ? const Color(0xFF1A1B24) : theme.cardBg,
                              accentColor,
                              isDark ? 0.10 : 0.05,
                            )!.withValues(alpha: 0.97),
                            (isDark ? const Color(0xFF13141B) : theme.cardBg)
                                .withValues(alpha: 0.98),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(28),
                        border: Border.all(
                          color: accentColor.withValues(alpha: 0.48),
                          width: 1.5,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: accentColor.withValues(alpha: isDark ? 0.22 : 0.14),
                            blurRadius: 24,
                            offset: const Offset(0, 6),
                          ),
                          BoxShadow(
                            color: Colors.black.withValues(alpha: isDark ? 0.55 : 0.22),
                            blurRadius: 28,
                            offset: const Offset(0, 12),
                          ),
                        ],
                      ),
                      child: SingleChildScrollView(
                        physics: const ClampingScrollPhysics(),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Top popup pill handle
                            Center(
                              child: Container(
                                width: 36,
                                height: 3.5,
                                margin: const EdgeInsets.only(bottom: 8),
                                decoration: BoxDecoration(
                                  color: theme.border.withValues(alpha: 0.85),
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),

                            // 1. Header Row: SVG Emblem + Title + Version/Source + Close
                            Row(
                              children: [
                                Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [
                                        accentColor.withValues(alpha: 0.24),
                                        accentColor.withValues(alpha: 0.08),
                                      ],
                                    ),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: accentColor.withValues(alpha: 0.45),
                                      width: 1.1,
                                    ),
                                  ),
                                  alignment: Alignment.center,
                                  child: ToolerSvgIcon(
                                    kind: _statusSvg(status),
                                    size: 18,
                                    color: accentColor,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _service.updateAvailable
                                            ? 'New Update Available'
                                            : 'Tooler App Update',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w800,
                                          color: theme.text,
                                          letterSpacing: -0.2,
                                        ),
                                      ),
                                      const SizedBox(height: 1),
                                      Row(
                                        children: [
                                          Flexible(
                                            child: Text(
                                              versionBadge,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: GoogleFonts.jetBrainsMono(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w700,
                                                color: accentColor,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 1.5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: theme.bg,
                                              borderRadius: BorderRadius.circular(6),
                                              border: Border.all(
                                                color: theme.border.withValues(alpha: 0.8),
                                              ),
                                            ),
                                            child: Text(
                                              sourceTag,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: GoogleFonts.jetBrainsMono(
                                                fontSize: 9,
                                                fontWeight: FontWeight.w700,
                                                color: theme.textSecondary,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                BouncyTap(
                                  key: const ValueKey<String>('update_hover_close_btn'),
                                  onTap: () => Navigator.of(context).maybePop(),
                                  scaleFraction: 0.88,
                                  child: Container(
                                    width: 30,
                                    height: 30,
                                    decoration: BoxDecoration(
                                      color: theme.bg,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: theme.border.withValues(alpha: 0.85),
                                      ),
                                    ),
                                    alignment: Alignment.center,
                                    child: Icon(
                                      Icons.close_rounded,
                                      size: 16,
                                      color: theme.textSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ),

                            const SizedBox(height: 6),

                            // 2. Half-Circle Progress Bar with Centered Percentage & Stage Label
                            Center(
                              child: TweenAnimationBuilder<double>(
                                tween: Tween<double>(begin: 0.0, end: rawProgress),
                                duration: const Duration(milliseconds: 220),
                                curve: Curves.easeOutCubic,
                                builder: (context, animProg, _) {
                                  return SizedBox(
                                    key: const ValueKey<String>(
                                        'update_half_circle_progress'),
                                    width: 184,
                                    height: 92,
                                    child: Stack(
                                      alignment: Alignment.bottomCenter,
                                      children: [
                                        CustomPaint(
                                          size: const Size(184, 92),
                                          painter: _HalfCircleUpdatePainter(
                                            progress: animProg,
                                            accentColor: accentColor,
                                            trackColor: theme.border.withValues(
                                                alpha: isDark ? 0.45 : 0.65),
                                            pulse: _pulseCtrl.value,
                                            isIndeterminate:
                                                status == AppUpdateStatus.checking,
                                          ),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.only(bottom: 3),
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                '$displayPercent%',
                                                style: GoogleFonts.jetBrainsMono(
                                                  fontSize: 26,
                                                  fontWeight: FontWeight.w900,
                                                  color: accentColor,
                                                  height: 1.0,
                                                  letterSpacing: -0.6,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                _stageStatusWord(_service),
                                                style: GoogleFonts.plusJakartaSans(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: theme.textSecondary,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ),

                            const SizedBox(height: 6),

                            // 3. Compact Live Pipeline Strip (shown strictly inside Hover Page)
                            _buildStagePipelineBar(theme, status, accentColor),

                            const SizedBox(height: 8),

                            // 4. Compact Speed & Size Row (Real GitHub & Files Size + Live Speed)
                            Row(
                              children: [
                                Expanded(
                                  child: _buildSvgMetricChip(
                                    theme,
                                    svgKind: ToolerSvgKind.packageBox,
                                    label: 'Size',
                                    value: sizeValue,
                                    accent: accentColor,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _buildSvgMetricChip(
                                    theme,
                                    svgKind: ToolerSvgKind.speedMeter,
                                    label: 'Speed',
                                    value: speedValue,
                                    accent: accentColor,
                                  ),
                                ),
                              ],
                            ),

                            if (isError && _service.message.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                _service.message,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFFE11D48),
                                ),
                              ),
                            ],

                            const SizedBox(height: 9),

                            // 5. Primary Direct Action Row
                            _buildBottomActions(
                              context,
                              theme,
                              status: status,
                              isBusy: isBusy,
                              isReadyToInstall: isReadyToInstall,
                              isError: isError,
                              accentColor: accentColor,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStagePipelineBar(
    StationeryTheme theme,
    AppUpdateStatus status,
    Color accentColor,
  ) {
    final int activeStep;
    switch (status) {
      case AppUpdateStatus.checking:
        activeStep = 0;
        break;
      case AppUpdateStatus.downloading:
        activeStep = 1;
        break;
      case AppUpdateStatus.verifying:
      case AppUpdateStatus.replacing:
        activeStep = 2;
        break;
      case AppUpdateStatus.ready:
      case AppUpdateStatus.installing:
      case AppUpdateStatus.needsPermission:
        activeStep = 3;
        break;
      case AppUpdateStatus.idle:
      case AppUpdateStatus.error:
        activeStep = -1;
        break;
    }

    const stages = ['Sync', 'Download', 'Verify', 'Install'];
    return Row(
      children: List.generate(stages.length * 2 - 1, (idx) {
        if (idx.isOdd) {
          final int leftStep = idx ~/ 2;
          final bool activeLine = activeStep > leftStep;
          return Expanded(
            child: Container(
              height: 2,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(2),
                color: activeLine
                    ? const Color(0xFF10B981)
                    : theme.border.withValues(alpha: 0.65),
              ),
            ),
          );
        }
        final int step = idx ~/ 2;
        final bool done = activeStep > step;
        final bool current = activeStep == step;
        final Color fg = done
            ? const Color(0xFF10B981)
            : (current ? accentColor : theme.textSecondary);
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: (done || current)
                ? fg.withValues(alpha: 0.14)
                : theme.bg.withValues(alpha: 0.7),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: (done || current)
                  ? fg.withValues(alpha: 0.55)
                  : theme.border.withValues(alpha: 0.65),
              width: 0.9,
            ),
          ),
          child: Text(
            stages[step],
            style: GoogleFonts.plusJakartaSans(
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        );
      }),
    );
  }

  Widget _buildSvgMetricChip(
    StationeryTheme theme, {
    required ToolerSvgKind svgKind,
    required String label,
    required String value,
    required Color accent,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: theme.bg,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: theme.border.withValues(alpha: 0.78),
          width: 1.0,
        ),
      ),
      child: Row(
        children: [
          ToolerSvgIcon(
            kind: svgKind,
            size: 16,
            color: accent,
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: theme.textSecondary,
                  ),
                ),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: theme.text,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomActions(
    BuildContext context,
    StationeryTheme theme, {
    required AppUpdateStatus status,
    required bool isBusy,
    required bool isReadyToInstall,
    required bool isError,
    required Color accentColor,
  }) {
    if (isBusy) {
      return SizedBox(
        height: 44,
        child: BouncyTap(
          key: const ValueKey<String>('update_cancel_btn'),
          onTap: (status == AppUpdateStatus.checking ||
                  status == AppUpdateStatus.downloading)
              ? () {
                  SoundService().playClick();
                  _service.cancelUpdate();
                }
              : null,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: theme.bg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: theme.border, width: 1.2),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ToolerSvgIcon(
                    kind: _statusSvg(status),
                    size: 16,
                    color: accentColor,
                  ),
                  const SizedBox(width: 7),
                  Text(
                    (status == AppUpdateStatus.checking ||
                            status == AppUpdateStatus.downloading)
                        ? 'Cancel Download'
                        : 'Verifying Package...',
                    maxLines: 1,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: theme.text,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    if (isReadyToInstall) {
      return Row(
        children: [
          Expanded(
            flex: 3,
            child: BouncyTap(
              key: const ValueKey<String>('update_install_btn'),
              onTap: () {
                SoundService().playSpecialClick();
                if (status == AppUpdateStatus.needsPermission) {
                  _service.openInstallPermissionSettings();
                } else {
                  _service.launchPendingInstall();
                }
              },
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF059669), Color(0xFF10B981)],
                  ),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF10B981).withValues(alpha: 0.28),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const ToolerSvgIcon(
                        kind: ToolerSvgKind.shieldCheck,
                        size: 17,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 7),
                      Text(
                        status == AppUpdateStatus.needsPermission
                            ? 'Allow & Install'
                            : 'Install Update',
                        maxLines: 1,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          BouncyTap(
            onTap: () {
              SoundService().playClick();
              _service.startUpdate();
            },
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: theme.bg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: theme.border),
              ),
              alignment: Alignment.center,
              child: Icon(Icons.refresh_rounded, size: 19, color: theme.text),
            ),
          ),
        ],
      );
    }

    return Row(
      children: [
        Expanded(
          flex: 2,
          child: BouncyTap(
            onTap: () {
              SoundService().playClick();
              Navigator.of(context).maybePop();
            },
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: theme.bg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: theme.border, width: 1.2),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'Later',
                  maxLines: 1,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: theme.textSecondary,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 5,
          child: BouncyTap(
            key: const ValueKey<String>('update_download_now_btn'),
            onTap: () {
              SoundService().playSpecialClick();
              HapticFeedback.mediumImpact();
              _service.startUpdate();
            },
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    accentColor,
                    Color.lerp(accentColor, Colors.white, 0.16)!,
                  ],
                ),
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(
                    color: accentColor.withValues(alpha: 0.30),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const ToolerSvgIcon(
                      kind: ToolerSvgKind.cloudDownload,
                      size: 17,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 7),
                    Text(
                      isError ? 'Retry Update' : 'Download & Update',
                      maxLines: 1,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Precision 180-degree semi-circle download arc painter with glowing tip & ticks.
class _HalfCircleUpdatePainter extends CustomPainter {
  final double progress;
  final Color accentColor;
  final Color trackColor;
  final double pulse;
  final bool isIndeterminate;

  const _HalfCircleUpdatePainter({
    required this.progress,
    required this.accentColor,
    required this.trackColor,
    required this.pulse,
    this.isIndeterminate = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const double strokeW = 11.5;
    final double radius = math.min(size.width * 0.44, size.height - 14.0);
    final Offset center = Offset(size.width * 0.5, size.height - 8.0);
    final Rect arcRect = Rect.fromCircle(center: center, radius: radius);

    const double startAngle = math.pi;
    const double totalSweep = math.pi;
    final double clamped = progress.clamp(0.0, 1.0);

    // Subtle semi-circle inner ticks
    const int tickCount = 16;
    for (int i = 0; i <= tickCount; i++) {
      final double frac = i / tickCount;
      final double ang = startAngle + totalSweep * frac;
      final bool isLit = clamped > 0.01 ? frac <= clamped : i == 0;
      final bool isMajor = i % 4 == 0;
      final double innerR = radius - (isMajor ? 14.5 : 12.0);
      final double outerR = radius - 8.5;

      final Paint tickPaint = Paint()
        ..color = isLit
            ? accentColor.withValues(alpha: isMajor ? 0.78 : 0.42)
            : trackColor.withValues(alpha: isMajor ? 0.55 : 0.28)
        ..strokeWidth = isMajor ? 2.0 : 1.2
        ..strokeCap = StrokeCap.round;

      canvas.drawLine(
        Offset(center.dx + innerR * math.cos(ang),
            center.dy + innerR * math.sin(ang)),
        Offset(center.dx + outerR * math.cos(ang),
            center.dy + outerR * math.sin(ang)),
        tickPaint,
      );
    }

    // Background semi-circle track
    final Paint trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(arcRect, startAngle, totalSweep, false, trackPaint);

    // Active progress semi-circle arc + glow + tip orb
    if (clamped > 0.005 || isIndeterminate) {
      final double activeStart =
          isIndeterminate ? startAngle + pulse * math.pi * 0.65 : startAngle;
      final double activeSweep = isIndeterminate
          ? math.pi * 0.28
          : math.max(totalSweep * clamped, 0.05);

      final Paint glowPaint = Paint()
        ..color = accentColor.withValues(alpha: 0.22 + 0.10 * pulse)
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW + 6.0
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
      canvas.drawArc(arcRect, activeStart, activeSweep, false, glowPaint);

      final Paint fillPaint = Paint()
        ..shader = SweepGradient(
          startAngle: startAngle,
          endAngle: startAngle + totalSweep,
          colors: [
            accentColor.withValues(alpha: 0.78),
            accentColor,
          ],
        ).createShader(arcRect)
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(arcRect, activeStart, activeSweep, false, fillPaint);

      final double tipAngle = activeStart + activeSweep;
      final Offset tipCenter = Offset(
        center.dx + radius * math.cos(tipAngle),
        center.dy + radius * math.sin(tipAngle),
      );
      canvas.drawCircle(
        tipCenter,
        5.5,
        Paint()..color = accentColor.withValues(alpha: 0.28),
      );
      canvas.drawCircle(
        tipCenter,
        3.2,
        Paint()..color = Colors.white,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HalfCircleUpdatePainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.accentColor != accentColor ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.pulse != pulse ||
      oldDelegate.isIndeterminate != isIndeterminate;
}
