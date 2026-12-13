import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../models/secure_vault_models.dart';
import '../theme/stationery_theme.dart';


class SecureVaultCoreArt extends StatefulWidget {
  final VaultArtState state;
  final int pinProgress;
  final int pinLength;
  final bool scrambleActive;
  final bool biometricReady;
  final StationeryTheme theme;
  final double size;
  final VoidCallback? onTap;

  const SecureVaultCoreArt({
    super.key,
    required this.state,
    required this.pinProgress,
    required this.pinLength,
    required this.scrambleActive,
    required this.biometricReady,
    required this.theme,
    this.size = 156,
    this.onTap,
  });

  @override
  State<SecureVaultCoreArt> createState() => _SecureVaultCoreArtState();
}

class _SecureVaultCoreArtState extends State<SecureVaultCoreArt>
    with TickerProviderStateMixin {
  late final AnimationController _controller;
  late final AnimationController _pulseController;
  late final AnimationController _particleController;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 9),
    )..repeat();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);
    _particleController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    _pulseController.dispose();
    _particleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final core = SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: Listenable.merge([_controller, _pulseController, _particleController]),
        builder: (context, _) {
          return CustomPaint(
            painter: _VaultCorePainter(
              progress: _controller.value,
              pulseProgress: _pulseController.value,
              particleProgress: _particleController.value,
              state: widget.state,
              pinProgress: widget.pinProgress,
              pinLength: widget.pinLength,
              scrambleActive: widget.scrambleActive,
              biometricReady: widget.biometricReady,
              theme: widget.theme,
            ),
          );
        },
      ),
    );

    if (widget.onTap == null) return core;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      child: core,
    );
  }
}

class _VaultCorePainter extends CustomPainter {
  final double progress;
  final double pulseProgress;
  final double particleProgress;
  final VaultArtState state;
  final int pinProgress;
  final int pinLength;
  final bool scrambleActive;
  final bool biometricReady;
  final StationeryTheme theme;

  const _VaultCorePainter({
    required this.progress,
    required this.pulseProgress,
    required this.particleProgress,
    required this.state,
    required this.pinProgress,
    required this.pinLength,
    required this.scrambleActive,
    required this.biometricReady,
    required this.theme,
  });

