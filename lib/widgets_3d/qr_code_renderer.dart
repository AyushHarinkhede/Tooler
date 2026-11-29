import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:qr/qr.dart';

enum QrModuleShape {
  square,
  rounded,
  dots,
  diamond,
}

extension QrModuleShapeX on QrModuleShape {
  String get label {
    switch (this) {
      case QrModuleShape.square:
        return 'Classic';
      case QrModuleShape.rounded:
        return 'Rounded';
      case QrModuleShape.dots:
        return 'Dots';
      case QrModuleShape.diamond:
        return 'Diamond';
    }
  }
}

enum QrCenterLogoPreset {
  none,
  tooler,
  link,
  wifi,
  upi,
  contact,
  event,
  star,
  heart,
  shield,
  customImage,
}

extension QrCenterLogoPresetX on QrCenterLogoPreset {
  String get label {
    switch (this) {
      case QrCenterLogoPreset.none:
        return 'None';
      case QrCenterLogoPreset.tooler:
        return 'Tooler';
      case QrCenterLogoPreset.link:
        return 'Link';
      case QrCenterLogoPreset.wifi:
        return 'Wi-Fi';
      case QrCenterLogoPreset.upi:
        return 'UPI';
      case QrCenterLogoPreset.contact:
        return 'Contact';
      case QrCenterLogoPreset.event:
        return 'Event';
      case QrCenterLogoPreset.star:
        return 'Star';
      case QrCenterLogoPreset.heart:
        return 'Heart';
      case QrCenterLogoPreset.shield:
        return 'Shield';
      case QrCenterLogoPreset.customImage:
        return 'Photo';
    }
  }
}

class QrStyleConfig {
  final Color foregroundColor;
  final Color backgroundColor;
  final QrModuleShape moduleShape;
  final QrCenterLogoPreset centerLogo;
  final String? customLogoPath;
  final int exportResolution;

  const QrStyleConfig({
    this.foregroundColor = const Color(0xFF111827),
    this.backgroundColor = Colors.white,
    this.moduleShape = QrModuleShape.rounded,
    this.centerLogo = QrCenterLogoPreset.none,
    this.customLogoPath,
    this.exportResolution = 1024,
  });

  bool get hasCenterLogo =>
      centerLogo != QrCenterLogoPreset.none &&
      (centerLogo != QrCenterLogoPreset.customImage ||
          (customLogoPath?.isNotEmpty ?? false));

  QrStyleConfig copyWith({
    Color? foregroundColor,
    Color? backgroundColor,
    QrModuleShape? moduleShape,
    QrCenterLogoPreset? centerLogo,
    String? customLogoPath,
    bool clearCustomLogoPath = false,
    int? exportResolution,
  }) {
    return QrStyleConfig(
      foregroundColor: foregroundColor ?? this.foregroundColor,
      backgroundColor: backgroundColor ?? this.backgroundColor,
      moduleShape: moduleShape ?? this.moduleShape,
      centerLogo: centerLogo ?? this.centerLogo,
      customLogoPath: clearCustomLogoPath
          ? null
          : (customLogoPath ?? this.customLogoPath),
      exportResolution: exportResolution ?? this.exportResolution,
    );
  }
}

/// Builds a [QrImage] matrix from [data], automatically upgrading to High (~30%)
/// error correction whenever a center logo is active so codes remain reliable.
QrImage? buildQrMatrix(String data, QrStyleConfig style) {
  if (data.trim().isEmpty) return null;
  try {
    final ecc = style.hasCenterLogo
        ? QrErrorCorrectLevel.high
        : QrErrorCorrectLevel.medium;
    final code = QrCode(
      payload: QrPayload.fromString(data),
      errorCorrectLevel: ecc,
    );
    return QrImage(code);
  } catch (_) {
    try {
      final code = QrCode(
        payload: QrPayload.fromString(data),
        errorCorrectLevel: QrErrorCorrectLevel.low,
      );
      return QrImage(code);
    } catch (_) {
      return null;
    }
  }
}

