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
  fluid,
  bars,
  star,
  hexagon,
  plusCross,
  clover,
  ringDots,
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
      case QrModuleShape.fluid:
        return 'Fluid';
      case QrModuleShape.bars:
        return 'Bars';
      case QrModuleShape.star:
        return 'Sparkle';
      case QrModuleShape.hexagon:
        return 'Hex';
      case QrModuleShape.plusCross:
        return 'Cross';
      case QrModuleShape.clover:
        return 'Clover';
      case QrModuleShape.ringDots:
        return 'Rings';
    }
  }
}

enum QrEyeStyle {
  square,
  rounded,
  circle,
  leaf,
  haloDot,
  shield,
  petal,
}

extension QrEyeStyleX on QrEyeStyle {
  String get label {
    switch (this) {
      case QrEyeStyle.square:
        return 'Square';
      case QrEyeStyle.rounded:
        return 'Rounded';
      case QrEyeStyle.circle:
        return 'Circle';
      case QrEyeStyle.leaf:
        return 'Leaf';
      case QrEyeStyle.haloDot:
        return 'Halo';
      case QrEyeStyle.shield:
        return 'Shield';
      case QrEyeStyle.petal:
        return 'Petal';
    }
  }
}

enum QrFrameStyle {
  none,
  cleanBorder,
  scanMe,
  badgeCard,
  topBanner,
  cornerBrackets,
}

extension QrFrameStyleX on QrFrameStyle {
  String get label {
    switch (this) {
      case QrFrameStyle.none:
        return 'None';
      case QrFrameStyle.cleanBorder:
        return 'Framed';
      case QrFrameStyle.scanMe:
        return 'Scan Me';
      case QrFrameStyle.badgeCard:
        return 'Poster';
      case QrFrameStyle.topBanner:
        return 'Top Tag';
      case QrFrameStyle.cornerBrackets:
        return 'Brackets';
    }
  }
}

enum QrGradientDirection {
  diagonal,
  vertical,
  horizontal,
  radial,
}

extension QrGradientDirectionX on QrGradientDirection {
  String get label {
    switch (this) {
      case QrGradientDirection.diagonal:
        return 'Diagonal';
      case QrGradientDirection.vertical:
        return 'Vertical';
      case QrGradientDirection.horizontal:
        return 'Horizontal';
      case QrGradientDirection.radial:
        return 'Radial';
    }
  }
}

class QrThemePreset {
  final String id;
  final String name;
  final Color fg;
  final Color? fgGradient;
  final Color bg;
  final Color? eyeColor;
  final QrModuleShape shape;
  final QrEyeStyle eyeStyle;
  final QrFrameStyle frameStyle;

  const QrThemePreset({
    required this.id,
    required this.name,
    required this.fg,
    this.fgGradient,
    required this.bg,
    this.eyeColor,
    required this.shape,
    required this.eyeStyle,
    this.frameStyle = QrFrameStyle.none,
  });

