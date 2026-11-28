import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/stationery_theme.dart';
import '../widgets_3d/bouncy_tap.dart';

class AlertPermissionStatus {
  final bool canScheduleExactAlarms;
  final bool canUseFullScreenIntent;
  final bool canDrawOverlays;
  final bool notificationsEnabled;
  final bool batteryOptimizationIgnored;
  final int sdkInt;

  const AlertPermissionStatus({
    required this.canScheduleExactAlarms,
    required this.canUseFullScreenIntent,
    required this.canDrawOverlays,
    required this.notificationsEnabled,
    required this.batteryOptimizationIgnored,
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
/// permission (Display over other apps / Full-screen / Exact alarm) is needed
/// for automatic popup over the unlocked Home Screen or Lock Screen after RAM kill.
class AlertLockHomeReadinessCard extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final s = status;
    if (s == null || !s.needsAction) return const SizedBox.shrink();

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
      title = 'Allow Home Screen Popup';
      subtitle = 'Enable Display over other apps to pop up over Home Screen';
      buttonLabel = 'ENABLE';
      action = NativeAlertService().requestOverlayPermission;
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
          const Icon(Icons.phonelink_ring_rounded, size: 18, color: color),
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
              onRefresh();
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
        ],
      ),
    );
  }
}