/// Renders a high-resolution PNG byte buffer of the styled QR code (up to 4096px)
/// including colors, module shapes, vector center emblem, or imported gallery logo.
Future<Uint8List?> renderStyledQrPngBytes({
  required String data,
  required QrStyleConfig style,
  ui.Image? customLogoImage,
}) async {
  final qrImage = buildQrMatrix(data, style);
  if (qrImage == null) return null;

  ui.Image? loadedCustom = customLogoImage;
  if (loadedCustom == null &&
      style.centerLogo == QrCenterLogoPreset.customImage &&
      (style.customLogoPath?.isNotEmpty ?? false)) {
    loadedCustom = await decodeUiImageFromFile(style.customLogoPath!);
  }

  final sizePx = style.exportResolution.clamp(256, 4096);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(
    recorder,
    Rect.fromLTWH(0, 0, sizePx.toDouble(), sizePx.toDouble()),
  );
  StyledQrPainter(
    qrImage: qrImage,
    style: style,
    customLogoImage: loadedCustom,
  ).paint(canvas, Size(sizePx.toDouble(), sizePx.toDouble()));

  final picture = recorder.endRecording();
  final uiImage = await picture.toImage(sizePx, sizePx);
  final byteData = await uiImage.toByteData(format: ui.ImageByteFormat.png);
  uiImage.dispose();
  return byteData?.buffer.asUint8List();
}

Future<ui.Image?> decodeUiImageFromFile(String path) async {
  try {
    final file = File(path);
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 512,
      targetHeight: 512,
    );
    final frame = await codec.getNextFrame();
    return frame.image;
  } catch (_) {
    return null;
  }
}

class StyledQrPreviewWidget extends StatefulWidget {
  final String data;
  final QrStyleConfig style;
  final double size;

  const StyledQrPreviewWidget({
    super.key,
    required this.data,
    required this.style,
    this.size = 210,
  });

  @override
  State<StyledQrPreviewWidget> createState() => _StyledQrPreviewWidgetState();
}

class _StyledQrPreviewWidgetState extends State<StyledQrPreviewWidget> {
  ui.Image? _decodedLogo;
  String? _loadedPath;

  @override
  void initState() {
    super.initState();
    _syncLogoImage();
  }

