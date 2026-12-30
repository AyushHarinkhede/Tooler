import 'package:flutter/services.dart';
import '../theme/stationery_theme.dart';

/// Bridge to the native Android floating PiP Basic Calculator overlay window.
class FloatingCalcService {
  static final FloatingCalcService _instance = FloatingCalcService._internal();
  factory FloatingCalcService() => _instance;
  FloatingCalcService._internal();

  static const MethodChannel _channel =
      MethodChannel('com.tooler.tooler/floating_calc');

  Future<bool> canDrawOverlays() async {
    try {
      final ok = await _channel.invokeMethod<bool>('canDrawOverlays');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> isRestrictedOverlayLikely() async {
    try {
      final ok = await _channel.invokeMethod<bool>('isRestrictedOverlayLikely');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openOverlayPermissionSettings() async {
    try {
      final ok =
          await _channel.invokeMethod<bool>('openOverlayPermissionSettings');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openAppInfoSettings() async {
    try {
      final ok = await _channel.invokeMethod<bool>('openAppInfoSettings');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  /// Launches the native step-by-step "Display over other apps" permission guide.
  Future<bool> openOverlayPermissionGuide() async {
    try {
      final ok =
          await _channel.invokeMethod<bool>('openOverlayPermissionGuide');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> startFloatingCalculator({
    required StationeryTheme theme,
    required String expression,
    required String lastEquation,
    required String previewResult,
    required bool isShowingAnswer,
    required bool hapticsEnabled,
    bool moveToBack = true,
  }) async {
    try {
      final ok = await _channel.invokeMethod<bool>('startFloatingCalculator', {
        'expression': expression,
        'lastEquation': lastEquation,
        'previewResult': previewResult,
        'isShowingAnswer': isShowingAnswer,
        'isDark': theme.isDark,
        'bgColor': theme.bg.toARGB32(),
        'cardBgColor': theme.cardBg.toARGB32(),
        'primaryColor': theme.primary.toARGB32(),
        'textColor': theme.text.toARGB32(),
        'textSecondaryColor': theme.textSecondary.toARGB32(),
        'borderColor': theme.border.toARGB32(),
        'hapticsEnabled': hapticsEnabled,
        'moveToBack': moveToBack,
      });
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> stopFloatingCalculator() async {
    try {
      await _channel.invokeMethod<bool>('stopFloatingCalculator');
    } catch (_) {}
  }

  Future<bool> isRunning() async {
    try {
      final running = await _channel.invokeMethod<bool>('isRunning');
      return running == true;
    } catch (_) {
      return false;
    }
  }

  /// Reads and clears any updated calculation left by the floating PiP window.
  Future<Map<String, dynamic>?> consumePendingState() async {
    try {
      final res =
          await _channel.invokeMethod<Map<dynamic, dynamic>>('consumePendingState');
      if (res == null) return null;
      return Map<String, dynamic>.from(res);
    } catch (_) {
      return null;
    }
  }
}