  static const List<QrThemePreset> presets = [
    QrThemePreset(
      id: 'classic',
      name: 'Classic Ink',
      fg: Color(0xFF111827),
      bg: Colors.white,
      shape: QrModuleShape.rounded,
      eyeStyle: QrEyeStyle.rounded,
    ),
    QrThemePreset(
      id: 'sunset_coral',
      name: 'Sunset Coral',
      fg: Color(0xFFE11D48),
      fgGradient: Color(0xFFF59E0B),
      bg: Color(0xFFFFFBF5),
      eyeColor: Color(0xFFBE123C),
      shape: QrModuleShape.fluid,
      eyeStyle: QrEyeStyle.leaf,
      frameStyle: QrFrameStyle.cleanBorder,
    ),
    QrThemePreset(
      id: 'midnight_neon',
      name: 'Midnight Neon',
      fg: Color(0xFF38BDF8),
      fgGradient: Color(0xFF818CF8),
      bg: Color(0xFF0B1120),
      eyeColor: Color(0xFF22D3EE),
      shape: QrModuleShape.dots,
      eyeStyle: QrEyeStyle.circle,
      frameStyle: QrFrameStyle.cleanBorder,
    ),
    QrThemePreset(
      id: 'emerald_mint',
      name: 'Emerald Mint',
      fg: Color(0xFF047857),
      fgGradient: Color(0xFF0D9488),
      bg: Color(0xFFECFDF5),
      eyeColor: Color(0xFF065F46),
      shape: QrModuleShape.fluid,
      eyeStyle: QrEyeStyle.leaf,
    ),
    QrThemePreset(
      id: 'royal_indigo',
      name: 'Royal Indigo',
      fg: Color(0xFF4F46E5),
      fgGradient: Color(0xFF9333EA),
      bg: Color(0xFFF5F3FF),
      eyeColor: Color(0xFF4338CA),
      shape: QrModuleShape.rounded,
      eyeStyle: QrEyeStyle.rounded,
    ),
    QrThemePreset(
      id: 'gold_luxe',
      name: 'Gold Luxe',
      fg: Color(0xFFFBBF24),
      fgGradient: Color(0xFFD97706),
      bg: Color(0xFF111827),
      eyeColor: Color(0xFFF59E0B),
      shape: QrModuleShape.diamond,
      eyeStyle: QrEyeStyle.leaf,
      frameStyle: QrFrameStyle.cleanBorder,
    ),
    QrThemePreset(
      id: 'cyber_rose',
      name: 'Cyber Rose',
      fg: Color(0xFFFB7185),
      fgGradient: Color(0xFFC084FC),
      bg: Color(0xFF0F172A),
      eyeColor: Color(0xFFF43F5E),
      shape: QrModuleShape.bars,
      eyeStyle: QrEyeStyle.rounded,
      frameStyle: QrFrameStyle.scanMe,
    ),
    QrThemePreset(
      id: 'oceanic',
      name: 'Ocean Breeze',
      fg: Color(0xFF0284C7),
      fgGradient: Color(0xFF06B6D4),
      bg: Color(0xFFF0F9FF),
      eyeColor: Color(0xFF0369A1),
      shape: QrModuleShape.hexagon,
      eyeStyle: QrEyeStyle.circle,
    ),
    QrThemePreset(
      id: 'aurora_glow',
      name: 'Aurora Glow',
      fg: Color(0xFF0EA5E9),
      fgGradient: Color(0xFF10B981),
      bg: Color(0xFF06131F),
      eyeColor: Color(0xFF34D399),
      shape: QrModuleShape.fluid,
      eyeStyle: QrEyeStyle.haloDot,
      frameStyle: QrFrameStyle.cornerBrackets,
    ),
    QrThemePreset(
      id: 'tokyo_pop',
      name: 'Tokyo Neon',
      fg: Color(0xFFEC4899),
      fgGradient: Color(0xFF3B82F6),
      bg: Color(0xFF09090B),
      eyeColor: Color(0xFFF472B6),
      shape: QrModuleShape.dots,
      eyeStyle: QrEyeStyle.circle,
      frameStyle: QrFrameStyle.scanMe,
    ),
    QrThemePreset(
      id: 'lavender_dream',
      name: 'Lavender Mist',
      fg: Color(0xFF7E22CE),
      fgGradient: Color(0xFFEC4899),
      bg: Color(0xFFFAF5FF),
      eyeColor: Color(0xFF6B21A8),
      shape: QrModuleShape.clover,
      eyeStyle: QrEyeStyle.petal,
      frameStyle: QrFrameStyle.cleanBorder,
    ),
    QrThemePreset(
      id: 'cyber_mint',
      name: 'Cyber Mint',
      fg: Color(0xFF00F5D4),
      fgGradient: Color(0xFF38BDF8),
      bg: Color(0xFF030712),
      eyeColor: Color(0xFF2DD4BF),
      shape: QrModuleShape.ringDots,
      eyeStyle: QrEyeStyle.shield,
      frameStyle: QrFrameStyle.badgeCard,
    ),
    QrThemePreset(
      id: 'terracotta',
      name: 'Terracotta Sun',
      fg: Color(0xFFC2410C),
      fgGradient: Color(0xFFE11D48),
      bg: Color(0xFFFFF7ED),
      eyeColor: Color(0xFF9A3412),
      shape: QrModuleShape.diamond,
      eyeStyle: QrEyeStyle.leaf,
      frameStyle: QrFrameStyle.topBanner,
    ),
    QrThemePreset(
      id: 'obsidian_slate',
      name: 'Obsidian Pro',
      fg: Color(0xFFF8FAFC),
      fgGradient: Color(0xFF94A3B8),
      bg: Color(0xFF0F172A),
      eyeColor: Color(0xFFE2E8F0),
      shape: QrModuleShape.rounded,
      eyeStyle: QrEyeStyle.square,
      frameStyle: QrFrameStyle.cornerBrackets,
    ),
    QrThemePreset(
      id: 'matcha_zen',
      name: 'Matcha Zen',
      fg: Color(0xFF3F6212),
      fgGradient: Color(0xFF65A30D),
      bg: Color(0xFFF7FEE7),
      eyeColor: Color(0xFF365314),
      shape: QrModuleShape.fluid,
      eyeStyle: QrEyeStyle.circle,
    ),
    QrThemePreset(
      id: 'sakura_blossom',
      name: 'Sakura Silk',
      fg: Color(0xFFBE185D),
      fgGradient: Color(0xFFFB7185),
      bg: Color(0xFFFFF1F2),
      eyeColor: Color(0xFF9D174D),
      shape: QrModuleShape.plusCross,
      eyeStyle: QrEyeStyle.petal,
      frameStyle: QrFrameStyle.cleanBorder,
    ),
  ];
}