  Color get _accent {
    switch (state) {
      case VaultArtState.error:
        return const Color(0xFFF43F5E);
      case VaultArtState.unlocking:
      case VaultArtState.unlocked:
        return const Color(0xFF10B981);
      case VaultArtState.setup:
      case VaultArtState.locked:
        return theme.primary;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = math.min(size.width, size.height) * 0.44;
    final accent = _accent;

    // Enhanced pulsing aura with multiple layers
    final pulseAlpha = 0.12 + 0.08 * pulseProgress;
    final aura = Paint()
      ..shader = RadialGradient(
        colors: [
          accent.withValues(alpha: pulseAlpha),
          accent.withValues(alpha: pulseAlpha * 0.5),
          accent.withValues(alpha: 0.02),
          Colors.transparent,
        ],
        stops: const [0.0, 0.4, 0.7, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: r * 1.3));
    canvas.drawCircle(center, r * 1.28, aura);

    // Floating particles around the vault
    const particleCount = 12;
    for (int i = 0; i < particleCount; i++) {
      final angle = (i / particleCount) * math.pi * 2 + particleProgress * math.pi * 2;
      final dist = r * (0.85 + 0.35 * math.sin(particleProgress * math.pi * 2 + i * 0.5));
      final particleX = center.dx + math.cos(angle) * dist;
      final particleY = center.dy + math.sin(angle) * dist;
      final particleSize = 2.0 + 1.5 * math.sin(particleProgress * math.pi * 4 + i);
      canvas.drawCircle(
        Offset(particleX, particleY),
        particleSize,
        Paint()
          ..color = accent.withValues(alpha: 0.4 + 0.3 * math.sin(particleProgress * math.pi * 3 + i))
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
      );
    }

    // Outer segmented cryptographic ring (slow counter-rotation)
    final angleA = progress * math.pi * 2;
    final angleB = -progress * math.pi * 2 * (scrambleActive ? 1.4 : 0.8);

    // Outer glow ring
    final glowRing = Paint()
      ..color = accent.withValues(alpha: 0.15 + 0.1 * pulseProgress)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.0
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    canvas.drawCircle(center, r * 0.96, glowRing);

    final outerTrack = Paint()
      ..color = theme.border.withValues(alpha: 0.6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    canvas.drawCircle(center, r * 0.94, outerTrack);

    final segPaint = Paint()
      ..color = accent.withValues(alpha: 0.8)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.2;
    const segCount = 8;
    for (int i = 0; i < segCount; i++) {
      final start = angleA + (i * (math.pi * 2 / segCount));
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: r * 0.94),
        start,
        0.52,
        false,
        segPaint,
      );
    }

    // Inner rotating data ring
    final innerRingPaint = Paint()
      ..color = accent.withValues(alpha: 0.4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawCircle(center, r * 0.82, innerRingPaint);

    // Data dots on inner ring
    const dotCount = 16;
    for (int i = 0; i < dotCount; i++) {
      final dotAngle = angleB + (i * (math.pi * 2 / dotCount));
      final dotX = center.dx + math.cos(dotAngle) * r * 0.82;
      final dotY = center.dy + math.sin(dotAngle) * r * 0.82;
      canvas.drawCircle(
        Offset(dotX, dotY),
        2.5,
        Paint()..color = accent.withValues(alpha: 0.6 + 0.4 * math.sin(progress * math.pi * 2 + i)),
      );
    }

    // PIN fill arc with glow
    if (pinLength > 0 && pinProgress > 0) {
      final frac = (pinProgress / pinLength).clamp(0.0, 1.0);
      final pinGlow = Paint()
        ..color = accent.withValues(alpha: 0.3)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 8.0
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: r * 0.78),
        -math.pi / 2,
        frac * math.pi * 2,
        false,
        pinGlow,
      );
      final pinPaint = Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 4.5;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: r * 0.78),
        -math.pi / 2,
        frac * math.pi * 2,
        false,
        pinPaint,
      );
    }

    // Inner titanium octagonal dial plate with gradient
    final octPath = Path();
    const sides = 8;
    for (int i = 0; i < sides; i++) {
      final a = angleB * 0.12 + (i * math.pi * 2 / sides) + (math.pi / 8);
      final pt = Offset(
        center.dx + math.cos(a) * r * 0.68,
        center.dy + math.sin(a) * r * 0.68,
      );
      if (i == 0) {
        octPath.moveTo(pt.dx, pt.dy);
      } else {
        octPath.lineTo(pt.dx, pt.dy);
      }
    }
    octPath.close();

    final plateFill = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          theme.cardBg,
          theme.isDark ? const Color(0xFF141820) : const Color(0xFFEFF3F8),
          accent.withValues(alpha: 0.08),
        ],
        stops: const [0.0, 0.5, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: r * 0.72));
    canvas.drawPath(octPath, plateFill);

    final plateStroke = Paint()
      ..color = accent.withValues(alpha: 0.65)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;
    canvas.drawPath(octPath, plateStroke);

    // Biometric circuit arcs with enhanced glow when enabled
    if (biometricReady) {
      final bioGlow = Paint()
        ..color = accent.withValues(alpha: 0.2 + 0.15 * pulseProgress)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);
      final bioPaint = Paint()
        ..color = accent.withValues(
            alpha: 0.45 + 0.3 * math.sin(progress * math.pi * 4))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round;
      for (int ring = 0; ring < 4; ring++) {
        final rr = r * (0.40 + ring * 0.07);
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: rr),
          -0.7,
          1.4,
          false,
          bioGlow,
        );
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: rr),
          -0.7,
          1.4,
          false,
          bioPaint,
        );
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: rr),
          math.pi - 0.7,
          1.4,
          false,
          bioPaint,
        );
      }
    }

    // Central armored padlock glyph with enhanced details
    final lockPaint = Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.2;
    final lockFill = Paint()
      ..color = accent.withValues(alpha: 0.22)
      ..style = PaintingStyle.fill;

    final bodyW = r * 0.44;
    final bodyH = r * 0.34;
    final bodyRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(center.dx, center.dy + r * 0.08),
        width: bodyW,
        height: bodyH,
      ),
      Radius.circular(r * 0.09),
    );
    canvas.drawRRect(bodyRect, lockFill);
    canvas.drawRRect(bodyRect, lockPaint);

    // Shackle (slightly raised when unlocked/unlocking) with glow
    final lift = (state == VaultArtState.unlocked ||
            state == VaultArtState.unlocking)
        ? r * 0.08
        : 0.0;
    final shackleRect = Rect.fromCenter(
      center: Offset(center.dx, center.dy - r * 0.10 - lift),
      width: bodyW * 0.64,
      height: bodyH * 0.88,
    );
    final shackleGlow = Paint()
      ..color = accent.withValues(alpha: 0.25)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.0
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);
    canvas.drawArc(shackleRect, math.pi, math.pi, false, shackleGlow);
    canvas.drawArc(shackleRect, math.pi, math.pi, false, lockPaint);

    // Keyhole core with glow
    final keyholeGlow = Paint()
      ..color = accent.withValues(alpha: 0.4)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);
    canvas.drawCircle(
      Offset(center.dx, center.dy + r * 0.06),
      r * 0.055,
      keyholeGlow,
    );
    canvas.drawCircle(
      Offset(center.dx, center.dy + r * 0.06),
      r * 0.045,
      Paint()..color = accent,
    );

    // Security status indicator dots
    if (state == VaultArtState.locked || state == VaultArtState.setup) {
      final statusColors = [
        accent,
        accent.withValues(alpha: 0.6),
        accent.withValues(alpha: 0.3),
      ];
      for (int i = 0; i < 3; i++) {
        final dotX = center.dx + r * 0.55 + (i * 12);
        final dotY = center.dy - r * 0.35;
        canvas.drawCircle(
          Offset(dotX, dotY),
          3.0,
          Paint()..color = statusColors[i],
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _VaultCorePainter old) =>
      old.progress != progress ||
      old.pulseProgress != pulseProgress ||
      old.particleProgress != particleProgress ||
      old.state != state ||
      old.pinProgress != pinProgress ||
      old.pinLength != pinLength ||
      old.scrambleActive != scrambleActive ||
      old.biometricReady != biometricReady ||
      old.theme.isDark != theme.isDark ||
      old.theme.primary != theme.primary;
}

/// Compact architectural vault emblem rendered inside the Unlocked Hero Showcase card.
class VaultChamberBannerArt extends StatelessWidget {
  final StationeryTheme theme;
  final int totalItems;

  const VaultChamberBannerArt({
    super.key,
    required this.theme,
    required this.totalItems,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 68,
      height: 68,
      child: CustomPaint(
        painter: _ChamberBannerPainter(theme: theme, totalItems: totalItems),
      ),
    );
  }
}

class _ChamberBannerPainter extends CustomPainter {
  final StationeryTheme theme;
  final int totalItems;

  const _ChamberBannerPainter({
    required this.theme,
    required this.totalItems,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final center = Offset(w / 2, h / 2);

    final shield = Path()
      ..moveTo(w * 0.50, h * 0.08)
      ..lineTo(w * 0.88, h * 0.24)
      ..lineTo(w * 0.88, h * 0.54)
      ..quadraticBezierTo(w * 0.86, h * 0.80, w * 0.50, h * 0.94)
      ..quadraticBezierTo(w * 0.14, h * 0.80, w * 0.12, h * 0.54)
      ..lineTo(w * 0.12, h * 0.24)
      ..close();

    canvas.drawPath(
      shield,
      Paint()..color = theme.primary.withValues(alpha: 0.14),
    );
    canvas.drawPath(
      shield,
      Paint()
        ..color = theme.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeJoin = StrokeJoin.round,
    );

    final dialStroke = Paint()
      ..color = const Color(0xFF10B981)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, w * 0.19, dialStroke);
    for (int i = 0; i < 4; i++) {
      final a = i * (math.pi / 2) + math.pi / 4;
      canvas.drawLine(
        Offset(center.dx + math.cos(a) * w * 0.12,
            center.dy + math.sin(a) * w * 0.12),
        Offset(center.dx + math.cos(a) * w * 0.24,
            center.dy + math.sin(a) * w * 0.24),
        dialStroke,
      );
    }
    canvas.drawCircle(
      center,
      totalItems > 0 ? 4.2 : 3.0,
      Paint()..color = theme.primary,
    );
  }

  @override
  bool shouldRepaint(covariant _ChamberBannerPainter old) =>
      old.totalItems != totalItems || old.theme.isDark != theme.isDark;
}

/// Bespoke custom vector icons for each of the 6 vault categories.
class VaultCategoryArtIcon extends StatelessWidget {
  final VaultCategory category;
  final StationeryTheme theme;
  final double size;
  final bool selected;

  const VaultCategoryArtIcon({
    super.key,
    required this.category,
    required this.theme,
    this.size = 32,
    this.selected = false,
  });

  @override
  Widget build(BuildContext context) {
    final accent = selected ? Colors.white : category.accentColor(theme);
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _CategoryArtPainter(
          category: category,
          color: accent,
          fillAlpha: selected ? 0.24 : 0.16,
        ),
      ),
    );
  }
}

