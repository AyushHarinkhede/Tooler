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
    unawaited(_service.loadAutoDownloadWifiPreference());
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
        final bool isUpToDate = status == AppUpdateStatus.idle &&
            !_service.isCheckingRemote &&
            _service.hasCheckedRemote &&
            !_service.updateAvailable;
        final bool isUncheckedIdle = status == AppUpdateStatus.idle &&
            !_service.isCheckingRemote &&
            !_service.hasCheckedRemote &&
            !_service.updateAvailable;

        final double rawProgress = status == AppUpdateStatus.downloading
            ? _service.progress.clamp(0.0, 1.0)
            : (isReadyToInstall ||
                    isUpToDate ||
                    status == AppUpdateStatus.verifying ||
                    status == AppUpdateStatus.replacing)
                ? 1.0
                : (status == AppUpdateStatus.checking ||
                        _service.isCheckingRemote)
                    ? (0.14 + 0.16 * _pulseCtrl.value)
                    : 0.0;

        final int displayPercent = (rawProgress * 100.0).round().clamp(0, 100);
        final String versionLabel = 'v${_service.displayVersionName}';
        final String bytesProgress = _service.formatBytesProgress();
        final String totalApkSize = _service.formatTotalApkSize();
        final bool showingVersionFallback = bytesProgress.isEmpty &&
            totalApkSize.isEmpty &&
            !_service.isCheckingRemote &&
            (isUpToDate || isUncheckedIdle);
        final String sizeLabel = showingVersionFallback ? 'Installed' : 'APK Size';
        final String sizeValue = bytesProgress.isNotEmpty
            ? bytesProgress
            : (totalApkSize.isNotEmpty
                ? totalApkSize
                : (_service.isCheckingRemote
                    ? 'Checking...'
                    : (isUpToDate || isUncheckedIdle ? versionLabel : 'Ready')));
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
                        : (isUpToDate
                            ? 'Current'
                            : (isUncheckedIdle
                                ? '—'
                                : (_service.etaSeconds > 0
                                    ? '~${_service.etaSeconds}s'
                                    : 'Ready'))))));

        final Color accentColor = isError
            ? const Color(0xFFE11D48)
            : (isReadyToInstall || isUpToDate
                ? const Color(0xFF10B981)
                : theme.primary);

        final Color startArcColor = isError
            ? const Color(0xFFFDA4AF)
            : (isReadyToInstall || isUpToDate
                ? const Color(0xFF34D399)
                : theme.primary.withValues(alpha: 0.85));

        final Color resolvedTrackColor =
            ToolerTokens.contrastRatio(theme.border, theme.bg) < 1.35
                ? Color.lerp(
                    theme.border,
                    theme.textSecondary,
                    isDark ? 0.35 : 0.25,
                  )!
                    .withValues(alpha: isDark ? 0.58 : 0.65)
                : theme.border.withValues(alpha: isDark ? 0.52 : 0.65);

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
                      trackColor: resolvedTrackColor,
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
                            if (isUpToDate)
                              const Icon(
                                Icons.check_circle_rounded,
                                size: 42,
                                color: Color(0xFF10B981),
                              )
                            else if (isUncheckedIdle)
                              Icon(
                                Icons.sync_rounded,
                                size: 38,
                                color: accentColor,
                              )
                            else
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
                            const SizedBox(height: 6),
                            Text(
                              _stageStatusWord(_service),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: isUpToDate
                                    ? const Color(0xFF10B981)
                                    : theme.textSecondary,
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
                                  'v${_service.displayVersionName} → v${_service.remoteVersionName}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.jetBrainsMono(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: accentColor,
                                  ),
                                ),
                              ),
                            ] else ...[
                              const SizedBox(height: 5),
                              Container(
                                key: const ValueKey<String>(
                                    'update_gauge_installed_version'),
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
                                  'v${_service.displayVersionName} (${_service.displayVersionCode})',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.jetBrainsMono(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: theme.textSecondary,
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

              const SizedBox(height: 10),

              // 2. APK Size & Live Speed Row
              Row(
                children: [
                  Expanded(
                    child: _buildSvgMetricChip(
                      theme,
                      svgKind: ToolerSvgKind.packageBox,
                      label: sizeLabel,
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
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _service.message,
                        maxLines: 5,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFFE11D48),
                        ),
                      ),
                      if (_service.isSignatureMismatch &&
                          _service.lastSavedFilesLocation.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          'Saved: ${_service.lastSavedFilesLocation}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: theme.text,
                          ),
                        ),
                      ],
                    ],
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
                isUpToDate: isUpToDate,
                isUncheckedIdle: isUncheckedIdle,
                accentColor: accentColor,
              ),

              if ((_service.releaseNotes.isNotEmpty ||
                      _service.publishedRelativeLabel.isNotEmpty) &&
                  status == AppUpdateStatus.idle) ...[
                const SizedBox(height: 14),
                if (_service.remoteVersionName.isNotEmpty)
                  Text(
                    "What's new in v${_service.remoteVersionName}",
                    style: GoogleFonts.plusJakartaSans(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      color: theme.text,
                    ),
                  ),
                if (_service.publishedRelativeLabel.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Row(
                    key: const ValueKey<String>('update_published_line'),
                    children: [
                      Icon(
                        Icons.schedule_rounded,
                        size: 13.5,
                        color: theme.textSecondary,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          'Published ${_service.publishedRelativeLabel}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: theme.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                if (_service.releaseNotes.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    _service.releaseNotes,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      height: 1.4,
                      color: theme.textSecondary,
                    ),
                  ),
                ],
              ],

              const SizedBox(height: 12),

              // 4. Auto-download over Wi-Fi toggle (VANIE-style footer card)
              _buildWifiAutoDownloadCard(theme),
            ],
          ),
        );
      },
    );
  }

  Widget _buildWifiAutoDownloadCard(StationeryTheme theme) {
    final bool enabled = _service.autoDownloadWifiOnly;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const ValueKey<String>('update_wifi_auto_toggle_card'),
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          SoundService().playClick();
          if (SoundService().hapticsEnabled) {
            HapticFeedback.selectionClick();
          }
          unawaited(_service.setAutoDownloadWifiOnly(!enabled));
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
          decoration: BoxDecoration(
            color: theme.cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: theme.border,
              width: 1.1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: enabled
                      ? theme.primary.withValues(alpha: 0.14)
                      : theme.bg.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.wifi_rounded,
                  size: 18,
                  color: enabled ? theme.primary : theme.textSecondary,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Auto-download over Wi-Fi',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: theme.text,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      'Saves mobile data',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: theme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Switch(
                key: const ValueKey<String>('update_wifi_auto_toggle'),
                value: enabled,
                activeThumbColor: ToolerTokens.onColor(theme.primary),
                activeTrackColor: theme.primary,
                inactiveThumbColor: theme.textSecondary,
                inactiveTrackColor: theme.border.withValues(alpha: 0.65),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onChanged: (value) {
                  SoundService().playClick();
                  if (SoundService().hapticsEnabled) {
                    HapticFeedback.selectionClick();
                  }
                  unawaited(_service.setAutoDownloadWifiOnly(value));
                },
              ),
            ],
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
    required bool isUpToDate,
    required bool isUncheckedIdle,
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
                      ToolerSvgIcon(
                        kind: ToolerSvgKind.shieldCheck,
                        size: 17,
                        color: ToolerTokens.onColor(const Color(0xFF10B981)),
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
                          color: ToolerTokens.onColor(const Color(0xFF10B981)),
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

    final bool shouldCheckInstead = isUpToDate || isUncheckedIdle;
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
                  shouldCheckInstead ? 'Done' : 'Later',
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
        const SizedBox(width: 10),
        Expanded(
          flex: 5,
          child: BouncyTap(
            key: const ValueKey<String>('update_download_now_btn'),
            onTap: () {
              SoundService().playSpecialClick();
              if (SoundService().hapticsEnabled) {
                HapticFeedback.mediumImpact();
              }
              if (shouldCheckInstead) {
                unawaited(_service.checkForUpdate(fetchRemote: true));
              } else {
                _service.startUpdate();
              }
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
                    if (shouldCheckInstead)
                      Icon(
                        Icons.refresh_rounded,
                        size: 18,
                        color: ToolerTokens.onColor(accentColor),
                      )
                    else
                      ToolerSvgIcon(
                        kind: ToolerSvgKind.cloudDownload,
                        size: 17,
                        color: ToolerTokens.onColor(accentColor),
                      ),
                    const SizedBox(width: 7),
                    Text(
                      shouldCheckInstead
                          ? (isUpToDate ? 'Check Again' : 'Check for Update')
                          : (isError ? 'Retry Update' : 'Download & Update'),
                      maxLines: 1,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: ToolerTokens.onColor(accentColor),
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
