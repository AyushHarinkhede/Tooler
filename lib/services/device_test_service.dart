import 'dart:async';

import 'package:flutter/services.dart';

/// Hardware capabilities probed from the host Android device.
class DeviceCapabilities {
  final int activeRefreshHz;
  final List<int> supportedRefreshHz;
  final String resolution;
  final bool hasFlash;
  final int backCameraCount;
  final int frontCameraCount;
  final bool hasEarpiece;
  final bool hasVibrator;
  final bool hasAmplitudeControl;
  final bool hasFingerprint;
  final bool hasFaceHardware;
  final bool isFoldable;
  final bool hasNfc;
  final bool hasIr;
  final bool hasAmbientTemp;
  final bool hasLightSensor;
  final bool hasGyro;
  final bool hasAccel;

  const DeviceCapabilities({
    this.activeRefreshHz = 60,
    this.supportedRefreshHz = const [60],
    this.resolution = 'Unknown',
    this.hasFlash = false,
    this.backCameraCount = 0,
    this.frontCameraCount = 0,
    this.hasEarpiece = false,
    this.hasVibrator = false,
    this.hasAmplitudeControl = false,
    this.hasFingerprint = false,
    this.hasFaceHardware = false,
    this.isFoldable = false,
    this.hasNfc = false,
    this.hasIr = false,
    this.hasAmbientTemp = false,
    this.hasLightSensor = false,
    this.hasGyro = false,
    this.hasAccel = false,
  });

  factory DeviceCapabilities.fromMap(Map<Object?, Object?> map) {
    final rawModes = map['supportedRefreshHz'];
    final modes = <int>[];
    if (rawModes is List) {
      for (final item in rawModes) {
        final v = _toInt(item);
        if (v > 0 && !modes.contains(v)) {
          modes.add(v);
        }
      }
    }
    if (modes.isEmpty) {
      final active = _toInt(map['activeRefreshHz'], fallback: 60);
      modes.add(active > 0 ? active : 60);
    }
    modes.sort();

    return DeviceCapabilities(
      activeRefreshHz: _toInt(map['activeRefreshHz'], fallback: modes.last),
      supportedRefreshHz: modes,
      resolution: (map['resolution']?.toString() ?? 'Unknown').trim(),
      hasFlash: map['hasFlash'] == true,
      backCameraCount: _toInt(map['backCameraCount']),
      frontCameraCount: _toInt(map['frontCameraCount']),
      hasEarpiece: map['hasEarpiece'] == true,
      hasVibrator: map['hasVibrator'] == true,
      hasAmplitudeControl: map['hasAmplitudeControl'] == true,
      hasFingerprint: map['hasFingerprint'] == true,
      hasFaceHardware: map['hasFaceHardware'] == true,
      isFoldable: map['isFoldable'] == true,
      hasNfc: map['hasNfc'] == true,
      hasIr: map['hasIr'] == true,
      hasAmbientTemp: map['hasAmbientTemp'] == true,
      hasLightSensor: map['hasLightSensor'] == true,
      hasGyro: map['hasGyro'] == true,
      hasAccel: map['hasAccel'] == true,
    );
  }
}

/// Result of playing a randomized diagnostic tone on Main Speaker or Earpiece.
class SpeakerToneResult {
  final bool ok;
  final String target;
  final int frequencyHz;
  final int secondFrequencyHz;
  final String? error;

  const SpeakerToneResult({
    required this.ok,
    required this.target,
    this.frequencyHz = 0,
    this.secondFrequencyHz = 0,
    this.error,
  });

  factory SpeakerToneResult.fromMap(
    Map<Object?, Object?> map, {
    required String fallbackTarget,
  }) {
    return SpeakerToneResult(
      ok: map['ok'] == true,
      target: map['target']?.toString() ?? fallbackTarget,
      frequencyHz: _toInt(map['frequencyHz']),
      secondFrequencyHz: _toInt(map['secondFrequencyHz']),
      error: map['error']?.toString(),
    );
  }
}

/// Live Camera2 Texture preview descriptor.
class CameraPreviewInfo {
  final bool ok;
  final int textureId;
  final int width;
  final int height;
  final int sensorOrientation;
  final String facing;
  final String sensorMp;
  final String? error;

