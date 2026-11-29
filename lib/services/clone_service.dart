import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/clone_models.dart';

class CloneRingtoneOption {
  final String key;
  final String title;
  const CloneRingtoneOption(this.key, this.title);
}

const List<CloneRingtoneOption> kCloneRingtoneOptions = [
  CloneRingtoneOption('system_ringtone', 'Phone Ringtone'),
  CloneRingtoneOption('alarm_chime', 'Crystal Chimes'),
  CloneRingtoneOption('alarm', 'Classic Pulse'),
  CloneRingtoneOption('alarm_zen', 'Zen Bowl'),
  CloneRingtoneOption('alarm_radar', 'Modern Ping'),
];

class CloneReadinessStatus {
  final bool notificationsEnabled;
  final bool canScheduleExactAlarms;
  final bool canUseFullScreenIntent;
  final bool canDrawOverlays;
  final bool hasUsageAccess;
  final bool batteryOptimizationIgnored;
  final bool isRestrictedOverlayLikely;
  final int sdkInt;

  const CloneReadinessStatus({
    required this.notificationsEnabled,
    required this.canScheduleExactAlarms,
    required this.canUseFullScreenIntent,
    required this.canDrawOverlays,
    required this.hasUsageAccess,
    required this.batteryOptimizationIgnored,
    this.isRestrictedOverlayLikely = false,
    required this.sdkInt,
  });

  bool get isFullyOptimized =>
      notificationsEnabled &&
      canScheduleExactAlarms &&
      canUseFullScreenIntent &&
      canDrawOverlays &&
      hasUsageAccess &&
      batteryOptimizationIgnored;
}

class CloneStateSnapshot {
  final List<CloneProfile> profiles;
  final List<CloneScheduledCall> calls;
  final List<CloneScheduledMessage> messages;

  const CloneStateSnapshot({
    required this.profiles,
    required this.calls,
    required this.messages,
  });
}

/// Manages Fake Users (Profiles), Fake Calls & Fake Messages persistence
/// and bridges with the native Android scheduling & situational delivery engines.
class CloneService {
  static final CloneService _instance = CloneService._internal();
  factory CloneService() => _instance;
  CloneService._internal();

  static const MethodChannel _cloneChannel = MethodChannel('com.tooler.tooler/clone');
  static const MethodChannel _soundChannel = MethodChannel('com.tooler.tooler/native_sound');

  static const String _profilesKey = 'tooler_clone_profiles_v1';
  static const String _callsKey = 'tooler_clone_calls_v1';
  static const String _messagesKey = 'tooler_clone_messages_v1';

  Future<CloneStateSnapshot> loadState() async {
    final prefs = await SharedPreferences.getInstance();
    var profiles = _decodeList(prefs.getString(_profilesKey), CloneProfile.fromJson);
    var calls = _decodeList(prefs.getString(_callsKey), CloneScheduledCall.fromJson);
    var messages = _decodeList(prefs.getString(_messagesKey), CloneScheduledMessage.fromJson);

    try {
      final rawUpdates = await _cloneChannel.invokeMethod<List<dynamic>>('consumeUpdates');
      if (rawUpdates != null && rawUpdates.isNotEmpty) {
        bool callsChanged = false;
        bool msgsChanged = false;

        for (final entry in rawUpdates) {
          if (entry is! Map) continue;
          final kind = entry['kind']?.toString() ?? '';
          final id = entry['id']?.toString() ?? '';
          final status = entry['status']?.toString() ?? '';
          final extra = entry['extraText']?.toString() ?? '';
          if (id.isEmpty || status.isEmpty) continue;

          if (kind == 'call') {
            calls = calls.map((c) {
              if (c.id != id) return c;
              callsChanged = true;
              return c.copyWith(
                status: status,
                extraNote: extra.isNotEmpty ? extra : c.extraNote,
              );
            }).toList();
          } else if (kind == 'message') {
            messages = messages.map((m) {
              if (m.id != id) return m;
              msgsChanged = true;
              return m.copyWith(
                status: status,
                replyText: extra.isNotEmpty ? extra : m.replyText,
              );
            }).toList();
          }
        }

        if (callsChanged) {
          await prefs.setString(_callsKey, jsonEncode(calls.map((e) => e.toJson()).toList()));
        }
        if (msgsChanged) {
          await prefs.setString(_messagesKey, jsonEncode(messages.map((e) => e.toJson()).toList()));
        }
      }
    } catch (_) {}

    calls.sort((a, b) => b.scheduledAtMs.compareTo(a.scheduledAtMs));
    messages.sort((a, b) => b.scheduledAtMs.compareTo(a.scheduledAtMs));

    return CloneStateSnapshot(
      profiles: profiles,
      calls: calls,
      messages: messages,
    );
  }