class _CategoryArtPainter extends CustomPainter {
  final VaultCategory category;
  final Color color;
  final double fillAlpha;

  const _CategoryArtPainter({
    required this.category,
    required this.color,
    required this.fillAlpha,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.6, w * 0.068)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()
      ..color = color.withValues(alpha: fillAlpha)
      ..style = PaintingStyle.fill;

    switch (category) {
      case VaultCategory.all:
        final folder = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.14, h * 0.22, w * 0.72, h * 0.58),
          Radius.circular(w * 0.12),
        );
        canvas.drawRRect(folder, fill);
        canvas.drawRRect(folder, stroke);
        canvas.drawCircle(Offset(w * 0.50, h * 0.51), w * 0.13, stroke);
        break;
      case VaultCategory.photos:
        final frame = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.14, h * 0.18, w * 0.72, h * 0.64),
          Radius.circular(w * 0.12),
        );
        canvas.drawRRect(frame, fill);
        canvas.drawRRect(frame, stroke);
        canvas.drawCircle(
            Offset(w * 0.35, h * 0.38), w * 0.075, Paint()..color = color);
        final mtn = Path()
          ..moveTo(w * 0.20, h * 0.74)
          ..lineTo(w * 0.42, h * 0.50)
          ..lineTo(w * 0.58, h * 0.64)
          ..lineTo(w * 0.70, h * 0.48)
          ..lineTo(w * 0.82, h * 0.74);
        canvas.drawPath(mtn, stroke);
        break;
      case VaultCategory.videos:
        final screen = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.12, h * 0.20, w * 0.76, h * 0.60),
          Radius.circular(w * 0.14),
        );
        canvas.drawRRect(screen, fill);
        canvas.drawRRect(screen, stroke);
        final play = Path()
          ..moveTo(w * 0.42, h * 0.35)
          ..lineTo(w * 0.68, h * 0.50)
          ..lineTo(w * 0.42, h * 0.65)
          ..close();
        canvas.drawPath(play, Paint()..color = color);
        break;
      case VaultCategory.audio:
        canvas.drawCircle(Offset(w * 0.50, h * 0.50), w * 0.36, fill);
        final bars = <double>[0.24, 0.44, 0.62, 0.44, 0.24];
        for (int i = 0; i < bars.length; i++) {
          final x = w * (0.26 + i * 0.12);
          final halfH = h * bars[i] * 0.5;
          canvas.drawLine(
            Offset(x, h * 0.5 - halfH),
            Offset(x, h * 0.5 + halfH),
            stroke,
          );
        }
        break;
      case VaultCategory.documents:
        final doc = Path()
          ..moveTo(w * 0.24, h * 0.14)
          ..lineTo(w * 0.60, h * 0.14)
          ..lineTo(w * 0.76, h * 0.30)
          ..lineTo(w * 0.76, h * 0.86)
          ..lineTo(w * 0.24, h * 0.86)
          ..close();
        canvas.drawPath(doc, fill);
        canvas.drawPath(doc, stroke);
        canvas.drawLine(
            Offset(w * 0.35, h * 0.46), Offset(w * 0.65, h * 0.46), stroke);
        canvas.drawLine(
            Offset(w * 0.35, h * 0.60), Offset(w * 0.65, h * 0.60), stroke);
        canvas.drawLine(
            Offset(w * 0.35, h * 0.74), Offset(w * 0.54, h * 0.74), stroke);
        break;
      case VaultCategory.apps:
        final gaps = <Offset>[
          Offset(w * 0.18, h * 0.18),
          Offset(w * 0.54, h * 0.18),
          Offset(w * 0.18, h * 0.54),
          Offset(w * 0.54, h * 0.54),
        ];
        for (int i = 0; i < gaps.length; i++) {
          final box = RRect.fromRectAndRadius(
            Rect.fromLTWH(gaps[i].dx, gaps[i].dy, w * 0.28, h * 0.28),
            Radius.circular(w * 0.08),
          );
          if (i == 3) {
            canvas.drawRRect(box, Paint()..color = color);
          } else {
            canvas.drawRRect(box, fill);
            canvas.drawRRect(box, stroke);
          }
        }
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _CategoryArtPainter old) =>
      old.category != category || old.color != color;
}