  const CameraPreviewInfo({
    required this.ok,
    this.textureId = -1,
    this.width = 0,
    this.height = 0,
    this.sensorOrientation = 0,
    this.facing = 'back',
    this.sensorMp = '',
    this.error,
  });

  factory CameraPreviewInfo.fromMap(
    Map<Object?, Object?> map, {
    required String fallbackFacing,
  }) {
    return CameraPreviewInfo(
      ok: map['ok'] == true,
      textureId: _toInt(map['textureId'], fallback: -1),
      width: _toInt(map['width']),
      height: _toInt(map['height']),
      sensorOrientation: _toInt(map['sensorOrientation']),
      facing: map['facing']?.toString() ?? fallbackFacing,
      sensorMp: map['sensorMp']?.toString() ?? '',
      error: map['error']?.toString(),
    );
  }
}

/// Outcome of a Fingerprint or Face Lock OS diagnostic test.
class BiometricTestResult {
  final bool ok;
  final bool available;
  final bool enrolled;
  final bool passed;
  final String detail;

  const BiometricTestResult({
    required this.ok,
    required this.available,
    required this.enrolled,
    required this.passed,
    required this.detail,
  });

  factory BiometricTestResult.fromMap(Map<Object?, Object?> map) {
    return BiometricTestResult(
      ok: map['ok'] == true,
      available: map['available'] == true,
      enrolled: map['enrolled'] == true,
      passed: map['passed'] == true,
      detail: map['detail']?.toString() ?? '',
    );
  }
}

/// Outcome of triggering a vibration pattern on the haptic motor.
class VibrationTestResult {
  final bool ok;
  final bool hasVibrator;
  final bool hasAmplitudeControl;
  final String pattern;
  final String detail;

  const VibrationTestResult({
    required this.ok,
    required this.hasVibrator,
    required this.hasAmplitudeControl,
    this.pattern = 'tick',
    this.detail = '',
  });

  factory VibrationTestResult.fromMap(
    Map<Object?, Object?> map, {
    required String fallbackPattern,
  }) {
    return VibrationTestResult(
      ok: map['ok'] == true,
      hasVibrator: map['hasVibrator'] == true,
      hasAmplitudeControl: map['hasAmplitudeControl'] == true,
      pattern: map['pattern']?.toString() ?? fallbackPattern,
      detail: map['detail']?.toString() ?? '',
    );
  }
}

/// Single entry from `runFullSensorAudit()`.
class SensorAuditItem {
  final String id;
  final String name;
  final String category;
  final bool available;
  final bool working;
  final bool verifiedLive;
  final String vendor;
  final String detail;

  const SensorAuditItem({
    required this.id,
    required this.name,
    required this.category,
    required this.available,
    required this.working,
    required this.verifiedLive,
    this.vendor = '',
    this.detail = '',
  });

  factory SensorAuditItem.fromMap(Map<Object?, Object?> map) {
    return SensorAuditItem(
      id: map['id']?.toString() ?? '',
      name: map['name']?.toString() ?? 'Unknown Sensor',
      category: map['category']?.toString() ?? 'Sensor',
      available: map['available'] == true,
      working: map['working'] == true,
      verifiedLive: map['verifiedLive'] == true,
      vendor: map['vendor']?.toString() ?? '',
      detail: map['detail']?.toString() ?? '',
    );
  }
}

/// Real-time sensor sample streamed via EventChannel.
class LiveSensorSample {
  final String kind;
  final List<double> values;
  final int timestampMs;

  const LiveSensorSample({
    required this.kind,
    required this.values,
    required this.timestampMs,
  });

  factory LiveSensorSample.fromMap(Map<Object?, Object?> map) {
    final rawValues = map['values'];
    final parsed = <double>[];
    if (rawValues is List) {
      for (final item in rawValues) {
        if (item is num) {
          parsed.add(item.toDouble());
        } else {
          final v = double.tryParse(item?.toString() ?? '');
          if (v != null) parsed.add(v);
        }
      }
    }
    return LiveSensorSample(
      kind: map['kind']?.toString() ?? '',
      values: parsed,
      timestampMs: _toInt(map['timestampMs']),
    );
  }
}

