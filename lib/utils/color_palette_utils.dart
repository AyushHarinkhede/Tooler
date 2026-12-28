import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';

class ColorFormats {
  final Color color;
  final String name;
  final String hex;
  final String flutterHex;
  final String rgb;
  final String hsl;
  final String hsv;
  final String cmyk;
  final double hue;
  final double saturation;
  final double lightness;

  const ColorFormats({
    required this.color,
    required this.name,
    required this.hex,
    required this.flutterHex,
    required this.rgb,
    required this.hsl,
    required this.hsv,
    required this.cmyk,
    required this.hue,
    required this.saturation,
    required this.lightness,
  });
}

/// Pure-Dart color format converter, offline human-readable color namer,
/// WCAG contrast checker, harmony builder, and dominant palette extractor.
abstract final class ColorPaletteUtils {
  static const List<({String name, int hex})> _namedSwatches = [
    (name: 'Pure White', hex: 0xFFFFFF),
    (name: 'Snow', hex: 0xF8FAFC),
    (name: 'Ivory', hex: 0xFFFFF0),
    (name: 'Silver', hex: 0xCBD5E1),
    (name: 'Slate Gray', hex: 0x64748B),
    (name: 'Charcoal', hex: 0x334155),
    (name: 'Obsidian', hex: 0x18181B),
    (name: 'Pure Black', hex: 0x000000),
    (name: 'Crimson', hex: 0xDC2626),
    (name: 'Ruby Red', hex: 0xB91C1C),
    (name: 'Rose', hex: 0xF43F5E),
    (name: 'Coral', hex: 0xFB7185),
    (name: 'Blush Pink', hex: 0xFBCFE8),
    (name: 'Hot Pink', hex: 0xEC4899),
    (name: 'Magenta', hex: 0xD946EF),
    (name: 'Burgundy', hex: 0x7F1D1D),
    (name: 'Tangerine', hex: 0xF97316),
    (name: 'Burnt Orange', hex: 0xC2410C),
    (name: 'Peach', hex: 0xFDBA74),
    (name: 'Amber', hex: 0xF59E0B),
    (name: 'Gold', hex: 0xEAB308),
    (name: 'Sun Yellow', hex: 0xFACC15),
    (name: 'Lemon', hex: 0xFEF08A),
    (name: 'Sand', hex: 0xE7D5B4),
    (name: 'Chocolate', hex: 0x78350F),
    (name: 'Bronze', hex: 0x92400E),
    (name: 'Olive', hex: 0x65A30D),
    (name: 'Lime', hex: 0x84CC16),
    (name: 'Mint', hex: 0x6EE7B7),
    (name: 'Emerald', hex: 0x10B981),
    (name: 'Forest Green', hex: 0x15803D),
    (name: 'Pine', hex: 0x064E3B),
    (name: 'Sage', hex: 0x86A789),
    (name: 'Teal', hex: 0x14B8A6),
    (name: 'Aqua', hex: 0x22D3EE),
    (name: 'Cyan', hex: 0x06B6D4),
    (name: 'Sky Blue', hex: 0x38BDF8),
    (name: 'Azure', hex: 0x0EA5E9),
    (name: 'Royal Blue', hex: 0x2563EB),
    (name: 'Cobalt', hex: 0x1D4ED8),
    (name: 'Midnight Navy', hex: 0x1E293B),
    (name: 'Deep Navy', hex: 0x0F172A),
    (name: 'Indigo', hex: 0x4F46E5),
    (name: 'Periwinkle', hex: 0x818CF8),
    (name: 'Lavender', hex: 0xC4B5FD),
    (name: 'Lilac', hex: 0xA855F7),
    (name: 'Violet', hex: 0x7C3AED),
    (name: 'Plum', hex: 0x581C87),
    (name: 'Terracotta', hex: 0xE07A5F),
    (name: 'Cream', hex: 0xFEF3C7),
  ];

  static String toHex(Color c) {
    final v = c.toARGB32() & 0x00FFFFFF;
    return '#${v.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  static String toFlutterHex(Color c) {
    final v = c.toARGB32() & 0x00FFFFFF;
    return 'Color(0xFF${v.toRadixString(16).padLeft(6, '0').toUpperCase()})';
  }

  static String nameOf(Color c) {
    final r = (c.r * 255.0).round();
    final g = (c.g * 255.0).round();
    final b = (c.b * 255.0).round();
    String bestName = 'Custom';
    double bestDist = double.infinity;
    for (final s in _namedSwatches) {
      final sr = (s.hex >> 16) & 0xFF;
      final sg = (s.hex >> 8) & 0xFF;
      final sb = s.hex & 0xFF;
      // Red-mean perceptual weighting gives much closer human color naming than plain Euclidean RGB.
      final rMean = (r + sr) * 0.5;
      final dr = (r - sr).toDouble();
      final dg = (g - sg).toDouble();
      final db = (b - sb).toDouble();
      final dist = (2 + rMean / 256.0) * dr * dr +
          4 * dg * dg +
          (2 + (255 - rMean) / 256.0) * db * db;
      if (dist < bestDist) {
        bestDist = dist;
        bestName = s.name;
      }
    }
    return bestName;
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
    final hsv = HSVColor.fromColor(c);
    final h = hsl.hue.round() % 360;
    final s = (hsl.saturation * 100).round();
    final l = (hsl.lightness * 100).round();

    final hv = hsv.hue.round() % 360;
    final sv = (hsv.saturation * 100).round();
    final vv = (hsv.value * 100).round();

    final rf = r / 255.0;
    final gf = g / 255.0;
    final bf = b / 255.0;
    final k = 1.0 - math.max(rf, math.max(gf, bf));
    final cy = k >= 0.999 ? 0 : (((1 - rf - k) / (1 - k)) * 100).round();
    final mg = k >= 0.999 ? 0 : (((1 - gf - k) / (1 - k)) * 100).round();
    final yl = k >= 0.999 ? 0 : (((1 - bf - k) / (1 - k)) * 100).round();
    final kp = (k * 100).round();

    return ColorFormats(
      color: c,
      name: nameOf(c),
      hex: toHex(c),
      flutterHex: toFlutterHex(c),
      rgb: 'rgb($r, $g, $b)',
      hsl: 'hsl($h°, $s%, $l%)',
      hsv: 'hsv($hv°, $sv%, $vv%)',
      cmyk: 'cmyk($cy%, $mg%, $yl%, $kp%)',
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
      case 'split':
        return [
          base,
          hsl.withHue(wrap(hsl.hue + 150)).toColor(),
          hsl.withHue(wrap(hsl.hue + 210)).toColor(),
        ];
      case 'triadic':
        return [
          base,
          hsl.withHue(wrap(hsl.hue + 120)).toColor(),
          hsl.withHue(wrap(hsl.hue + 240)).toColor(),
        ];
      case 'tetradic':
        return [
          base,
          hsl.withHue(wrap(hsl.hue + 90)).toColor(),
          hsl.withHue(wrap(hsl.hue + 180)).toColor(),
          hsl.withHue(wrap(hsl.hue + 270)).toColor(),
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
      final tooClose =
          out.any((existing) => _colorDistance(existing, candidate) < 42);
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