  @override
  void didUpdateWidget(covariant StyledQrPreviewWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.style.customLogoPath != widget.style.customLogoPath ||
        oldWidget.style.centerLogo != widget.style.centerLogo) {
      _syncLogoImage();
    }
  }

  Future<void> _syncLogoImage() async {
    final path = widget.style.customLogoPath;
    if (widget.style.centerLogo != QrCenterLogoPreset.customImage ||
        path == null ||
        path.isEmpty) {
      if (_decodedLogo != null && mounted) {
        setState(() {
          _decodedLogo = null;
          _loadedPath = null;
        });
      }
      return;
    }
    if (_loadedPath == path && _decodedLogo != null) return;
    final img = await decodeUiImageFromFile(path);
    if (mounted && widget.style.customLogoPath == path) {
      setState(() {
        _decodedLogo = img;
        _loadedPath = path;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final matrix = buildQrMatrix(widget.data, widget.style);
    if (matrix == null) {
      return const SizedBox.shrink();
    }
    return Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        color: widget.style.backgroundColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: widget.style.foregroundColor.withValues(alpha: 0.14),
          width: 1.5,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: CustomPaint(
        size: Size(widget.size, widget.size),
        painter: StyledQrPainter(
          qrImage: matrix,
          style: widget.style,
          customLogoImage: _decodedLogo,
        ),
      ),
    );
  }
}

class StyledQrPainter extends CustomPainter {
  final QrImage qrImage;
  final QrStyleConfig style;
  final ui.Image? customLogoImage;

  const StyledQrPainter({
    required this.qrImage,
    required this.style,
    this.customLogoImage,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    final bgPaint = Paint()..color = style.backgroundColor;
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), bgPaint);

    final count = qrImage.moduleCount;
    const quietModules = 2.4;
    final totalUnits = count + quietModules * 2;
    final cell = side / totalUnits;
    final originX = (size.width - side) / 2 + quietModules * cell;
    final originY = (size.height - side) / 2 + quietModules * cell;

    final fgPaint = Paint()
      ..color = style.foregroundColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    final bool hasLogo = style.hasCenterLogo;
    final double logoBoxModules = count * 0.23;
    final double centerModule = count / 2.0;
    final double clearHalf = logoBoxModules / 2.0 + 0.55;

    bool isInFinder(int r, int c) {
      final topLeft = r < 7 && c < 7;
      final topRight = r < 7 && c >= count - 7;
      final bottomLeft = r >= count - 7 && c < 7;
      return topLeft || topRight || bottomLeft;
    }

    bool isInCenterClear(int r, int c) {
      if (!hasLogo) return false;
      final dr = (r + 0.5 - centerModule).abs();
      final dc = (c + 0.5 - centerModule).abs();
      return dr < clearHalf && dc < clearHalf;
    }

    // Draw Styled Data Modules
    for (int r = 0; r < count; r++) {
      for (int c = 0; c < count; c++) {
        if (!qrImage.isDark(r, c)) continue;
        if (isInFinder(r, c)) continue;
        if (isInCenterClear(r, c)) continue;

        final x = originX + c * cell;
        final y = originY + r * cell;
        switch (style.moduleShape) {
          case QrModuleShape.square:
            canvas.drawRect(
              Rect.fromLTWH(x, y, cell + 0.25, cell + 0.25),
              fgPaint,
            );
            break;
          case QrModuleShape.rounded:
            canvas.drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromLTWH(x + cell * 0.06, y + cell * 0.06, cell * 0.88, cell * 0.88),
                Radius.circular(cell * 0.30),
              ),
              fgPaint,
            );
            break;
          case QrModuleShape.dots:
            canvas.drawCircle(
              Offset(x + cell * 0.5, y + cell * 0.5),
              cell * 0.42,
              fgPaint,
            );
            break;
          case QrModuleShape.diamond:
            final cx = x + cell * 0.5;
            final cy = y + cell * 0.5;
            final half = cell * 0.48;
            final path = Path()
              ..moveTo(cx, cy - half)
              ..lineTo(cx + half, cy)
              ..lineTo(cx, cy + half)
              ..lineTo(cx - half, cy)
              ..close();
            canvas.drawPath(path, fgPaint);
            break;
        }
      }
    }

    // Draw 3 Finder Corner Patterns
    _drawFinder(canvas, originX, originY, cell, fgPaint, bgPaint);
    _drawFinder(canvas, originX + (count - 7) * cell, originY, cell, fgPaint, bgPaint);
    _drawFinder(canvas, originX, originY + (count - 7) * cell, cell, fgPaint, bgPaint);

    // Draw Center Logo / Emblem inside a clean halo badge
    if (hasLogo) {
      final boxSide = logoBoxModules * cell;
      final cx = size.width / 2;
      final cy = size.height / 2;
      final badgeRect = Rect.fromCenter(
        center: Offset(cx, cy),
        width: boxSide,
        height: boxSide,
      );
      final badgeRadius = Radius.circular(boxSide * 0.26);

      canvas.drawRRect(
        RRect.fromRectAndRadius(badgeRect.inflate(cell * 0.22), badgeRadius),
        bgPaint,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(badgeRect, badgeRadius),
        Paint()
          ..color = style.foregroundColor.withValues(alpha: 0.14)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.2, cell * 0.22),
      );

      if (style.centerLogo == QrCenterLogoPreset.customImage &&
          customLogoImage != null) {
        final inner = badgeRect.deflate(boxSide * 0.1);
        canvas.save();
        canvas.clipRRect(RRect.fromRectAndRadius(inner, Radius.circular(boxSide * 0.18)));
        paintImage(
          canvas: canvas,
          rect: inner,
          image: customLogoImage!,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.high,
        );
        canvas.restore();
      } else {
        _drawVectorCenterEmblem(canvas, badgeRect, style.centerLogo, style.foregroundColor, style.backgroundColor);
      }
    }
  }

  void _drawFinder(
    Canvas canvas,
    double x,
    double y,
    double cell,
    Paint fg,
    Paint bg,
  ) {
    final outerRect = Rect.fromLTWH(x, y, cell * 7, cell * 7);
    final innerCut = Rect.fromLTWH(x + cell, y + cell, cell * 5, cell * 5);
    final coreRect = Rect.fromLTWH(x + cell * 2, y + cell * 2, cell * 3, cell * 3);

    switch (style.moduleShape) {
      case QrModuleShape.square:
        canvas.drawRect(outerRect, fg);
        canvas.drawRect(innerCut, bg);
        canvas.drawRect(coreRect, fg);
        break;
      case QrModuleShape.rounded:
      case QrModuleShape.diamond:
        canvas.drawRRect(
          RRect.fromRectAndRadius(outerRect, Radius.circular(cell * 1.8)),
          fg,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(innerCut, Radius.circular(cell * 1.2)),
          bg,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(coreRect, Radius.circular(cell * 0.9)),
          fg,
        );
        break;
      case QrModuleShape.dots:
        canvas.drawRRect(
          RRect.fromRectAndRadius(outerRect, Radius.circular(cell * 3.5)),
          fg,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(innerCut, Radius.circular(cell * 2.5)),
          bg,
        );
        canvas.drawCircle(coreRect.center, cell * 1.5, fg);
        break;
    }
  }

  void _drawVectorCenterEmblem(
    Canvas canvas,
    Rect rect,
    QrCenterLogoPreset preset,
    Color fg,
    Color bg,
  ) {
    final fillCircle = Paint()
      ..color = fg
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    final emblemRect = rect.deflate(rect.width * 0.08);
    canvas.drawRRect(
      RRect.fromRectAndRadius(emblemRect, Radius.circular(emblemRect.width * 0.24)),
      fillCircle,
    );

    final stroke = Paint()
      ..color = bg
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.8, emblemRect.width * 0.09)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    final solidBg = Paint()
      ..color = bg
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    final cx = emblemRect.center.dx;
    final cy = emblemRect.center.dy;
    final r = emblemRect.width * 0.30;

    switch (preset) {
      case QrCenterLogoPreset.tooler:
        canvas.drawLine(Offset(cx - r * 0.75, cy - r * 0.55), Offset(cx + r * 0.75, cy - r * 0.55), stroke);
        canvas.drawLine(Offset(cx, cy - r * 0.55), Offset(cx, cy + r * 0.72), stroke);
        break;
      case QrCenterLogoPreset.link:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(cx - r * 0.22, cy + r * 0.12), width: r * 0.9, height: r * 0.55),
            Radius.circular(r * 0.28),
          ),
          stroke,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(cx + r * 0.22, cy - r * 0.12), width: r * 0.9, height: r * 0.55),
            Radius.circular(r * 0.28),
          ),
          stroke,
        );
        break;
      case QrCenterLogoPreset.wifi:
        canvas.drawArc(
          Rect.fromCenter(center: Offset(cx, cy + r * 0.35), width: r * 1.7, height: r * 1.7),
          math.pi * 1.22,
          math.pi * 0.56,
          false,
          stroke,
        );
        canvas.drawArc(
          Rect.fromCenter(center: Offset(cx, cy + r * 0.35), width: r * 1.0, height: r * 1.0),
          math.pi * 1.22,
          math.pi * 0.56,
          false,
          stroke,
        );
        canvas.drawCircle(Offset(cx, cy + r * 0.52), r * 0.14, solidBg);
        break;
      case QrCenterLogoPreset.upi:
        final p = Path()
          ..moveTo(cx - r * 0.55, cy - r * 0.65)
          ..lineTo(cx + r * 0.55, cy - r * 0.65)
          ..moveTo(cx - r * 0.55, cy - r * 0.20)
          ..lineTo(cx + r * 0.55, cy - r * 0.20)
          ..moveTo(cx - r * 0.10, cy - r * 0.65)
          ..quadraticBezierTo(cx + r * 0.50, cy - r * 0.42, cx - r * 0.35, cy + r * 0.15)
          ..lineTo(cx + r * 0.45, cy + r * 0.72);
        canvas.drawPath(p, stroke);
        break;
      case QrCenterLogoPreset.contact:
        canvas.drawCircle(Offset(cx, cy - r * 0.28), r * 0.32, stroke);
        canvas.drawArc(
          Rect.fromCenter(center: Offset(cx, cy + r * 0.72), width: r * 1.35, height: r * 0.95),
          math.pi,
          math.pi,
          false,
          stroke,
        );
        break;
      case QrCenterLogoPreset.event:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(cx, cy + r * 0.08), width: r * 1.35, height: r * 1.25),
            Radius.circular(r * 0.22),
          ),
          stroke,
        );
        canvas.drawLine(Offset(cx - r * 0.65, cy - r * 0.15), Offset(cx + r * 0.65, cy - r * 0.15), stroke);
        break;
      case QrCenterLogoPreset.star:
        final star = Path();
        for (int i = 0; i < 10; i++) {
          final rad = i.isEven ? r * 0.92 : r * 0.42;
          final ang = -math.pi / 2 + i * math.pi / 5;
          final pt = Offset(cx + rad * math.cos(ang), cy + rad * math.sin(ang));
          if (i == 0) {
            star.moveTo(pt.dx, pt.dy);
          } else {
            star.lineTo(pt.dx, pt.dy);
          }
        }
        star.close();
        canvas.drawPath(star, solidBg);
        break;
      case QrCenterLogoPreset.heart:
        final heart = Path()
          ..moveTo(cx, cy + r * 0.72)
          ..cubicTo(cx - r * 1.1, cy + r * 0.05, cx - r * 0.95, cy - r * 0.75, cx, cy - r * 0.25)
          ..cubicTo(cx + r * 0.95, cy - r * 0.75, cx + r * 1.1, cy + r * 0.05, cx, cy + r * 0.72);
        canvas.drawPath(heart, solidBg);
        break;
      case QrCenterLogoPreset.shield:
        final shield = Path()
          ..moveTo(cx, cy - r * 0.85)
          ..lineTo(cx + r * 0.72, cy - r * 0.50)
          ..lineTo(cx + r * 0.62, cy + r * 0.20)
          ..quadraticBezierTo(cx, cy + r * 0.85, cx, cy + r * 0.85)
          ..quadraticBezierTo(cx, cy + r * 0.85, cx - r * 0.62, cy + r * 0.20)
          ..lineTo(cx - r * 0.72, cy - r * 0.50)
          ..close();
        canvas.drawPath(shield, stroke);
        break;
      case QrCenterLogoPreset.none:
      case QrCenterLogoPreset.customImage:
        break;
    }
  }

  @override
  bool shouldRepaint(covariant StyledQrPainter oldDelegate) =>
      oldDelegate.qrImage != qrImage ||
      oldDelegate.style.foregroundColor != style.foregroundColor ||
      oldDelegate.style.backgroundColor != style.backgroundColor ||
      oldDelegate.style.moduleShape != style.moduleShape ||
      oldDelegate.style.centerLogo != style.centerLogo ||
      oldDelegate.style.customLogoPath != style.customLogoPath ||
      oldDelegate.customLogoImage != customLogoImage;
}