enum QrCenterLogoPreset {
  none,
  tooler,
  link,
  wifi,
  upi,
  contact,
  event,
  whatsapp,
  phone,
  email,
  location,
  music,
  shop,
  bolt,
  crown,
  globe,
  camera,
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
      case QrCenterLogoPreset.whatsapp:
        return 'WhatsApp';
      case QrCenterLogoPreset.phone:
        return 'Call';
      case QrCenterLogoPreset.email:
        return 'Email';
      case QrCenterLogoPreset.location:
        return 'Location';
      case QrCenterLogoPreset.music:
        return 'Music';
      case QrCenterLogoPreset.shop:
        return 'Shop';
      case QrCenterLogoPreset.bolt:
        return 'Bolt';
      case QrCenterLogoPreset.crown:
        return 'VIP';
      case QrCenterLogoPreset.globe:
        return 'Web';
      case QrCenterLogoPreset.camera:
        return 'Camera';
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

  IconData get previewIcon {
    switch (this) {
      case QrCenterLogoPreset.none:
        return Icons.block_rounded;
      case QrCenterLogoPreset.tooler:
        return Icons.qr_code_2_rounded;
      case QrCenterLogoPreset.link:
        return Icons.link_rounded;
      case QrCenterLogoPreset.wifi:
        return Icons.wifi_rounded;
      case QrCenterLogoPreset.upi:
        return Icons.currency_rupee_rounded;
      case QrCenterLogoPreset.contact:
        return Icons.person_rounded;
      case QrCenterLogoPreset.event:
        return Icons.event_rounded;
      case QrCenterLogoPreset.whatsapp:
        return Icons.chat_bubble_rounded;
      case QrCenterLogoPreset.phone:
        return Icons.call_rounded;
      case QrCenterLogoPreset.email:
        return Icons.mail_rounded;
      case QrCenterLogoPreset.location:
        return Icons.location_on_rounded;
      case QrCenterLogoPreset.music:
        return Icons.music_note_rounded;
      case QrCenterLogoPreset.shop:
        return Icons.shopping_bag_rounded;
      case QrCenterLogoPreset.bolt:
        return Icons.bolt_rounded;
      case QrCenterLogoPreset.crown:
        return Icons.workspace_premium_rounded;
      case QrCenterLogoPreset.globe:
        return Icons.public_rounded;
      case QrCenterLogoPreset.camera:
        return Icons.photo_camera_rounded;
      case QrCenterLogoPreset.star:
        return Icons.star_rounded;
      case QrCenterLogoPreset.heart:
        return Icons.favorite_rounded;
      case QrCenterLogoPreset.shield:
        return Icons.verified_user_rounded;
      case QrCenterLogoPreset.customImage:
        return Icons.image_rounded;
    }
  }
}

class QrStyleConfig {
  final Color foregroundColor;
  final Color? foregroundGradientColor;
  final QrGradientDirection gradientDirection;
  final Color backgroundColor;
  final Color? eyeColor;
  final QrModuleShape moduleShape;
  final QrEyeStyle eyeStyle;
  final QrFrameStyle frameStyle;
  final String frameLabel;
  final String? activeThemeId;
  final QrCenterLogoPreset centerLogo;
  final String? customLogoPath;
  final int exportResolution;

  const QrStyleConfig({
    this.foregroundColor = const Color(0xFF111827),
    this.foregroundGradientColor,
    this.gradientDirection = QrGradientDirection.diagonal,
    this.backgroundColor = Colors.white,
    this.eyeColor,
    this.moduleShape = QrModuleShape.rounded,
    this.eyeStyle = QrEyeStyle.rounded,
    this.frameStyle = QrFrameStyle.none,
    this.frameLabel = 'SCAN ME',
    this.activeThemeId = 'classic',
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
    Color? foregroundGradientColor,
    bool clearForegroundGradient = false,
    QrGradientDirection? gradientDirection,
    Color? backgroundColor,
    Color? eyeColor,
    bool clearEyeColor = false,
    QrModuleShape? moduleShape,
    QrEyeStyle? eyeStyle,
    QrFrameStyle? frameStyle,
    String? frameLabel,
    String? activeThemeId,
    bool clearThemeId = false,
    QrCenterLogoPreset? centerLogo,
    String? customLogoPath,
    bool clearCustomLogoPath = false,
    int? exportResolution,
  }) {
    return QrStyleConfig(
      foregroundColor: foregroundColor ?? this.foregroundColor,
      foregroundGradientColor: clearForegroundGradient
          ? null
          : (foregroundGradientColor ?? this.foregroundGradientColor),
      gradientDirection: gradientDirection ?? this.gradientDirection,
      backgroundColor: backgroundColor ?? this.backgroundColor,
      eyeColor: clearEyeColor ? null : (eyeColor ?? this.eyeColor),
      moduleShape: moduleShape ?? this.moduleShape,
      eyeStyle: eyeStyle ?? this.eyeStyle,
      frameStyle: frameStyle ?? this.frameStyle,
      frameLabel: frameLabel ?? this.frameLabel,
      activeThemeId:
          clearThemeId ? null : (activeThemeId ?? this.activeThemeId),
      centerLogo: centerLogo ?? this.centerLogo,
      customLogoPath: clearCustomLogoPath
          ? null
          : (customLogoPath ?? this.customLogoPath),
      exportResolution: exportResolution ?? this.exportResolution,
    );
  }