int _toInt(Object? raw, {int fallback = 0}) {
  if (raw is int) return raw;
  if (raw is num) return raw.round();
  return int.tryParse(raw?.toString() ?? '') ?? fallback;
}

/// Dart interface to native Android Device Test hardware diagnostics.
class DeviceTestService {
  static const MethodChannel _channel = MethodChannel(
    'com.tooler.tooler/device_test',
  );
  static const EventChannel _eventsChannel = EventChannel(
    'com.tooler.tooler/device_test_events',
  );

  /// Queries hardware support flags so UI adapts dynamically (e.g., hiding
  /// Foldable / Hinge UI when `isFoldable == false`).
  Future<DeviceCapabilities> getHardwareCapabilities() async {
    try {
      final result = await _channel.invokeMethod<Map<Object?, Object?>>(
        'getHardwareCapabilities',
      );
      if (result == null) return const DeviceCapabilities();
      return DeviceCapabilities.fromMap(result);
    } on MissingPluginException {
      return const DeviceCapabilities();
    } on PlatformException {
      return const DeviceCapabilities();
    }
  }

  /// Plays randomized audible chime tones to `'main'` speaker or `'earpiece'`.
  Future<SpeakerToneResult> playSpeakerTone(String target) async {
    try {
      final result = await _channel.invokeMethod<Map<Object?, Object?>>(
        'playSpeakerTone',
        {'target': target},
      );
      if (result == null) {
        return SpeakerToneResult(
          ok: false,
          target: target,
          error: 'No response from audio engine.',
        );
      }
      return SpeakerToneResult.fromMap(result, fallbackTarget: target);
    } on PlatformException catch (e) {
      return SpeakerToneResult(
        ok: false,
        target: target,
        error: e.message ?? 'Audio hardware unavailable.',
      );
    } on MissingPluginException {
      return SpeakerToneResult(
        ok: false,
        target: target,
        error: 'Speaker test is only supported on Android devices.',
      );
    }
  }

  Future<void> stopSpeakerTone() async {
    try {
      await _channel.invokeMethod<bool>('stopSpeakerTone');
    } catch (_) {}
  }

  /// Sets torch flash mode: `'off'`, `'on'`, `'blink'`, `'pulse'`, or `'sos'`.
  Future<({bool ok, String mode, String? error})> setFlashMode(
    String mode,
  ) async {
    try {
      final result = await _channel.invokeMethod<Map<Object?, Object?>>(
        'setFlashMode',
        {'mode': mode},
      );
      return (
        ok: result?['ok'] == true,
        mode: result?['mode']?.toString() ?? mode,
        error: result?['error']?.toString(),
      );
    } on PlatformException catch (e) {
      return (
        ok: false,
        mode: mode,
        error: e.message ?? 'Flashlight failed.',
      );
    } on MissingPluginException {
      return (
        ok: false,
        mode: mode,
        error: 'Flashlight control is only available on Android.',
      );
    }
  }

  /// Opens Camera2 preview onto a Flutter Texture (`'back'` or `'front'`).
  Future<CameraPreviewInfo> openCameraPreview(String facing) async {
    try {
      final result = await _channel.invokeMethod<Map<Object?, Object?>>(
        'openCameraPreview',
        {'facing': facing},
      );
      if (result == null) {
        return CameraPreviewInfo(
          ok: false,
          facing: facing,
          error: 'Camera engine did not respond.',
        );
      }
      return CameraPreviewInfo.fromMap(result, fallbackFacing: facing);
    } on PlatformException catch (e) {
      return CameraPreviewInfo(
        ok: false,
        facing: facing,
        error: e.message ?? 'Failed to open camera.',
      );
    } on MissingPluginException {
      return CameraPreviewInfo(
        ok: false,
        facing: facing,
        error: 'Camera test is only available on Android.',
      );
    }
  }

  Future<void> closeCameraPreview() async {
    try {
      await _channel.invokeMethod<bool>('closeCameraPreview');
    } catch (_) {}
  }

