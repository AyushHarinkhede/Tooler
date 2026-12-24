import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';

class ColorFormats {
  final Color color;
  final String hex;
  final String rgb;
  final String hsl;
  final double hue;
  final double saturation;
  final double lightness;

  const ColorFormats({
    required this.color,
    required this.hex,
    required this.rgb,
    required this.hsl,
    required this.hue,
    required this.saturation,
    required this.lightness,
  });
}

/// Pure-Dart color format converter, WCAG contrast checker, harmony builder,
/// and dominant palette extractor for the Color Picker tool.
abstract final class ColorPaletteUtils {
  static String toHex(Color c) {
    final v = c.toARGB32() & 0x00FFFFFF;
    return '#${v.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  static Color? parseHex(String input) {
    var clean = input.trim().replaceAll('#', '');
    if (clean.length == 3) {
      clean = clean.split('').map((ch) => '$ch$ch').join();
    }
    if (clean.length == 6) clean = 'FF$clean';
    if (clean.length != 8) return null;
    final val = int.tryParse(clean, radix: 16);
    if (val == null) return null;
    return Color(val);
  }

  static ColorFormats describe(Color c) {
    final r = (c.r * 255.0).round().clamp(0, 255);
    final g = (c.g * 255.0).round().clamp(0, 255);
    final b = (c.b * 255.0).round().clamp(0, 255);
    final hsl = HSLColor.fromColor(c);
    final h = hsl.hue.round() % 360;
    final s = (hsl.saturation * 100).round();
    final l = (hsl.lightness * 100).round();
    return ColorFormats(
      color: c,
      hex: toHex(c),
      rgb: 'rgb($r, $g, $b)',
      hsl: 'hsl($h°, $s%, $l%)',
      hue: hsl.hue,
      saturation: hsl.saturation,
      lightness: hsl.lightness,
    );
  }

  static List<Color> buildHarmony(Color base, {String mode = 'analogous'}) {
    final hsl = HSLColor.fromColor(base);
    double wrap(double deg) => ((deg % 360) + 360) % 360;
    switch (mode) {
      case 'complementary':
        return [
          base,
          hsl.withHue(wrap(hsl.hue + 180)).toColor(),
          hsl.withLightness((hsl.lightness + 0.16).clamp(0.08, 0.92)).toColor(),
          hsl
              .withHue(wrap(hsl.hue + 180))
              .withLightness((hsl.lightness - 0.14).clamp(0.08, 0.92))
              .toColor(),
        ];
      case 'triadic':
        return [
          base,
          hsl.withHue(wrap(hsl.hue + 120)).toColor(),
          hsl.withHue(wrap(hsl.hue + 240)).toColor(),
        ];
      case 'monochrome':
        return [
          hsl.withLightness(0.22).toColor(),
          hsl.withLightness(0.38).toColor(),
          base,
          hsl.withLightness(0.68).toColor(),
          hsl.withLightness(0.84).toColor(),
        ];
      default: // analogous
        return [
          hsl.withHue(wrap(hsl.hue - 30)).toColor(),
          hsl.withHue(wrap(hsl.hue - 15)).toColor(),
          base,
          hsl.withHue(wrap(hsl.hue + 15)).toColor(),
          hsl.withHue(wrap(hsl.hue + 30)).toColor(),
        ];
    }
  }

  /// Extracts dominant colors from raw RGBA byte buffer using quantized histogram buckets.
  static List<Color> extractPaletteFromRgba(
    Uint8List rgba, {
    int maxColors = 6,
    int sampleStride = 16,
  }) {
    if (rgba.length < 4) return const [];
    final buckets = <int, _ColorBucket>{};
    final step = math.max(1, sampleStride) * 4;

    for (int i = 0; i + 3 < rgba.length; i += step) {
      final a = rgba[i + 3];
      if (a < 180) continue;
      final r = rgba[i];
      final g = rgba[i + 1];
      final b = rgba[i + 2];
      // 4-bit per channel quantization groups perceptually similar pixels cleanly.
      final key = ((r >> 4) << 8) | ((g >> 4) << 4) | (b >> 4);
      final bucket = buckets.putIfAbsent(key, () => _ColorBucket());
      bucket.count++;
      bucket.rSum += r;
      bucket.gSum += g;
      bucket.bSum += b;
    }

    final sorted = buckets.values.toList()
      ..sort((a, b) => b.count.compareTo(a.count));

    final out = <Color>[];
    for (final b in sorted) {
      final candidate = Color.fromARGB(
        255,
        (b.rSum / b.count).round().clamp(0, 255),
        (b.gSum / b.count).round().clamp(0, 255),
        (b.bSum / b.count).round().clamp(0, 255),
      );
      final tooClose = out.any((existing) => _colorDistance(existing, candidate) < 42);
      if (!tooClose) {
        out.add(candidate);
        if (out.length >= maxColors) break;
      }
    }
    return out;
  }

  static double _colorDistance(Color a, Color b) {
    final dr = (a.r - b.r) * 255.0;
    final dg = (a.g - b.g) * 255.0;
    final db = (a.b - b.b) * 255.0;
    return math.sqrt(dr * dr + dg * dg + db * db);
  }
}

class _ColorBucket {
  int count = 0;
  int rSum = 0;
  int gSum = 0;
  int bSum = 0;
}