  QrStyleConfig applyTheme(QrThemePreset theme) {
    return QrStyleConfig(
      foregroundColor: theme.fg,
      foregroundGradientColor: theme.fgGradient,
      gradientDirection: gradientDirection,
      backgroundColor: theme.bg,
      eyeColor: theme.eyeColor,
      moduleShape: theme.shape,
      eyeStyle: theme.eyeStyle,
      frameStyle: theme.frameStyle,
      frameLabel: frameLabel,
      activeThemeId: theme.id,
      centerLogo: centerLogo,
      customLogoPath: customLogoPath,
      exportResolution: exportResolution,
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
    final fullSide = math.min(size.width, size.height);
    final bgPaint = Paint()..color = style.backgroundColor;
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), bgPaint);

    final bool hasBottomBanner = style.frameStyle == QrFrameStyle.scanMe ||
        style.frameStyle == QrFrameStyle.badgeCard;
    final bool hasTopBanner = style.frameStyle == QrFrameStyle.topBanner;
    final bool hasOuterFrame = style.frameStyle == QrFrameStyle.cleanBorder ||
        style.frameStyle == QrFrameStyle.badgeCard;
    final bool hasBrackets = style.frameStyle == QrFrameStyle.cornerBrackets;

    final double bannerHeight = (hasBottomBanner || hasTopBanner) ? fullSide * 0.145 : 0.0;
    final double frameInset =
        (hasOuterFrame || hasBrackets) ? fullSide * 0.042 : 0.0;
    final double qrBoxSide = math.min(
      fullSide - frameInset * 2,
      fullSide - frameInset - bannerHeight,
    );

    final count = qrImage.moduleCount;
    const quietModules = 2.2;
    final totalUnits = count + quietModules * 2;
    final cell = qrBoxSide / totalUnits;
    final originX = (size.width - qrBoxSide) / 2 + quietModules * cell;
    final originY = (size.height - fullSide) / 2 +
        (hasTopBanner ? bannerHeight : 0.0) +
        frameInset +
        quietModules * cell;
    final matrixSide = count * cell;
    final matrixRect = Rect.fromLTWH(originX, originY, matrixSide, matrixSide);

    if (hasOuterFrame) {
      final frameRect = Rect.fromLTWH(
        (size.width - fullSide) / 2 + frameInset * 0.55,
        (size.height - fullSide) / 2 + frameInset * 0.55,
        fullSide - frameInset * 1.1,
        fullSide - frameInset * 1.1,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(frameRect, Radius.circular(fullSide * 0.075)),
        Paint()
          ..color = (style.eyeColor ?? style.foregroundColor).withValues(
            alpha: style.frameStyle == QrFrameStyle.badgeCard ? 0.85 : 0.38,
          )
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(2.0, fullSide * 0.012),
      );
    }

    if (hasBrackets) {
      final bRect = Rect.fromLTWH(
        (size.width - fullSide) / 2 + frameInset * 0.5,
        (size.height - fullSide) / 2 + frameInset * 0.5,
        fullSide - frameInset,
        fullSide - frameInset,
      );
      final arm = bRect.width * 0.14;
      final rad = bRect.width * 0.06;
      final bPaint = Paint()
        ..color = style.eyeColor ?? style.foregroundColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(2.4, fullSide * 0.018)
        ..strokeCap = StrokeCap.round;

      void drawBracketCorner(Offset origin, int dx, int dy) {
        final path = Path()
          ..moveTo(origin.dx + dx * arm, origin.dy)
          ..lineTo(origin.dx + dx * rad, origin.dy)
          ..quadraticBezierTo(origin.dx, origin.dy, origin.dx, origin.dy + dy * rad)
          ..lineTo(origin.dx, origin.dy + dy * arm);
        canvas.drawPath(path, bPaint);
      }

      drawBracketCorner(bRect.topLeft, 1, 1);
      drawBracketCorner(bRect.topRight, -1, 1);
      drawBracketCorner(bRect.bottomLeft, 1, -1);
      drawBracketCorner(bRect.bottomRight, -1, -1);
    }