/// Custom vector artwork shown when a category or search yields zero items.
class VaultEmptyStateArt extends StatelessWidget {
  final VaultCategory category;
  final StationeryTheme theme;

  const VaultEmptyStateArt({
    super.key,
    required this.category,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    final accent = category.accentColor(theme);
    return Container(
      width: 110,
      height: 110,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [
            accent.withValues(alpha: 0.18),
            accent.withValues(alpha: 0.03),
          ],
        ),
        border: Border.all(
          color: accent.withValues(alpha: 0.28),
          width: 1.5,
        ),
      ),
      child: Center(
        child: VaultCategoryArtIcon(
          category: category,
          theme: theme,
          size: 54,
        ),
      ),
    );
  }
}

/// Animated spinning encrypted vinyl art shown in [VaultAudioPlayerSheet].
class VaultAudioVinylArt extends StatefulWidget {
  final bool isPlaying;
  final StationeryTheme theme;
  final Color accent;
  final double size;

  const VaultAudioVinylArt({
    super.key,
    required this.isPlaying,
    required this.theme,
    required this.accent,
    this.size = 156,
  });

  @override
  State<VaultAudioVinylArt> createState() => _VaultAudioVinylArtState();
}

class _VaultAudioVinylArtState extends State<VaultAudioVinylArt>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spinController;

  @override
  void initState() {
    super.initState();
    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    );
    if (widget.isPlaying) {
      _spinController.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant VaultAudioVinylArt oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying != oldWidget.isPlaying) {
      if (widget.isPlaying) {
        _spinController.repeat();
      } else {
        _spinController.stop();
      }
    }
  }

  @override
  void dispose() {
    _spinController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _spinController,
        builder: (context, _) {
          return CustomPaint(
            painter: _VaultVinylPainter(
              spin: _spinController.value,
              isPlaying: widget.isPlaying,
              accent: widget.accent,
              theme: widget.theme,
            ),
          );
        },
      ),
    );
  }
}

