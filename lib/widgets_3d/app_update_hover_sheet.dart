import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../services/app_update_service.dart';
import '../services/sound_service.dart';
import '../theme/stationery_theme.dart';
import 'bouncy_tap.dart';
import 'smooth_radial_gauge.dart';
import 'tooler_hover_sheet.dart';
import 'tooler_svg_icons.dart';

/// ---------------------------------------------------------------------------
/// TOOLER COMPACT HALF-SCREEN UPDATE HOVER PAGE
/// ---------------------------------------------------------------------------
/// Clean half-screen hover sheet displaying an independent unboxed
/// [SmoothRadialGauge] with opening/closing damping animation, compact pipeline
/// status chips, APK Size / Speed metrics, and direct Download & Install actions.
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
      await Navigator.push<void>(
        context,
        PageRouteBuilder<void>(
          opaque: false,
          barrierDismissible: true,
          barrierColor: Colors.transparent,
          transitionDuration: const Duration(milliseconds: 440),
          reverseTransitionDuration: const Duration(milliseconds: 280),
          pageBuilder: (ctx, animation, secondaryAnimation) {
            return ToolerHoverSheet(
              title: 'Update App',
              subtitle: 'Package Updater',
              tag: 'Updater',
              theme: theme,
              sheetAnimation: animation,
              enableDockGlow: false,
              maxHoverHeightFraction: 0.56,
              child: AppUpdateHoverModal(theme: theme),
            );
          },
          transitionsBuilder: (ctx, animation, secondaryAnimation, page) => page,
        ),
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          !_service.isBusy &&
          !_service.isCheckingRemote &&
          !_service.hasCheckedRemote) {
        unawaited(_service.checkForUpdate());
      }
    });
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
      case AppUpdateStatus.needsPermission:
        return ToolerSvgKind.shieldCheck;
      default:
        return ToolerSvgKind.cloudDownload;
    }
  }

  String _stageStatusWord(AppUpdateService service) {
    switch (service.status) {
      case AppUpdateStatus.checking:
        return 'Checking';
      case AppUpdateStatus.downloading:
        return 'Downloading';
      case AppUpdateStatus.verifying:
        return 'Verifying';
      case AppUpdateStatus.replacing:
        return 'Replacing File';
      case AppUpdateStatus.ready:
        return 'Verified';
      case AppUpdateStatus.installing:
        return 'Installing';
      case AppUpdateStatus.needsPermission:
        return 'Permission';
      case AppUpdateStatus.error:
        return 'Retry Needed';
      case AppUpdateStatus.idle:
        if (service.isCheckingRemote) return 'Checking';
        if (!service.hasCheckedRemote && !service.updateAvailable) {
          return 'Not checked';
        }
        return service.updateAvailable ? 'Update Ready' : 'Up to Date';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final isDark = theme.isDark;
    final bottomInset = MediaQuery.of(context).padding.bottom;

    return AnimatedBuilder(
      key: const ValueKey<String>('app_update_hover_page'),
      animation: Listenable.merge([_service, _pulseCtrl]),
      builder: (context, _) {
        final status = _service.status;
        final bool isBusy = _service.isBusy;
        final bool isReadyToInstall = status == AppUpdateStatus.ready ||
            status == AppUpdateStatus.installing ||
            status == AppUpdateStatus.needsPermission;
        final bool isError = status == AppUpdateStatus.error;

        final double rawProgress = status == AppUpdateStatus.downloading
            ? _service.progress.clamp(0.0, 1.0)
            : (isReadyToInstall ||
                    status == AppUpdateStatus.verifying ||
                    status == AppUpdateStatus.replacing)
                ? 1.0
                : (status == AppUpdateStatus.checking ||
                        _service.isCheckingRemote)
                    ? (0.14 + 0.16 * _pulseCtrl.value)
                    : 0.0;

        final int displayPercent = (rawProgress * 100.0).round().clamp(0, 100);
        final String sizeValue = _service.formatBytesProgress().isNotEmpty
            ? _service.formatBytesProgress()
            : (_service.formatTotalApkSize().isNotEmpty
                ? _service.formatTotalApkSize()
                : (_service.isCheckingRemote ? 'Checking...' : 'Ready'));
        final String speedOnly = _service.formatSpeedOnly();
        final String speedValue = speedOnly.isNotEmpty
            ? speedOnly
            : (status == AppUpdateStatus.checking || _service.isCheckingRemote
                ? 'Syncing'
                : (status == AppUpdateStatus.verifying ||
                        status == AppUpdateStatus.replacing
                    ? 'SHA-256'
                    : (isReadyToInstall
                        ? 'Verified'
                        : (_service.etaSeconds > 0
                            ? '~${_service.etaSeconds}s'
                            : 'Ready'))));

        final Color accentColor = isError
            ? const Color(0xFFE11D48)
            : (isReadyToInstall
                ? const Color(0xFF10B981)
                : theme.primary);

        final Color startArcColor = isError
            ? const Color(0xFFFDA4AF)
            : (isReadyToInstall
                ? const Color(0xFF34D399)
                : theme.primary.withValues(alpha: 0.85));

        final double availableWidth =
            math.max(260.0, MediaQuery.of(context).size.width - 32.0);
        final double gaugeSize = math.min(242.0, availableWidth - 28.0);
        // Trim only the dead empty space beneath the 260-degree arc tips
        // without clipping the resting/tip orbs.
        final double compactGaugeHeight = gaugeSize * 0.82;

        return SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            6,
            16,
            bottomInset > 0 ? bottomInset + 10 : 16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Independent Unboxed Half-Circle Progress Gauge (No BG / No Border)
              Center(
                child: SizedBox(
                  height: compactGaugeHeight,
                  child: OverflowBox(
                    maxHeight: gaugeSize,
                    minHeight: gaugeSize,
                    alignment: Alignment.topCenter,
                    child: SmoothRadialGauge(
                      key: const ValueKey<String>('update_half_circle_progress'),
                      size: gaugeSize,
                      progress: rawProgress,
                      gaugeColor: accentColor,
                      primaryColor: startArcColor,
                      trackColor: theme.border.withValues(
                        alpha: isDark ? 0.45 : 0.65,
                      ),
                      endBenchmarkColor: const Color(0xFF10B981),
                      strokeWidth: 13.0,
                      smoothDamping: true,
                      enableAutoPeakHold: true,
                      showRestingPointer: true,
                      risingSpeed: 14.0,
                      fallingSpeed: 6.2,
                      center: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '$displayPercent%',
                              style: GoogleFonts.jetBrainsMono(
                                fontSize: 36,
                                fontWeight: FontWeight.w900,
                                color: accentColor,
                                height: 1.0,
                                letterSpacing: -0.8,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              _stageStatusWord(_service),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: theme.textSecondary,
                              ),
                            ),
                            if (_service.updateAvailable &&
                                _service.remoteVersionName.isNotEmpty) ...[
                              const SizedBox(height: 5),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: theme.cardBg,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: theme.border),
                                ),
                                child: Text(
                                  'v${_service.currentVersionName} → v${_service.remoteVersionName}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.jetBrainsMono(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: accentColor,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              _buildStagePipelineBar(theme, status, accentColor),

              if (_service.releaseNotes.isNotEmpty &&
                  status == AppUpdateStatus.idle) ...[
                const SizedBox(height: 12),
                Text(
                  "What's new in v${_service.remoteVersionName}",
                  style: GoogleFonts.plusJakartaSans(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    color: theme.text,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _service.releaseNotes,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    height: 1.4,
                    color: theme.textSecondary,
                  ),
                ),
              ],
              const SizedBox(height: 10),

              // 2. APK Size & Live Speed Row
              Row(
                children: [
                  Expanded(
                    child: _buildSvgMetricChip(
                      theme,
                      svgKind: ToolerSvgKind.packageBox,
                      label: 'APK Size',
                      value: sizeValue,
                      accent: accentColor,
                    ),
                  ),
                  const SizedBox(width: 10),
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

              if (_service.lastSavedFilesLocation.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  key: const ValueKey<String>('update_saved_files_pill'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: theme.cardBg,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(
                      color: const Color(0xFF10B981).withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.folder_copy_rounded,
                        size: 14,
                        color: Color(0xFF10B981),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          'Saved: ${_service.lastSavedFilesLocation}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: theme.text,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              if (isError && _service.message.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: theme.cardBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: const Color(0xFFE11D48).withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    _service.message,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFFE11D48),
                    ),
                  ),
                ),
              ],

              const SizedBox(height: 12),

              // 3. Direct Action Row (zero glow)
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
        );
      },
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
              margin: const EdgeInsets.symmetric(horizontal: 4),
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
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: (done || current)
                ? fg.withValues(alpha: 0.12)
                : theme.cardBg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: (done || current) ? fg : theme.border,
              width: 1.0,
            ),
          ),
          child: Text(
            stages[step],
            style: GoogleFonts.plusJakartaSans(
              fontSize: 10,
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
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: theme.border,
          width: 1.1,
        ),
      ),
      child: Row(
        children: [
          ToolerSvgIcon(
            kind: svgKind,
            size: 18,
            color: accent,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: theme.textSecondary,
                  ),
                ),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 12,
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
        height: 46,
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
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: theme.cardBg,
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
                    size: 17,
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
                      fontSize: 13.5,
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
                height: 46,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981),
                  borderRadius: BorderRadius.circular(14),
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
          _buildExportFilesIconBtn(theme),
          const SizedBox(width: 8),
          BouncyTap(
            onTap: () {
              SoundService().playClick();
              _service.startUpdate();
            },
            child: Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: theme.cardBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: theme.border),
              ),
              alignment: Alignment.center,
              child: Icon(Icons.refresh_rounded, size: 20, color: theme.text),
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
            key: const ValueKey<String>('update_hover_close_btn'),
            onTap: () {
              SoundService().playClick();
              Navigator.of(context).maybePop();
            },
            child: Container(
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: theme.cardBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: theme.border, width: 1.2),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'Later',
                  maxLines: 1,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: theme.textSecondary,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        _buildExportFilesIconBtn(theme),
        const SizedBox(width: 8),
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
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: accentColor,
                borderRadius: BorderRadius.circular(14),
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
      ],
    );
  }

  Widget _buildExportFilesIconBtn(StationeryTheme theme) {
    final bool saving = _service.isSavingToFiles;
    final bool hasSaved = _service.lastSavedFilesLocation.isNotEmpty;
    return Tooltip(
      message: 'Export APK to Downloads',
      child: BouncyTap(
        key: const ValueKey<String>('update_export_files_btn'),
        onTap: saving
            ? null
            : () {
                SoundService().playClick();
                _service.saveApkToFiles();
              },
        child: Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            color: theme.cardBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: hasSaved
                  ? const Color(0xFF10B981).withValues(alpha: 0.65)
                  : theme.border,
              width: 1.2,
            ),
          ),
          alignment: Alignment.center,
          child: saving
              ? SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.0,
                    color: theme.primary,
                  ),
                )
              : Icon(
                  hasSaved ? Icons.folder_copy_rounded : Icons.save_alt_rounded,
                  size: 19,
                  color: hasSaved ? const Color(0xFF10B981) : theme.text,
                ),
        ),
      ),
    );
  }
}