    final fgPaint = Paint()
      ..color = style.foregroundColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    if (style.foregroundGradientColor != null) {
      final c1 = style.foregroundColor;
      final c2 = style.foregroundGradientColor!;
      switch (style.gradientDirection) {
        case QrGradientDirection.diagonal:
          fgPaint.shader = ui.Gradient.linear(
            matrixRect.topLeft,
            matrixRect.bottomRight,
            [c1, c2],
          );
          break;
        case QrGradientDirection.vertical:
          fgPaint.shader = ui.Gradient.linear(
            matrixRect.topCenter,
            matrixRect.bottomCenter,
            [c1, c2],
          );
          break;
        case QrGradientDirection.horizontal:
          fgPaint.shader = ui.Gradient.linear(
            matrixRect.centerLeft,
            matrixRect.centerRight,
            [c1, c2],
          );
          break;
        case QrGradientDirection.radial:
          fgPaint.shader = ui.Gradient.radial(
            matrixRect.center,
            matrixRect.width * 0.65,
            [c1, c2],
          );
          break;
      }
    }

    final eyePaint = Paint()
      ..color = style.eyeColor ?? style.foregroundColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    if (style.eyeColor == null && style.foregroundGradientColor != null) {
      eyePaint.shader = fgPaint.shader;
    }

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

    bool isDataDark(int r, int c) {
      if (r < 0 || c < 0 || r >= count || c >= count) return false;
      if (isInFinder(r, c) || isInCenterClear(r, c)) return false;
      return qrImage.isDark(r, c);
    }

