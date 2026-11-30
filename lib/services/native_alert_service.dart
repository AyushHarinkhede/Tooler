import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/stationery_theme.dart';
import '../widgets_3d/bouncy_tap.dart';

class AlertPermissionStatus {
  final bool canScheduleExactAlarms;
  final bool canUseFullScreenIntent;
  final bool canDrawOverlays;
  final bool notificationsEnabled;
  final bool batteryOptimizationIgnored;
  final bool isRestrictedOverlayLikely;
  final int sdkInt;

  const AlertPermissionStatus({
    required this.canScheduleExactAlarms,
    required this.canUseFullScreenIntent,
    required this.canDrawOverlays,
    required this.notificationsEnabled,
    required this.batteryOptimizationIgnored,
    this.isRestrictedOverlayLikely = false,
    required this.sdkInt,
  });

  bool get needsAction =>
      !canScheduleExactAlarms || !canUseFullScreenIntent || !canDrawOverlays;
}

class NativeAlertSyncState {
  final List<String> dismissedOnceIds;
  final bool timerActive;
  final int timerTargetMs;
  final String timerLabel;

  const NativeAlertSyncState({
    required this.dismissedOnceIds,
    required this.timerActive,
    required this.timerTargetMs,
    required this.timerLabel,
  });
}

/// Bridges Flutter AlarmScreen & TimerScreen with the native Android
/// AlarmManager.setAlarmClock + ForegroundService + Lock/Home Screen Overlay engine.
class NativeAlertService {
  static final NativeAlertService _instance = NativeAlertService._internal();
  factory NativeAlertService() => _instance;
  NativeAlertService._internal();

  static const MethodChannel _channel = MethodChannel('com.tooler.tooler/alerts');

  Future<void> syncAlarms(List<Map<String, dynamic>> alarms) async {
    try {
      await _channel.invokeMethod('syncAlarms', {'alarms': alarms});
    } catch (_) {}
  }

  Future<void> scheduleTimer({
    required int targetEpochMs,
    required String label,
    bool sound = true,
    bool vibrate = true,
  }) async {
    try {
      await _channel.invokeMethod('scheduleTimer', {
        'targetEpochMs': targetEpochMs,
        'label': label,
        'sound': sound,
        'vibrate': vibrate,
      });
    } catch (_) {}
  }

  Future<void> cancelTimer() async {
    try {
      await _channel.invokeMethod('cancelTimer');
    } catch (_) {}
  }

  Future<void> scheduleSnooze({
    required String id,
    required String label,
    int snoozeMinutes = 5,
    bool sound = true,
    bool vibrate = true,
    String soundKey = 'alarm',
    String? customSoundPath,
    String mission = 'math',
    int mathDifficulty = 1,
    int shakeTarget = 20,
    bool isRepeat = false,
  }) async {
    try {
      await _channel.invokeMethod('scheduleSnooze', {
        'id': id,
        'label': label,
        'snoozeMinutes': snoozeMinutes,
        'sound': sound,
        'vibrate': vibrate,
        'soundKey': soundKey,
        'customSoundPath': customSoundPath ?? '',
        'mission': mission,
        'mathDifficulty': mathDifficulty,
        'shakeTarget': shakeTarget,
        'isRepeat': isRepeat,
      });
    } catch (_) {}
  }

  Future<void> stopRinging() async {
    try {
      await _channel.invokeMethod('stopRinging');
    } catch (_) {}
  }

  Future<NativeAlertSyncState?> consumePendingMutations() async {
    try {
      final res = await _channel
          .invokeMethod<Map<dynamic, dynamic>>('consumePendingMutations');
      if (res == null) return null;
      final dismissed = (res['dismissedOnceIds'] as List?)
              ?.map((e) => e.toString())
              .where((s) => s.isNotEmpty)
              .toList() ??
          const [];
      return NativeAlertSyncState(
        dismissedOnceIds: dismissed,
        timerActive: res['timerActive'] as bool? ?? false,
        timerTargetMs: (res['timerTargetMs'] as num?)?.toInt() ?? 0,
        timerLabel: res['timerLabel']?.toString() ?? '',
      );
    } catch (_) {
      return null;
    }
  }

