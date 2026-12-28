import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class ColorCameraSessionInfo {
  final bool ok;
  final int? textureId;
  final int width;
  final int height;
  final String facing;
  final bool hasFlash;
  final bool torchEnabled;
  final int sensorOrientation;
  final bool handlesCropAndRotation;
  final String? error;

  const ColorCameraSessionInfo({
    required this.ok,
    this.textureId,
    this.width = 640,
    this.height = 480,
    this.facing = 'back',
    this.hasFlash = false,
    this.torchEnabled = false,
    this.sensorOrientation = 90,
    this.handlesCropAndRotation = false,
    this.error,
  });
}

/// Bridge to native [ToolerLiveColorCameraEngine] for zero-dependency
/// live Camera2 color sampling inside ColorPickerScreen.
class ColorCameraService {
  static final ColorCameraService _instance = ColorCameraService._internal();
  factory ColorCameraService() => _instance;
  ColorCameraService._internal();

  static const MethodChannel _channel =
      MethodChannel('com.tooler.tooler/color_camera');
  static const EventChannel _events =
      EventChannel('com.tooler.tooler/color_camera_stream');

  Stream<Color>? _cachedColorStream;

  bool get _isAndroid => !kIsWeb && Platform.isAndroid;

  Stream<Color> get liveColorStream {
    if (!_isAndroid) return const Stream.empty();
    return _cachedColorStream ??= _events.receiveBroadcastStream().map((event) {
      if (event is Map) {
        final r = ((event['r'] as num?)?.toInt() ?? 0).clamp(0, 255);
        final g = ((event['g'] as num?)?.toInt() ?? 0).clamp(0, 255);
        final b = ((event['b'] as num?)?.toInt() ?? 0).clamp(0, 255);
        return Color.fromARGB(255, r, g, b);
      }
      return const Color(0xFF000000);
    }).asBroadcastStream();
  }

  Future<ColorCameraSessionInfo> start({
    String facing = 'back',
    bool enableTorch = false,
  }) async {
    if (!_isAndroid) {
      return const ColorCameraSessionInfo(
        ok: false,
        error: 'Live camera color picker requires an Android device.',
      );
    }
    try {
      final raw = await _channel.invokeMethod('startCamera', {
        'facing': facing,
        'enableTorch': enableTorch,
      });
      return _parseSession(raw);
    } catch (e) {
      return ColorCameraSessionInfo(ok: false, error: e.toString());
    }
  }

  Future<ColorCameraSessionInfo> flip() async {
    if (!_isAndroid) {
      return const ColorCameraSessionInfo(
        ok: false,
        error: 'Live camera color picker requires an Android device.',
      );
    }
    try {
      final raw = await _channel.invokeMethod('flipCamera');
      return _parseSession(raw);
    } catch (e) {
      return ColorCameraSessionInfo(ok: false, error: e.toString());
    }
  }

  Future<void> setSamplePoint(Offset norm) async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod('setSamplePoint', {
        'x': norm.dx.clamp(0.02, 0.98),
        'y': norm.dy.clamp(0.02, 0.98),
      });
    } catch (_) {}
  }

  Future<void> setFrozen(bool frozen) async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod('setFrozen', {'frozen': frozen});
    } catch (_) {}
  }

  Future<bool> setTorch(bool enabled) async {
    if (!_isAndroid) return false;
    try {
      return (await _channel.invokeMethod<bool>('setTorch', {
            'enabled': enabled,
          })) ==
          true;
    } catch (_) {
      return false;
    }
  }

  Future<void> stop() async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod('stopCamera');
    } catch (_) {}
  }

  ColorCameraSessionInfo _parseSession(dynamic raw) {
    if (raw is Map) {
      return ColorCameraSessionInfo(
        ok: raw['ok'] == true,
        textureId: (raw['textureId'] as num?)?.toInt(),
        width: (raw['width'] as num?)?.toInt() ?? 640,
        height: (raw['height'] as num?)?.toInt() ?? 480,
        facing: raw['facing']?.toString() ?? 'back',
        hasFlash: raw['hasFlash'] == true,
        torchEnabled: raw['torchEnabled'] == true,
        sensorOrientation: (raw['sensorOrientation'] as num?)?.toInt() ?? 90,
        handlesCropAndRotation: raw['handlesCropAndRotation'] == true,
        error: raw['error']?.toString(),
      );
    }
    return const ColorCameraSessionInfo(
      ok: false,
      error: 'Unable to open live camera.',
    );
  }
}