    // Draw Styled Data Modules
    for (int r = 0; r < count; r++) {
      for (int c = 0; c < count; c++) {
        if (!isDataDark(r, c)) continue;

        final x = originX + c * cell;
        final y = originY + r * cell;
        final cx = x + cell * 0.5;
        final cy = y + cell * 0.5;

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
                Rect.fromLTWH(
                  x + cell * 0.06,
                  y + cell * 0.06,
                  cell * 0.88,
                  cell * 0.88,
                ),
                Radius.circular(cell * 0.30),
              ),
              fgPaint,
            );
            break;
          case QrModuleShape.dots:
            canvas.drawCircle(
              Offset(cx, cy),
              cell * 0.42,
              fgPaint,
            );
            break;
          case QrModuleShape.diamond:
            final half = cell * 0.48;
            final path = Path()
              ..moveTo(cx, cy - half)
              ..lineTo(cx + half, cy)
              ..lineTo(cx, cy + half)
              ..lineTo(cx - half, cy)
              ..close();
            canvas.drawPath(path, fgPaint);
            break;
          case QrModuleShape.fluid:
            final leftConn = isDataDark(r, c - 1);
            final rightConn = isDataDark(r, c + 1);
            final rad = Radius.circular(cell * 0.44);
            final rect = Rect.fromLTWH(
              leftConn ? x - 0.3 : x + cell * 0.06,
              y + cell * 0.08,
              (leftConn ? cell * 0.54 : cell * 0.44) +
                  (rightConn ? cell * 0.54 : cell * 0.44),
              cell * 0.84,
            );
            canvas.drawRRect(
              RRect.fromRectAndCorners(
                rect,
                topLeft: leftConn ? Radius.zero : rad,
                bottomLeft: leftConn ? Radius.zero : rad,
                topRight: rightConn ? Radius.zero : rad,
                bottomRight: rightConn ? Radius.zero : rad,
              ),
              fgPaint,
            );
            break;
          case QrModuleShape.bars:
            final topConn = isDataDark(r - 1, c);
            final botConn = isDataDark(r + 1, c);
            final rad = Radius.circular(cell * 0.42);
            final rect = Rect.fromLTWH(
              x + cell * 0.10,
              topConn ? y - 0.3 : y + cell * 0.06,
              cell * 0.80,
              (topConn ? cell * 0.54 : cell * 0.44) +
                  (botConn ? cell * 0.54 : cell * 0.44),
            );
            canvas.drawRRect(
              RRect.fromRectAndCorners(
                rect,
                topLeft: topConn ? Radius.zero : rad,
                topRight: topConn ? Radius.zero : rad,
                bottomLeft: botConn ? Radius.zero : rad,
                bottomRight: botConn ? Radius.zero : rad,
              ),
              fgPaint,
            );
            break;
          case QrModuleShape.star:
            final outerR = cell * 0.50;
            final innerR = cell * 0.24;
            final star = Path();
            for (int i = 0; i < 8; i++) {
              final rad = i.isEven ? outerR : innerR;
              final ang = -math.pi / 2 + i * math.pi / 4;
              final px = cx + rad * math.cos(ang);
              final py = cy + rad * math.sin(ang);
              if (i == 0) {
                star.moveTo(px, py);
              } else {
                star.lineTo(px, py);
              }
            }
            star.close();
            canvas.drawPath(star, fgPaint);
            break;
          case QrModuleShape.hexagon:
            final rad = cell * 0.47;
            final hex = Path();
            for (int i = 0; i < 6; i++) {
              final ang = math.pi / 6 + i * math.pi / 3;
              final px = cx + rad * math.cos(ang);
              final py = cy + rad * math.sin(ang);
              if (i == 0) {
                hex.moveTo(px, py);
              } else {
                hex.lineTo(px, py);
              }
            }
            hex.close();
            canvas.drawPath(hex, fgPaint);
            break;
          case QrModuleShape.plusCross:
            final thick = cell * 0.36;
            final arm = cell * 0.88;
            canvas.drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromCenter(center: Offset(cx, cy), width: arm, height: thick),
                Radius.circular(thick * 0.35),
              ),
              fgPaint,
            );
            canvas.drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromCenter(center: Offset(cx, cy), width: thick, height: arm),
                Radius.circular(thick * 0.35),
              ),
              fgPaint,
            );
            break;
          case QrModuleShape.clover:
            final lobeR = cell * 0.25;
            final offset = cell * 0.17;
            canvas.drawCircle(Offset(cx - offset, cy - offset), lobeR, fgPaint);
            canvas.drawCircle(Offset(cx + offset, cy - offset), lobeR, fgPaint);
            canvas.drawCircle(Offset(cx - offset, cy + offset), lobeR, fgPaint);
            canvas.drawCircle(Offset(cx + offset, cy + offset), lobeR, fgPaint);
            break;
          case QrModuleShape.ringDots:
            final ringPaint = Paint()
              ..color = style.foregroundColor
              ..shader = fgPaint.shader
              ..style = PaintingStyle.stroke
              ..strokeWidth = math.max(1.2, cell * 0.24)
              ..isAntiAlias = true;
            canvas.drawCircle(Offset(cx, cy), cell * 0.33, ringPaint);
            canvas.drawCircle(Offset(cx, cy), cell * 0.13, fgPaint);
            break;
        }
      }
    }

    // Draw 3 Finder Corner Patterns
    _drawFinder(canvas, originX, originY, cell, eyePaint, bgPaint);
    _drawFinder(canvas, originX + (count - 7) * cell, originY, cell, eyePaint, bgPaint);
    _drawFinder(canvas, originX, originY + (count - 7) * cell, cell, eyePaint, bgPaint);

    // Draw Center Logo / Emblem inside a clean halo badge
    if (hasLogo) {
      final boxSide = logoBoxModules * cell;
      final cx = originX + matrixSide / 2;
      final cy = originY + matrixSide / 2;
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
          ..color = style.foregroundColor.withValues(alpha: 0.16)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.2, cell * 0.22),
      );

      if (style.centerLogo == QrCenterLogoPreset.customImage &&
          customLogoImage != null) {
        final inner = badgeRect.deflate(boxSide * 0.1);
        canvas.save();
        canvas.clipRRect(
          RRect.fromRectAndRadius(inner, Radius.circular(boxSide * 0.18)),
        );
        paintImage(
          canvas: canvas,
          rect: inner,
          image: customLogoImage!,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.high,
        );
        canvas.restore();
      } else {
        _drawVectorCenterEmblem(
          canvas,
          badgeRect,
          style.centerLogo,
          style.eyeColor ?? style.foregroundColor,
          style.backgroundColor,
        );
      }
    }

    // Draw bottom or top pill banner if frame style includes banner
    if (hasBottomBanner || hasTopBanner) {
      final pillW = fullSide * 0.46;
      final pillH = bannerHeight * 0.68;
      final pillTop = hasTopBanner
          ? (size.height - fullSide) / 2 + frameInset * 0.45 + bannerHeight * 0.16
          : (size.height - fullSide) / 2 +
              fullSide -
              frameInset -
              bannerHeight * 0.82;
      final pillRect = Rect.fromCenter(
        center: Offset(size.width / 2, pillTop + pillH / 2),
        width: pillW,
        height: pillH,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(pillRect, Radius.circular(pillH * 0.5)),
        eyePaint,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: style.frameLabel.trim().isEmpty
              ? 'SCAN ME'
              : style.frameLabel.trim().toUpperCase(),
          style: TextStyle(
            color: style.backgroundColor,
            fontSize: pillH * 0.48,
            fontWeight: FontWeight.w800,
            letterSpacing: pillH * 0.08,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout(maxWidth: pillW * 0.88);
      tp.paint(
        canvas,
        Offset(
          pillRect.center.dx - tp.width / 2,
          pillRect.center.dy - tp.height / 2,
        ),
      );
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

    switch (style.eyeStyle) {
      case QrEyeStyle.square:
        canvas.drawRect(outerRect, fg);
        canvas.drawRect(innerCut, bg);
        canvas.drawRect(coreRect, fg);
        break;
      case QrEyeStyle.rounded:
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
      case QrEyeStyle.circle:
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
      case QrEyeStyle.leaf:
        final outerRad = Radius.circular(cell * 2.4);
        final innerRad = Radius.circular(cell * 1.7);
        final coreRad = Radius.circular(cell * 1.15);
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            outerRect,
            topLeft: outerRad,
            bottomRight: outerRad,
            topRight: Radius.circular(cell * 0.55),
            bottomLeft: Radius.circular(cell * 0.55),
          ),
          fg,
        );
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            innerCut,
            topLeft: innerRad,
            bottomRight: innerRad,
            topRight: Radius.circular(cell * 0.35),
            bottomLeft: Radius.circular(cell * 0.35),
          ),
          bg,
        );
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            coreRect,
            topLeft: coreRad,
            bottomRight: coreRad,
            topRight: Radius.circular(cell * 0.25),
            bottomLeft: Radius.circular(cell * 0.25),
          ),
          fg,
        );
        break;
      case QrEyeStyle.haloDot:
        canvas.drawRRect(
          RRect.fromRectAndRadius(outerRect, Radius.circular(cell * 2.2)),
          fg,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(innerCut, Radius.circular(cell * 1.5)),
          bg,
        );
        canvas.drawCircle(coreRect.center, cell * 1.45, fg);
        break;
      case QrEyeStyle.shield:
        Path octagon(Rect r, double cut) => Path()
          ..moveTo(r.left + cut, r.top)
          ..lineTo(r.right - cut, r.top)
          ..lineTo(r.right, r.top + cut)
          ..lineTo(r.right, r.bottom - cut)
          ..lineTo(r.right - cut, r.bottom)
          ..lineTo(r.left + cut, r.bottom)
          ..lineTo(r.left, r.bottom - cut)
          ..lineTo(r.left, r.top + cut)
          ..close();
        canvas.drawPath(octagon(outerRect, cell * 1.6), fg);
        canvas.drawPath(octagon(innerCut, cell * 1.1), bg);
        canvas.drawPath(octagon(coreRect, cell * 0.75), fg);
        break;
      case QrEyeStyle.petal:
        final pOut = Radius.circular(cell * 2.6);
        final pIn = Radius.circular(cell * 1.8);
        final pCore = Radius.circular(cell * 1.2);
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            outerRect,
            topRight: pOut,
            bottomLeft: pOut,
            topLeft: Radius.circular(cell * 0.55),
            bottomRight: Radius.circular(cell * 0.55),
          ),
          fg,
        );
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            innerCut,
            topRight: pIn,
            bottomLeft: pIn,
            topLeft: Radius.circular(cell * 0.35),
            bottomRight: Radius.circular(cell * 0.35),
          ),
          bg,
        );
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            coreRect,
            topRight: pCore,
            bottomLeft: pCore,
            topLeft: Radius.circular(cell * 0.25),
            bottomRight: Radius.circular(cell * 0.25),
          ),
          fg,
        );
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
      case QrCenterLogoPreset.whatsapp:
        canvas.drawCircle(Offset(cx, cy - r * 0.05), r * 0.72, stroke);
        final tail = Path()
          ..moveTo(cx - r * 0.50, cy + r * 0.45)
          ..lineTo(cx - r * 0.72, cy + r * 0.78)
          ..lineTo(cx - r * 0.22, cy + r * 0.62);
        canvas.drawPath(tail, stroke);
        canvas.drawArc(
          Rect.fromCenter(center: Offset(cx, cy), width: r * 0.65, height: r * 0.65),
          math.pi * 0.15,
          math.pi * 0.9,
          false,
          stroke,
        );
        break;
      case QrCenterLogoPreset.phone:
        final handset = Path()
          ..moveTo(cx - r * 0.52, cy - r * 0.55)
          ..quadraticBezierTo(cx - r * 0.72, cy - r * 0.20, cx - r * 0.20, cy + r * 0.26)
          ..quadraticBezierTo(cx + r * 0.22, cy + r * 0.68, cx + r * 0.58, cy + r * 0.46)
          ..lineTo(cx + r * 0.36, cy + r * 0.14)
          ..lineTo(cx + r * 0.14, cy + r * 0.22)
          ..quadraticBezierTo(cx - r * 0.10, cy + r * 0.06, cx - r * 0.22, cy - r * 0.18)
          ..lineTo(cx - r * 0.14, cy - r * 0.40)
          ..close();
        canvas.drawPath(handset, solidBg);
        break;
      case QrCenterLogoPreset.email:
        final env = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(cx, cy), width: r * 1.48, height: r * 1.05),
          Radius.circular(r * 0.2),
        );
        canvas.drawRRect(env, stroke);
        final flap = Path()
          ..moveTo(cx - r * 0.68, cy - r * 0.38)
          ..lineTo(cx, cy + r * 0.15)
          ..lineTo(cx + r * 0.68, cy - r * 0.38);
        canvas.drawPath(flap, stroke);
        break;
      case QrCenterLogoPreset.location:
        final pin = Path()
          ..moveTo(cx, cy + r * 0.80)
          ..cubicTo(cx - r * 0.85, cy + r * 0.18, cx - r * 0.72, cy - r * 0.78, cx, cy - r * 0.78)
          ..cubicTo(cx + r * 0.72, cy - r * 0.78, cx + r * 0.85, cy + r * 0.18, cx, cy + r * 0.80);
        canvas.drawPath(pin, solidBg);
        canvas.drawCircle(
          Offset(cx, cy - r * 0.20),
          r * 0.26,
          Paint()
            ..color = fg
            ..style = PaintingStyle.fill,
        );
        break;
      case QrCenterLogoPreset.music:
        canvas.drawLine(Offset(cx - r * 0.22, cy + r * 0.42), Offset(cx - r * 0.22, cy - r * 0.56), stroke);
        canvas.drawLine(Offset(cx + r * 0.46, cy + r * 0.28), Offset(cx + r * 0.46, cy - r * 0.70), stroke);
        canvas.drawLine(Offset(cx - r * 0.22, cy - r * 0.56), Offset(cx + r * 0.46, cy - r * 0.70), stroke);
        canvas.drawCircle(Offset(cx - r * 0.40, cy + r * 0.48), r * 0.24, solidBg);
        canvas.drawCircle(Offset(cx + r * 0.28, cy + r * 0.34), r * 0.24, solidBg);
        break;
      case QrCenterLogoPreset.shop:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(cx, cy + r * 0.18), width: r * 1.22, height: r * 1.05),
            Radius.circular(r * 0.20),
          ),
          stroke,
        );
        canvas.drawArc(
          Rect.fromCenter(center: Offset(cx, cy - r * 0.34), width: r * 0.66, height: r * 0.76),
          math.pi,
          math.pi,
          false,
          stroke,
        );
        break;
      case QrCenterLogoPreset.bolt:
        final bolt = Path()
          ..moveTo(cx + r * 0.16, cy - r * 0.84)
          ..lineTo(cx - r * 0.54, cy + r * 0.08)
          ..lineTo(cx + r * 0.04, cy + r * 0.08)
          ..lineTo(cx - r * 0.18, cy + r * 0.84)
          ..lineTo(cx + r * 0.56, cy - r * 0.10)
          ..lineTo(cx - r * 0.04, cy - r * 0.10)
          ..close();
        canvas.drawPath(bolt, solidBg);
        break;
      case QrCenterLogoPreset.crown:
        final crown = Path()
          ..moveTo(cx - r * 0.72, cy + r * 0.52)
          ..lineTo(cx - r * 0.78, cy - r * 0.34)
          ..lineTo(cx - r * 0.30, cy + r * 0.06)
          ..lineTo(cx, cy - r * 0.58)
          ..lineTo(cx + r * 0.30, cy + r * 0.06)
          ..lineTo(cx + r * 0.78, cy - r * 0.34)
          ..lineTo(cx + r * 0.72, cy + r * 0.52)
          ..close();
        canvas.drawPath(crown, solidBg);
        break;
      case QrCenterLogoPreset.globe:
        canvas.drawCircle(Offset(cx, cy), r * 0.74, stroke);
        canvas.drawOval(
          Rect.fromCenter(center: Offset(cx, cy), width: r * 0.74, height: r * 1.48),
          stroke,
        );
        canvas.drawLine(Offset(cx - r * 0.72, cy), Offset(cx + r * 0.72, cy), stroke);
        break;
      case QrCenterLogoPreset.camera:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(cx, cy + r * 0.08), width: r * 1.44, height: r * 1.04),
            Radius.circular(r * 0.24),
          ),
          stroke,
        );
        canvas.drawCircle(Offset(cx, cy + r * 0.08), r * 0.26, stroke);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(cx, cy - r * 0.52), width: r * 0.56, height: r * 0.22),
            Radius.circular(r * 0.08),
          ),
          solidBg,
        );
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
      oldDelegate.style.foregroundGradientColor !=
          style.foregroundGradientColor ||
      oldDelegate.style.gradientDirection != style.gradientDirection ||
      oldDelegate.style.backgroundColor != style.backgroundColor ||
      oldDelegate.style.eyeColor != style.eyeColor ||
      oldDelegate.style.moduleShape != style.moduleShape ||
      oldDelegate.style.eyeStyle != style.eyeStyle ||
      oldDelegate.style.frameStyle != style.frameStyle ||
      oldDelegate.style.frameLabel != style.frameLabel ||
      oldDelegate.style.centerLogo != style.centerLogo ||
      oldDelegate.style.customLogoPath != style.customLogoPath ||
      oldDelegate.customLogoImage != customLogoImage;
}