  Future<AlertPermissionStatus?> getAlertPermissionsStatus() async {
    try {
      final res = await _channel
          .invokeMethod<Map<dynamic, dynamic>>('getAlertPermissionsStatus');
      if (res == null) return null;
      return AlertPermissionStatus(
        canScheduleExactAlarms: res['canScheduleExactAlarms'] as bool? ?? true,
        canUseFullScreenIntent: res['canUseFullScreenIntent'] as bool? ?? true,
        canDrawOverlays: res['canDrawOverlays'] as bool? ?? true,
        notificationsEnabled: res['notificationsEnabled'] as bool? ?? true,
        batteryOptimizationIgnored:
            res['batteryOptimizationIgnored'] as bool? ?? true,
        isRestrictedOverlayLikely:
            res['isRestrictedOverlayLikely'] as bool? ?? false,
        sdkInt: (res['sdkInt'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> requestOverlayPermission() async {
    try {
      await _channel.invokeMethod('requestOverlayPermission');
    } catch (_) {}
  }

  Future<void> openAppInfoSettings() async {
    try {
      await _channel.invokeMethod('openAppInfoSettings');
    } catch (_) {}
  }

  Future<void> requestFullScreenIntentPermission() async {
    try {
      await _channel.invokeMethod('requestFullScreenIntentPermission');
    } catch (_) {}
  }

  Future<void> requestExactAlarmPermission() async {
    try {
      await _channel.invokeMethod('requestExactAlarmPermission');
    } catch (_) {}
  }
}

/// Shared compact banner shown in AlarmScreen & TimerScreen when an Android OS
/// permission (Exact alarm / Lock Screen / optional Display over other apps)
/// is needed, including a guided Android 13-15 Restricted Settings unlock flow.
class AlertLockHomeReadinessCard extends StatefulWidget {
  final AlertPermissionStatus? status;
  final StationeryTheme theme;
  final VoidCallback onRefresh;

  const AlertLockHomeReadinessCard({
    super.key,
    required this.status,
    required this.theme,
    required this.onRefresh,
  });

  @override
  State<AlertLockHomeReadinessCard> createState() =>
      _AlertLockHomeReadinessCardState();
}

class _AlertLockHomeReadinessCardState
    extends State<AlertLockHomeReadinessCard> {
  static const String _prefHideOverlayPrompt = 'tooler_hide_overlay_prompt';
  bool _hideOptionalOverlay = false;
  bool _prefsLoaded = false;

  @override
  void initState() {
    super.initState();
    _loadPref();
  }

  Future<void> _loadPref() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final hidden = prefs.getBool(_prefHideOverlayPrompt) ?? false;
      if (mounted) {
        setState(() {
          _hideOptionalOverlay = hidden;
          _prefsLoaded = true;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _prefsLoaded = true);
    }
  }

  Future<void> _dismissOptionalOverlayBanner() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefHideOverlayPrompt, true);
    } catch (_) {}
    if (mounted) {
      setState(() => _hideOptionalOverlay = true);
    }
  }

  Future<void> _showOverlayRestrictedUnlockSheet() async {
    if (!mounted) return;
    final theme = widget.theme;
    const accent = Color(0xFFF59E0B);

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: theme.cardBg,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          14,
          20,
          24 + MediaQuery.of(ctx).padding.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: theme.border,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    alignment: Alignment.center,
                    child: const _OverlayUnlockSvgIcon(
                      size: 22,
                      color: accent,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'UNLOCK DISPLAY OVER OTHER APPS',
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: accent,
                          ),
                        ),
                        Text(
                          'Fix "App was denied access"',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            color: theme.text,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    icon: Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: theme.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: const Color(0xFF10B981).withValues(alpha: 0.35),
                  ),
                ),
                child: Text(
                  'Alarms, Timers, Loud Ringtone, Lock Screen Wake & Home Widgets already work without this toggle.\n'
                  'Only grant Display over other apps if you also want alerts to auto-pop over other open apps.',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.8,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                    color: theme.text,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.bg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: theme.border),
                ),
                child: Text(
                  'Android 13-15 protects Display over other apps on APK-installed apps:\n'
                  '1. Tap Step 1 below once (if Android shows "App was denied access", tap Close & return — this makes the hidden App Info unlock appear).\n'
                  '2. Tap Step 2 -> tap top-right 3-dot menu (⋮) -> Allow restricted settings -> verify PIN/fingerprint.\n'
                  '3. Tap Step 3 to turn Display over other apps ON.',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    height: 1.45,
                    fontWeight: FontWeight.w600,
                    color: theme.text,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              BouncyTap(
                key: const ValueKey('overlay_unlock_step1_btn'),
                onTap: () async {
                  await NativeAlertService().requestOverlayPermission();
                  widget.onRefresh();
                },
                child: Container(
                  height: 44,
                  decoration: BoxDecoration(
                    color: theme.lavenderBubble,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: theme.border),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '1. TRIGGER DISPLAY OVER OTHER APPS',
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 10.8,
                      fontWeight: FontWeight.w800,
                      color: theme.text,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              BouncyTap(
                key: const ValueKey('overlay_unlock_step2_btn'),
                onTap: () async {
                  await NativeAlertService().openAppInfoSettings();
                },
                child: Container(
                  height: 46,
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '2. OPEN TOOLER APP INFO (⋮ -> ALLOW)',
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              BouncyTap(
                key: const ValueKey('overlay_unlock_step3_btn'),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  await NativeAlertService().requestOverlayPermission();
                  widget.onRefresh();
                },
                child: Container(
                  height: 44,
                  decoration: BoxDecoration(
                    color: theme.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: theme.primary.withValues(alpha: 0.45),
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '3. ENABLE DISPLAY OVER OTHER APPS',
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 10.8,
                      fontWeight: FontWeight.w800,
                      color: theme.primary,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  _dismissOptionalOverlayBanner();
                },
                child: Text(
                  'Not needed right now (Hide banner)',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: theme.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.status;
    if (s == null || !s.needsAction) return const SizedBox.shrink();

    final bool onlyOverlayMissing =
        s.canScheduleExactAlarms && s.canUseFullScreenIntent && !s.canDrawOverlays;

    if (onlyOverlayMissing && _prefsLoaded && _hideOptionalOverlay) {
      return const SizedBox.shrink();
    }

    final theme = widget.theme;
    final String title;
    final String subtitle;
    final String buttonLabel;
    final Future<void> Function() action;

    if (!s.canScheduleExactAlarms) {
      title = 'Allow Exact Alarms';
      subtitle = 'Required so alarms & timers fire on time after RAM kill';
      buttonLabel = 'ALLOW';
      action = NativeAlertService().requestExactAlarmPermission;
    } else if (!s.canUseFullScreenIntent) {
      title = 'Allow Lock-Screen Full Screen';
      subtitle = 'Required to wake and show alerts over your Lock Screen';
      buttonLabel = 'ENABLE';
      action = NativeAlertService().requestFullScreenIntentPermission;
    } else {
      final bool likelyRestricted =
          s.isRestrictedOverlayLikely || s.sdkInt >= 33;
      title = 'Home-App Popup (Optional)';
      subtitle = likelyRestricted
          ? 'Alarms & Lock Screen work already. Restricted on Android 13+?'
          : 'Enable Display over other apps to pop up over Home Screen';
      buttonLabel = likelyRestricted ? 'UNLOCK ⋮' : 'ENABLE';
      action = likelyRestricted
          ? _showOverlayRestrictedUnlockSheet
          : NativeAlertService().requestOverlayPermission;
    }

    const color = Color(0xFFF59E0B);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          const _OverlayUnlockSvgIcon(size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: theme.text,
                  ),
                ),
                Text(
                  subtitle,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    color: theme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          BouncyTap(
            onTap: () async {
              await action();
              widget.onRefresh();
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Text(
                buttonLabel,
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
          ),
          if (onlyOverlayMissing) ...[
            const SizedBox(width: 4),
            GestureDetector(
              key: const ValueKey('overlay_banner_dismiss_btn'),
              onTap: _dismissOptionalOverlayBanner,
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Icon(
                  Icons.close_rounded,
                  size: 15,
                  color: theme.textSecondary,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _OverlayUnlockSvgIcon extends StatelessWidget {
  final double size;
  final Color color;
  const _OverlayUnlockSvgIcon({required this.size, required this.color});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(size, size),
      painter: _OverlayUnlockSvgPainter(color: color),
    );
  }
}

class _OverlayUnlockSvgPainter extends CustomPainter {
  final Color color;
  const _OverlayUnlockSvgPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final back = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        size.width * 0.14,
        size.height * 0.16,
        size.width * 0.56,
        size.height * 0.52,
      ),
      const Radius.circular(3.0),
    );
    canvas.drawRRect(back, p);

    final frontFill = Paint()
      ..color = color.withValues(alpha: 0.22)
      ..style = PaintingStyle.fill;
    final front = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        size.width * 0.34,
        size.height * 0.36,
        size.width * 0.52,
        size.height * 0.48,
      ),
      const Radius.circular(3.0),
    );
    canvas.drawRRect(front, frontFill);
    canvas.drawRRect(front, p);
  }

  @override
  bool shouldRepaint(covariant _OverlayUnlockSvgPainter oldDelegate) =>
      oldDelegate.color != color;
}