class _VaultVinylPainter extends CustomPainter {
  final double spin;
  final bool isPlaying;
  final Color accent;
  final StationeryTheme theme;

  const _VaultVinylPainter({
    required this.spin,
    required this.isPlaying,
    required this.accent,
    required this.theme,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerR = size.width * 0.45;
    final angle = spin * math.pi * 2;

    if (isPlaying) {
      canvas.drawCircle(
        center,
        outerR + 8,
        Paint()
          ..color = accent.withValues(alpha: 0.16)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
      );
    }

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);

    // Disc body with dark vinyl sheen
    canvas.drawCircle(
      Offset.zero,
      outerR,
      Paint()
        ..shader = const RadialGradient(
          colors: [
            Color(0xFF1F2433),
            Color(0xFF0E121B),
            Color(0xFF181D2B),
          ],
          stops: [0.0, 0.72, 1.0],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: outerR)),
    );

    // Concentric micro-grooves
    final groovePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85;
    for (int i = 1; i <= 7; i++) {
      final r = outerR * (0.42 + i * 0.075);
      groovePaint.color = i.isEven
          ? Colors.white.withValues(alpha: 0.07)
          : accent.withValues(alpha: 0.16);
      canvas.drawCircle(Offset.zero, r, groovePaint);
    }