  Future<CloneReadinessStatus?> getReadinessStatus() async {
    try {
      final res = await _cloneChannel.invokeMethod<Map<dynamic, dynamic>>('getCloneReadiness');
      if (res == null) return null;
      return CloneReadinessStatus(
        notificationsEnabled: res['notificationsEnabled'] as bool? ?? true,
        canScheduleExactAlarms: res['canScheduleExactAlarms'] as bool? ?? true,
        canUseFullScreenIntent: res['canUseFullScreenIntent'] as bool? ?? true,
        canDrawOverlays: res['canDrawOverlays'] as bool? ?? true,
        hasUsageAccess: res['hasUsageAccess'] as bool? ?? false,
        batteryOptimizationIgnored: res['batteryOptimizationIgnored'] as bool? ?? false,
        isRestrictedOverlayLikely: res['isRestrictedOverlayLikely'] as bool? ?? false,
        sdkInt: (res['sdkInt'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> requestUsageAccess() async {
    try {
      await _cloneChannel.invokeMethod('requestUsageAccess');
    } catch (_) {}
  }

  Future<void> requestBatteryOptimization() async {
    try {
      await _cloneChannel.invokeMethod('requestBatteryOptimization');
    } catch (_) {}
  }

  Future<void> saveProfiles(List<CloneProfile> profiles) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _profilesKey,
      jsonEncode(profiles.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> saveAndSyncCalls(
    List<CloneScheduledCall> calls, {
    bool? appIsDark,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = calls.map((e) {
      final map = e.toJson();
      if (appIsDark != null) {
        map['appIsDark'] = appIsDark;
      }
      return map;
    }).toList();
    await prefs.setString(
      _callsKey,
      jsonEncode(calls.map((e) => e.toJson()).toList()),
    );
    try {
      await _cloneChannel.invokeMethod('syncCalls', {
        'calls': encoded,
      });
    } catch (_) {}
  }

  Future<void> triggerCallNow(
    CloneScheduledCall call, {
    bool isPreview = false,
    bool appIsDark = false,
  }) async {
    final map = call.toJson();
    map['isPreview'] = isPreview;
    map['appIsDark'] = appIsDark;
    try {
      await _cloneChannel.invokeMethod('triggerCallNow', {'call': map});
    } catch (_) {}
  }

  Future<void> saveAndSyncMessages(
    List<CloneScheduledMessage> messages, {
    bool? appIsDark,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = messages.map((e) {
      final map = e.toJson();
      if (appIsDark != null) {
        map['appIsDark'] = appIsDark;
      }
      return map;
    }).toList();
    await prefs.setString(
      _messagesKey,
      jsonEncode(messages.map((e) => e.toJson()).toList()),
    );
    try {
      await _cloneChannel.invokeMethod('syncMessages', {
        'messages': encoded,
      });
    } catch (_) {}
  }

  Future<void> triggerMessageNow(
    CloneScheduledMessage message, {
    bool isPreview = false,
    bool appIsDark = false,
  }) async {
    final map = message.toJson();
    map['isPreview'] = isPreview;
    map['appIsDark'] = appIsDark;
    try {
      await _cloneChannel.invokeMethod('triggerMessageNow', {
        'message': map,
      });
    } catch (_) {}
  }

  Future<String?> pickImage({required String kind}) async {
    try {
      final res = await _cloneChannel.invokeMethod<Map<dynamic, dynamic>>(
        'pickImage',
        {'kind': kind},
      );
      if (res != null && res['ok'] == true) {
        final path = res['path']?.toString();
        if (path != null && path.isNotEmpty) return path;
      }
    } catch (_) {}
    return null;
  }

  Future<Map<String, String>?> pickCustomRingtone() async {
    try {
      final res = await _soundChannel.invokeMethod<Map<dynamic, dynamic>>('pickDeviceAudio');
      if (res != null && res['path'] != null) {
        return {
          'path': res['path'].toString(),
          'name': res['name']?.toString() ?? 'Custom Audio',
        };
      }
    } catch (_) {}
    return null;
  }

  Future<void> deleteMedia(String path) async {
    if (path.isEmpty) return;
    try {
      await _cloneChannel.invokeMethod('deleteMedia', {'path': path});
    } catch (_) {}
  }

  Future<void> stopFakeCall() async {
    try {
      await _cloneChannel.invokeMethod('stopFakeCall');
    } catch (_) {}
  }

  List<T> _decodeList<T>(
    String? raw,
    T Function(Map<String, dynamic>) builder,
  ) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map>()
          .map((e) => builder(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }
}