  /// Tests `'fingerprint'` or `'face'` biometrics via Android BiometricPrompt.
  Future<BiometricTestResult> testBiometric(String kind) async {
    try {
      final result = await _channel.invokeMethod<Map<Object?, Object?>>(
        'testBiometric',
        {'kind': kind},
      );
      if (result == null) {
        return const BiometricTestResult(
          ok: false,
          available: false,
          enrolled: false,
          passed: false,
          detail: 'Biometric prompt did not return a result.',
        );
      }
      return BiometricTestResult.fromMap(result);
    } on PlatformException catch (e) {
      return BiometricTestResult(
        ok: false,
        available: false,
        enrolled: false,
        passed: false,
        detail: e.message ?? 'Biometric verification error.',
      );
    } on MissingPluginException {
      return const BiometricTestResult(
        ok: false,
        available: false,
        enrolled: false,
        passed: false,
        detail: 'Biometric hardware test requires Android.',
      );
    }
  }

  /// Triggers a vibration test pattern: `'tick'`, `'heavy'`, `'pulse'`, or `'sweep'`.
  Future<VibrationTestResult> testVibration(String pattern) async {
    try {
      final result = await _channel.invokeMethod<Map<Object?, Object?>>(
        'testVibration',
        {'pattern': pattern},
      );
      if (result == null) {
        return VibrationTestResult(
          ok: false,
          hasVibrator: false,
          hasAmplitudeControl: false,
          pattern: pattern,
          detail: 'Vibrator status unavailable.',
        );
      }
      return VibrationTestResult.fromMap(result, fallbackPattern: pattern);
    } on PlatformException catch (e) {
      return VibrationTestResult(
        ok: false,
        hasVibrator: false,
        hasAmplitudeControl: false,
        pattern: pattern,
        detail: e.message ?? 'Haptic test failed.',
      );
    } on MissingPluginException {
      return VibrationTestResult(
        ok: false,
        hasVibrator: false,
        hasAmplitudeControl: false,
        pattern: pattern,
        detail: 'Haptics test requires Android.',
      );
    }
  }

  /// Audits all onboard hardware sensors, radios, NFC, IR, temp, light, and haptics.
  Future<List<SensorAuditItem>> runFullSensorAudit() async {
    try {
      final result = await _channel.invokeMethod<List<Object?>>(
        'runFullSensorAudit',
      );
      if (result == null) return const [];
      return result
          .whereType<Map<Object?, Object?>>()
          .map(SensorAuditItem.fromMap)
          .toList(growable: false);
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  /// Starts streaming live samples for `'gyro'`, `'accel'`, `'light'`, `'temp'`, or `'hinge'`.
  Future<({bool ok, String? sensorName, String? error})> startLiveSensorStream(
    String kind,
  ) async {
    try {
      final result = await _channel.invokeMethod<Map<Object?, Object?>>(
        'startLiveSensorStream',
        {'kind': kind},
      );
      return (
        ok: result?['ok'] == true,
        sensorName: result?['sensorName']?.toString(),
        error: result?['error']?.toString(),
      );
    } on PlatformException catch (e) {
      return (
        ok: false,
        sensorName: null,
        error: e.message ?? 'Sensor unavailable.',
      );
    } on MissingPluginException {
      return (
        ok: false,
        sensorName: null,
        error: 'Live sensor streaming requires Android.',
      );
    }
  }

  Future<void> stopLiveSensorStream() async {
    try {
      await _channel.invokeMethod<bool>('stopLiveSensorStream');
    } catch (_) {}
  }

  Future<void> stopAll() async {
    try {
      await _channel.invokeMethod<bool>('stopAll');
    } catch (_) {}
  }

  /// Broadcast stream of live sensor samples. Callers subscribe directly so
  /// EventChannel cancels cleanly only when all listeners unsubscribe.
  Stream<LiveSensorSample> get sensorSamplesStream {
    return _eventsChannel
        .receiveBroadcastStream()
        .where((event) => event is Map<Object?, Object?>)
        .map((event) => LiveSensorSample.fromMap(event as Map<Object?, Object?>));
  }
}