    // Specular sweep arc so rotation is unmistakably visible
    canvas.drawArc(
      Rect.fromCircle(center: Offset.zero, radius: outerR * 0.78),
      -0.35,
      0.85,
      false,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.18)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawArc(
      Rect.fromCircle(center: Offset.zero, radius: outerR * 0.78),
      math.pi - 0.35,
      0.85,
      false,
      Paint()
        ..color = accent.withValues(alpha: 0.25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round,
    );

    // Inner vault seal label
    final labelR = outerR * 0.36;
    canvas.drawCircle(
      Offset.zero,
      labelR,
      Paint()
        ..shader = SweepGradient(
          colors: [
            accent,
            accent.withValues(alpha: 0.72),
            theme.primary,
            accent,
          ],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: labelR)),
    );
    canvas.drawCircle(
      Offset.zero,
      labelR * 0.24,
      Paint()..color = theme.cardBg,
    );
    canvas.restore();

    // Outer metallic rim
    canvas.drawCircle(
      center,
      outerR,
      Paint()
        ..color = accent.withValues(alpha: 0.4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    // Minimalist tonearm pivoting onto the disc when playing
    final pivot = Offset(size.width * 0.86, size.height * 0.16);
    final armTarget = isPlaying
        ? Offset(center.dx + outerR * 0.44, center.dy + outerR * 0.18)
        : Offset(size.width * 0.88, center.dy + outerR * 0.56);
    canvas.drawLine(
      pivot,
      armTarget,
      Paint()
        ..color = theme.text.withValues(alpha: 0.75)
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(pivot, 5, Paint()..color = theme.border);
    canvas.drawCircle(armTarget, 3.4, Paint()..color = accent);
  }

  @override
  bool shouldRepaint(covariant _VaultVinylPainter oldDelegate) {
    return oldDelegate.spin != spin ||
        oldDelegate.isPlaying != isPlaying ||
        oldDelegate.accent != accent;
  }
}

/// Enhanced scramble keypad button with particle burst animation on tap
class EnhancedScrambleKeyButton extends StatefulWidget {
  final int digit;
  final VoidCallback onTap;
  final StationeryTheme theme;
  final bool isScrambled;

  const EnhancedScrambleKeyButton({
    super.key,
    required this.digit,
    required this.onTap,
    required this.theme,
    this.isScrambled = true,
  });

  @override
  State<EnhancedScrambleKeyButton> createState() => _EnhancedScrambleKeyButtonState();
}

class _EnhancedScrambleKeyButtonState extends State<EnhancedScrambleKeyButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnimation;
  late final Animation<double> _rippleAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _scaleAnimation = Tween<double>(begin: 1.0, end: 0.92).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
    _rippleAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _animateTap() {
    _controller.forward().then((_) {
      _controller.reverse();
    });
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => _animateTap(),
      onTap: widget.onTap,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          return Transform.scale(
            scale: _scaleAnimation.value,
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    widget.theme.cardBg,
                    widget.isScrambled
                        ? widget.theme.primary.withValues(alpha: 0.08)
                        : widget.theme.cardBg,
                  ],
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: widget.theme.border.withValues(alpha: 0.6),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: widget.theme.primary.withValues(alpha: 0.12),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Stack(
                children: [
                  Center(
                    child: Text(
                      widget.digit.toString(),
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        color: widget.theme.text,
                      ),
                    ),
                  ),
                  // Ripple effect
                  if (_controller.value > 0.01)
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _RipplePainter(
                          progress: _rippleAnimation.value,
                          color: widget.theme.primary,
                        ),
                      ),
                    ),
                  // Scramble indicator
                  if (widget.isScrambled)
                    Positioned(
                      top: 4,
                      right: 4,
                      child: Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: widget.theme.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _RipplePainter extends CustomPainter {
  final double progress;
  final Color color;

  _RipplePainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = size.width * 0.6;
    final radius = maxRadius * progress;
    final alpha = (1.0 - progress).clamp(0.0, 1.0);
    
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = color.withValues(alpha: alpha * 0.4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
  }

  @override
  bool shouldRepaint(covariant _RipplePainter old) => old.progress != progress;
}

/// Enhanced category card with gradient background and animated icon
class EnhancedCategoryCard extends StatefulWidget {
  final VaultCategory category;
  final int count;
  final String sizeLabel;
  final StationeryTheme theme;
  final VoidCallback onTap;
  final bool isSelected;

  const EnhancedCategoryCard({
    super.key,
    required this.category,
    required this.count,
    required this.sizeLabel,
    required this.theme,
    required this.onTap,
    this.isSelected = false,
  });

  @override
  State<EnhancedCategoryCard> createState() => _EnhancedCategoryCardState();
}

class _EnhancedCategoryCardState extends State<EnhancedCategoryCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _glowAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat(reverse: true);
    _glowAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.category.accentColor(widget.theme);
    
    return AnimatedBuilder(
      animation: _glowAnimation,
      builder: (context, child) {
        return GestureDetector(
          onTap: widget.onTap,
          child: Container(
            width: 100,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  accent.withValues(alpha: widget.isSelected ? 0.25 : 0.12),
                  accent.withValues(alpha: widget.isSelected ? 0.15 : 0.06),
                  widget.theme.cardBg,
                ],
                stops: const [0.0, 0.5, 1.0],
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: widget.isSelected
                    ? accent
                    : accent.withValues(alpha: 0.4),
                width: widget.isSelected ? 2.5 : 1.5,
              ),
              boxShadow: [
                if (widget.isSelected)
                  BoxShadow(
                    color: accent.withValues(alpha: 0.3 + 0.2 * _glowAnimation.value),
                    blurRadius: 20,
                    offset: const Offset(0, 4),
                  ),
                BoxShadow(
                  color: widget.theme.border.withValues(alpha: 0.2),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: VaultCategoryArtIcon(
                          category: widget.category,
                          theme: widget.theme,
                          size: 22,
                          selected: widget.isSelected,
                        ),
                      ),
                      const Spacer(),
                      if (widget.count > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: accent,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            widget.count.toString(),
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    widget.category.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: widget.theme.text,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    widget.sizeLabel,
                    maxLines: 1,
                    style: GoogleFonts.robotoMono(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: accent,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Enhanced security badge with animated shield and status indicators
class SecurityBadgeWidget extends StatefulWidget {
  final bool isLocked;
  final bool biometricEnabled;
  final bool scrambleEnabled;
  final StationeryTheme theme;

  const SecurityBadgeWidget({
    super.key,
    required this.isLocked,
    required this.biometricEnabled,
    required this.scrambleEnabled,
    required this.theme,
  });

  @override
  State<SecurityBadgeWidget> createState() => _SecurityBadgeWidgetState();
}

class _SecurityBadgeWidgetState extends State<SecurityBadgeWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat(reverse: true);
    _pulseAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.isLocked 
        ? const Color(0xFF10B981) 
        : const Color(0xFFF43F5E);
    
    return AnimatedBuilder(
      animation: _pulseAnimation,
      builder: (context, child) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                accent.withValues(alpha: 0.15 + 0.1 * _pulseAnimation.value),
                accent.withValues(alpha: 0.08),
                widget.theme.cardBg,
              ],
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: accent.withValues(alpha: 0.5),
              width: 1.5,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                widget.isLocked ? Icons.lock_rounded : Icons.lock_open_rounded,
                color: accent,
                size: 20,
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.isLocked ? 'SECURE' : 'UNLOCKED',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: accent,
                      letterSpacing: 1.2,
                    ),
                  ),
                  Row(
                    children: [
                      if (widget.biometricEnabled)
                        _SecurityDot(
                          icon: Icons.fingerprint_rounded,
                          color: const Color(0xFF8B5CF6),
                          theme: widget.theme,
                        ),
                      if (widget.scrambleEnabled)
                        _SecurityDot(
                          icon: Icons.shuffle_rounded,
                          color: const Color(0xFF0EA5E9),
                          theme: widget.theme,
                        ),
                      _SecurityDot(
                        icon: Icons.enhanced_encryption_rounded,
                        color: const Color(0xFFF59E0B),
                        theme: widget.theme,
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SecurityDot extends StatelessWidget {
  final IconData icon;
  final Color color;
  final StationeryTheme theme;

  const _SecurityDot({
    required this.icon,
    required this.color,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Icon(
        icon,
        color: color,
        size: 12,
      ),
    );
  }
}

/// Enhanced intruder alert banner with animated warning
class IntruderAlertBanner extends StatefulWidget {
  final int intruderCount;
  final StationeryTheme theme;
  final VoidCallback onDismiss;

  const IntruderAlertBanner({
    super.key,
    required this.intruderCount,
    required this.theme,
    required this.onDismiss,
  });

  @override
  State<IntruderAlertBanner> createState() => _IntruderAlertBannerState();
}

class _IntruderAlertBannerState extends State<IntruderAlertBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _slideAnimation;
  late final Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _slideAnimation = Tween<double>(begin: -1.0, end: 0.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutBack),
    );
    _pulseAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _slideAnimation,
      builder: (context, child) {
        return Transform.translate(
          offset: Offset(0, _slideAnimation.value * 100),
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  const Color(0xFFF43F5E).withValues(alpha: 0.2),
                  const Color(0xFFF43F5E).withValues(alpha: 0.1),
                  widget.theme.cardBg,
                ],
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: const Color(0xFFF43F5E).withValues(alpha: 0.5),
                width: 1.5,
              ),
            ),
            child: Row(
              children: [
                AnimatedBuilder(
                  animation: _pulseAnimation,
                  builder: (context, child) {
                    return Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF43F5E).withValues(
                          alpha: 0.2 + 0.1 * _pulseAnimation.value,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.warning_rounded,
                        color: Color(0xFFF43F5E),
                        size: 24,
                      ),
                    );
                  },
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Security Alert',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFFF43F5E),
                        ),
                      ),
                      Text(
                        '${widget.intruderCount} failed attempt${widget.intruderCount == 1 ? '' : 's'} detected',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          color: widget.theme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: widget.onDismiss,
                  icon: Icon(
                    Icons.close_rounded,
                    color: widget.theme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
