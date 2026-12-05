import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../services/app_update_service.dart';
import '../services/sound_service.dart';
import '../theme/stationery_theme.dart';
import 'bouncy_tap.dart';
import 'tooler_hover_sheet.dart';
import 'tooler_svg_icons.dart';

/// ---------------------------------------------------------------------------
/// TOOLER UNIFIED UPDATE HOVER PAGE
/// ---------------------------------------------------------------------------
/// Matches every other Tooler section pop-up hover page ([ToolerHoverSheet]),
/// with zero glow effects. All version comparisons, APK byte sizes, commit
/// metadata, Files sync actions, half-circle progress gauge, and install controls
/// live exclusively inside this Hover Page (never cluttering Settings home).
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
              subtitle: 'GitHub & Files Sync',
              tag: 'Updater',
              theme: theme,
              sheetAnimation: animation,
              enableDockGlow: false,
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
  String? _filesNotice;
  bool _filesNoticeError = false;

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
        if (service.localUpgradeReady) return 'Files Ready';
        return service.updateAvailable ? 'Update Ready' : 'Synced';
    }
  }

  Future<void> _handleSaveToFiles() async {
    SoundService().playClick();
    final savedLoc = await _service.saveApkToFiles();
    if (!mounted) return;
    setState(() {
      if (savedLoc != null && savedLoc.isNotEmpty) {
        _filesNotice = 'Saved to $savedLoc — visible in Android Files';
        _filesNoticeError = false;
      } else {
        _filesNotice = _service.message.isNotEmpty
            ? _service.message
            : 'Could not save APK to Downloads';
        _filesNoticeError = true;
      }
    });
  }

  Future<void> _handleSyncFilesAndGitHub() async {
    SoundService().playClick();
    await _service.checkForUpdate();
    if (!mounted) return;
    setState(() {
      _filesNotice = null;
      _filesNoticeError = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final isDark = theme.isDark;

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
                : (status == AppUpdateStatus.checking
                    ? 0.12 + 0.14 * _pulseCtrl.value
                    : 0.0);

        final int displayPercent = (rawProgress * 100.0).round().clamp(0, 100);
        final String sizeValue = _service.formatBytesProgress().isNotEmpty
            ? _service.formatBytesProgress()
            : (_service.formatTotalApkSize().isNotEmpty
                ? _service.formatTotalApkSize()
                : (_service.isCheckingRemote ? 'Syncing...' : 'Tap Sync'));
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
                            : (_service.isCheckingRemote ? 'Checking' : 'Ready')))));

        final String versionBadge = _service.remoteVersionName.isNotEmpty
            ? 'v${_service.currentVersionName} → v${_service.remoteVersionName}'
            : 'Installed v${_service.currentVersionName}';
        final String sourceTag = _service.commitSha.isNotEmpty
            ? '#${_service.commitSha}'
            : (_service.localApkSource.isNotEmpty
                ? _service.localApkSource
                : 'GitHub Main');

        final Color accentColor = isError
            ? const Color(0xFFE11D48)
            : (isReadyToInstall || _service.localUpgradeReady
                ? const Color(0xFF10B981)
                : theme.primary);

        final String headerTitle;
        if (isReadyToInstall) {
          headerTitle = 'Verified Package Ready';
        } else if (_service.localUpgradeReady) {
          headerTitle = 'Files APK Ready to Install';
        } else if (_service.updateAvailable) {
          headerTitle = 'New Update Available';
        } else if (_service.hasCheckedRemote) {
          headerTitle = 'Tooler is Up to Date';
        } else {
          headerTitle = 'Tooler App Update';
        }

        final String filesSummaryText = _filesNotice ??
            (_service.lastSavedFilesLocation.isNotEmpty
                ? 'Saved in ${_service.lastSavedFilesLocation}'
                : (_service.localApkSource.isNotEmpty
                    ? _service.localApkSource
                    : 'Save verified APK directly into Downloads'));

        return SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Clean Version & Source Card (zero glow)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: theme.cardBg,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: theme.border, width: 1.2),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: theme.bg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: theme.border),
                      ),
                      alignment: Alignment.center,
                      child: ToolerSvgIcon(
                        kind: _statusSvg(status),
                        size: 20,
                        color: accentColor,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            headerTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: theme.text,
                              letterSpacing: -0.2,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                versionBadge,
                                style: GoogleFonts.jetBrainsMono(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: accentColor,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: theme.bg,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: theme.border),
                                ),
                                child: Text(
                                  sourceTag,
                                  style: GoogleFonts.jetBrainsMono(
                                    fontSize: 9.5,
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
                    const SizedBox(width: 8),
                    BouncyTap(
                      key: const ValueKey<String>('update_sync_btn'),
                      onTap: (isBusy || _service.isCheckingRemote)
                          ? null
                          : _handleSyncFilesAndGitHub,
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: theme.bg,
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: theme.border),
                        ),
                        alignment: Alignment.center,
                        child: _service.isCheckingRemote
                            ? SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: accentColor,
                                ),
                              )
                            : Icon(
                                Icons.sync_rounded,
                                size: 18,
                                color: theme.primary,
                              ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 14),

              // 2. Crisp Glow-Free Half-Circle Progress Gauge Card
              Container(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                decoration: BoxDecoration(
                  color: theme.cardBg,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: theme.border, width: 1.2),
                ),
                child: Column(
                  children: [
                    TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: 0.0, end: rawProgress),
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      builder: (context, animProg, _) {
                        return SizedBox(
                          key: const ValueKey<String>(
                              'update_half_circle_progress'),
                          width: 204,
                          height: 104,
                          child: Stack(
                            alignment: Alignment.bottomCenter,
                            children: [
                              CustomPaint(
                                size: const Size(204, 104),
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
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      '$displayPercent%',
                                      style: GoogleFonts.jetBrainsMono(
                                        fontSize: 28,
                                        fontWeight: FontWeight.w900,
                                        color: accentColor,
                                        height: 1.0,
                                        letterSpacing: -0.6,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      _stageStatusWord(_service),
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 11,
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
                    const SizedBox(height: 12),
                    _buildStagePipelineBar(theme, status, accentColor),
                  ],
                ),
              ),

              const SizedBox(height: 12),

              // 3. APK Size & Live Speed Row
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

              const SizedBox(height: 12),

              // 4. Local APK File Sync & Downloads Export Card (fixes Android Files visibility)
              Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: theme.cardBg,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: theme.border, width: 1.2),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: theme.bg,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: theme.border),
                          ),
                          child: Icon(
                            Icons.folder_open_rounded,
                            size: 18,
                            color: _filesNoticeError
                                ? const Color(0xFFE11D48)
                                : accentColor,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'App File in Downloads',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: theme.text,
                                ),
                              ),
                              Text(
                                filesSummaryText,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.jetBrainsMono(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: _filesNoticeError
                                      ? const Color(0xFFE11D48)
                                      : theme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: BouncyTap(
                            key: const ValueKey<String>('save_apk_to_files_btn'),
                            onTap: (_service.isSavingToFiles || isBusy)
                                ? null
                                : _handleSaveToFiles,
                            child: Container(
                              height: 40,
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              decoration: BoxDecoration(
                                color: theme.bg,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: theme.border),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    _service.isSavingToFiles
                                        ? Icons.hourglass_top_rounded
                                        : Icons.save_alt_rounded,
                                    size: 16,
                                    color: theme.primary,
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      _service.isSavingToFiles
                                          ? 'Saving...'
                                          : 'Save APK to Files',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: theme.text,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (_service.localUpgradeReady) ...[
                          const SizedBox(width: 8),
                          Expanded(
                            child: BouncyTap(
                              key: const ValueKey<String>(
                                  'install_from_files_btn'),
                              onTap: isBusy
                                  ? null
                                  : () {
                                      SoundService().playSpecialClick();
                                      _service.syncAndInstallFromFiles();
                                    },
                              child: Container(
                                height: 40,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 10),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF10B981),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const Icon(
                                      Icons.install_mobile_rounded,
                                      size: 16,
                                      color: Colors.white,
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        'Install from Files',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),

              if ((isError || _service.message.isNotEmpty) &&
                  _service.status != AppUpdateStatus.idle) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: theme.cardBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isError
                          ? const Color(0xFFE11D48).withValues(alpha: 0.45)
                          : theme.border,
                    ),
                  ),
                  child: Text(
                    _service.message,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: isError
                          ? const Color(0xFFE11D48)
                          : theme.textSecondary,
                    ),
                  ),
                ),
              ],

              const SizedBox(height: 14),

              // 5. Primary Direct Action Row (zero glow)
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
        activeStep = _service.localUpgradeReady ? 3 : -1;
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
                : theme.bg,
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
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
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
}

/// Clean 180-degree semi-circle download arc painter with crisp ticks (zero glow).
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

    // Crisp solid progress semi-circle arc + tip indicator (zero blur glow)
    if (clamped > 0.005 || isIndeterminate) {
      final double activeStart =
          isIndeterminate ? startAngle + pulse * math.pi * 0.65 : startAngle;
      final double activeSweep = isIndeterminate
          ? math.pi * 0.28
          : math.max(totalSweep * clamped, 0.05);

      final Paint fillPaint = Paint()
        ..color = accentColor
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
        3.6,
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
