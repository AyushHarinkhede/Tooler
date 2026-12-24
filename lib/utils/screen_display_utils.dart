import 'dart:math' as math;

class ScreenDisplayMetrics {
  final int widthPx;
  final int heightPx;
  final double logicalWidth;
  final double logicalHeight;
  final double devicePixelRatio;
  final int effectiveDpi;
  final String simplifiedRatio;
  final String nearestPresetRatio;
  final double aspectValue;
  final double estimatedDiagonalInches;

  const ScreenDisplayMetrics({
    required this.widthPx,
    required this.heightPx,
    required this.logicalWidth,
    required this.logicalHeight,
    required this.devicePixelRatio,
    required this.effectiveDpi,
    required this.simplifiedRatio,
    required this.nearestPresetRatio,
    required this.aspectValue,
    required this.estimatedDiagonalInches,
  });
}

/// Pure-Dart DPI, PPI, aspect ratio, and preset resolution matcher.
abstract final class ScreenDisplayUtils {
  static const List<({String label, double value})> commonAspectPresets = [
    (label: '1:1 (Square)', value: 1.0),
    (label: '4:3 (Classic)', value: 4 / 3),
    (label: '3:2 (Photo)', value: 3 / 2),
    (label: '16:10 (Tablet)', value: 16 / 10),
    (label: '16:9 (HD)', value: 16 / 9),
    (label: '18:9 (2:1)', value: 2.0),
    (label: '19:9', value: 19 / 9),
    (label: '19.5:9', value: 19.5 / 9),
    (label: '20:9', value: 20 / 9),
    (label: '21:9 (Cinema)', value: 21 / 9),
  ];

  static int _gcd(int a, int b) {
    var x = a.abs();
    var y = b.abs();
    while (y != 0) {
      final t = x % y;
      x = y;
      y = t;
    }
    return x == 0 ? 1 : x;
  }

  static ScreenDisplayMetrics compute({
    required double logicalWidth,
    required double logicalHeight,
    required double devicePixelRatio,
    double? pixelsPerMmOverride,
  }) {
    final dpr = devicePixelRatio <= 0 ? 1.0 : devicePixelRatio;
    final wPx = math.max(1, (logicalWidth * dpr).round());
    final hPx = math.max(1, (logicalHeight * dpr).round());
    final longPx = math.max(wPx, hPx);
    final shortPx = math.min(wPx, hPx);
    final divisor = _gcd(longPx, shortPx);
    final simplified = '${longPx ~/ divisor}:${shortPx ~/ divisor}';
    final aspectVal = longPx / shortPx;

    var nearest = commonAspectPresets.first;
    var bestDelta = (aspectVal - nearest.value).abs();
    for (final p in commonAspectPresets.skip(1)) {
      final delta = (aspectVal - p.value).abs();
      if (delta < bestDelta) {
        bestDelta = delta;
        nearest = p;
      }
    }

    final logicalPpi = dpr * 160.0;
    final calibratedPpi =
        pixelsPerMmOverride != null && pixelsPerMmOverride > 0
            ? pixelsPerMmOverride * 25.4 * dpr
            : logicalPpi;
    final diagPx = math.sqrt((wPx * wPx) + (hPx * hPx));
    final diagInches = calibratedPpi > 0 ? diagPx / calibratedPpi : 0.0;

    return ScreenDisplayMetrics(
      widthPx: wPx,
      heightPx: hPx,
      logicalWidth: logicalWidth,
      logicalHeight: logicalHeight,
      devicePixelRatio: dpr,
      effectiveDpi: calibratedPpi.round(),
      simplifiedRatio: simplified,
      nearestPresetRatio: nearest.label,
      aspectValue: aspectVal,
      estimatedDiagonalInches: diagInches,
    );
  }
}
