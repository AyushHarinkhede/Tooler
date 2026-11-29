import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:google_fonts/google_fonts.dart';

import '../theme/stationery_theme.dart';
import '../services/sound_service.dart';
import 'bouncy_tap.dart';

class CloneCropRatioOption {
  final String key;
  final String label;
  final double? ratio;

  const CloneCropRatioOption({
    required this.key,
    required this.label,
    required this.ratio,
  });
}

class CloneImageCropperSheet extends StatefulWidget {
  final String imagePath;
  final StationeryTheme theme;
  final bool isCircular;
  final String initialRatioKey;

  const CloneImageCropperSheet({
    super.key,
    required this.imagePath,
    required this.theme,
    this.isCircular = false,
    this.initialRatioKey = '1:1',
  });

  static const List<CloneCropRatioOption> presets = [
    CloneCropRatioOption(key: '1:1', label: '1:1', ratio: 1.0),
    CloneCropRatioOption(key: '4:3', label: '4:3', ratio: 4 / 3),
    CloneCropRatioOption(key: '3:4', label: '3:4', ratio: 3 / 4),
    CloneCropRatioOption(key: '16:9', label: '16:9', ratio: 16 / 9),
    CloneCropRatioOption(key: '9:16', label: '9:16', ratio: 9 / 16),
    CloneCropRatioOption(key: 'original', label: 'Original', ratio: null),
  ];

  static Future<String?> show(
    BuildContext context, {
    required String imagePath,
    required StationeryTheme theme,
    bool isCircular = false,
    String initialRatioKey = '1:1',
  }) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CloneImageCropperSheet(
        imagePath: imagePath,
        theme: theme,
        isCircular: isCircular,
        initialRatioKey: initialRatioKey,
      ),
    );
  }

  @override
  State<CloneImageCropperSheet> createState() => _CloneImageCropperSheetState();
}

class _CloneImageCropperSheetState extends State<CloneImageCropperSheet> {
  final GlobalKey _cropBoundaryKey = GlobalKey();
  final TransformationController _transformCtrl = TransformationController();

  late String _selectedRatioKey;
  double _intrinsicRatio = 1.0;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _selectedRatioKey = widget.initialRatioKey;
    _probeImageAspectRatio();
  }

  @override
  void dispose() {
    _transformCtrl.dispose();
    super.dispose();
  }

  Future<void> _probeImageAspectRatio() async {
    try {
      final file = File(widget.imagePath);
      if (!file.existsSync()) return;
      final bytes = await file.readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final w = frame.image.width.toDouble();
      final h = frame.image.height.toDouble();
      frame.image.dispose();
      codec.dispose();
      if (w > 0 && h > 0 && mounted) {
        setState(() {
          _intrinsicRatio = (w / h).clamp(0.35, 3.0);
        });
      }
    } catch (_) {}
  }

  double get _activeAspectRatio {
    for (final option in CloneImageCropperSheet.presets) {
      if (option.key == _selectedRatioKey) {
        return option.ratio ?? _intrinsicRatio;
      }
    }
    return 1.0;
  }

  Future<void> _applyCrop() async {
    if (_saving) return;
    SoundService().playClick();
    setState(() => _saving = true);

    String resultPath = widget.imagePath;
    try {
      final sourceFile = File(widget.imagePath);
      final renderObject = _cropBoundaryKey.currentContext?.findRenderObject();
      if (sourceFile.existsSync() && renderObject is RenderRepaintBoundary) {
        final image = await renderObject.toImage(pixelRatio: 2.0);
        final byteData = await image
            .toByteData(format: ui.ImageByteFormat.png)
            .timeout(const Duration(seconds: 3));
        image.dispose();
        if (byteData != null) {
          final bytes = byteData.buffer.asUint8List();
          final dir = sourceFile.parent;
          if (!dir.existsSync()) {
            await dir.create(recursive: true);
          }
          final outFile = File(
            '${dir.path}${Platform.pathSeparator}cropped_${DateTime.now().millisecondsSinceEpoch}.png',
          );
          await outFile.writeAsBytes(bytes, flush: true);
          resultPath = outFile.path;
        }
      }
    } catch (_) {
      resultPath = widget.imagePath;
    }

    if (!mounted) return;
    setState(() => _saving = false);
    Navigator.pop(context, resultPath);
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final bottomInset = MediaQuery.of(context).padding.bottom;
    final sheetHeight = (MediaQuery.of(context).size.height * 0.84).clamp(440.0, 740.0);
    final file = File(widget.imagePath);
    final fileExists = file.existsSync();

    return Container(
      height: sheetHeight,
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(color: theme.border),
      ),
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 42,
            height: 4,
            decoration: BoxDecoration(
              color: theme.border,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
            child: Row(
              children: [
                TextButton(
                  onPressed: _saving ? null : () => Navigator.pop(context),
                  child: Text(
                    'Cancel',
                    style: GoogleFonts.plusJakartaSans(
                      fontWeight: FontWeight.w700,
                      color: theme.textSecondary,
                    ),
                  ),
                ),
                const Spacer(),
                Text(
                  'Crop Image',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: theme.text,
                  ),
                ),
                const Spacer(),
                BouncyTap(
                  key: const Key('clone_cropper_apply_btn'),
                  onTap: _saving ? () {} : _applyCrop,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: theme.primary,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: _saving
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Text(
                            'Apply',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: theme.bg,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: theme.border),
              ),
              child: Center(
                child: AspectRatio(
                  aspectRatio: _activeAspectRatio,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      RepaintBoundary(
                        key: _cropBoundaryKey,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(
                            widget.isCircular && _selectedRatioKey == '1:1' ? 999 : 18,
                          ),
                          child: Container(
                            color: Colors.black,
                            child: fileExists
                                ? InteractiveViewer(
                                    transformationController: _transformCtrl,
                                    minScale: 0.6,
                                    maxScale: 4.5,
                                    boundaryMargin: const EdgeInsets.all(120),
                                    child: SizedBox.expand(
                                      child: Image.file(
                                        file,
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                                  )
                                : Center(
                                    child: Icon(
                                      Icons.image_outlined,
                                      size: 46,
                                      color: Colors.white.withValues(alpha: 0.5),
                                    ),
                                  ),
                          ),
                        ),
                      ),
                      IgnorePointer(
                        child: CustomPaint(
                          painter: _CropGuidePainter(
                            isCircular:
                                widget.isCircular && _selectedRatioKey == '1:1',
                            borderColor: theme.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(18, 8, 18, bottomInset + 14),
            child: Row(
              children: [
                BouncyTap(
                  key: const Key('clone_cropper_reset_btn'),
                  onTap: () {
                    SoundService().playClick();
                    _transformCtrl.value = Matrix4.identity();
                  },
                  child: Container(
                    width: 40,
                    height: 36,
                    decoration: BoxDecoration(
                      color: theme.bg,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: theme.border),
                    ),
                    child: Icon(
                      Icons.refresh_rounded,
                      size: 18,
                      color: theme.text,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: CloneImageCropperSheet.presets.map((option) {
                        final selected = option.key == _selectedRatioKey;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: BouncyTap(
                            key: Key('clone_cropper_ratio_${option.key}'),
                            onTap: () {
                              SoundService().playClick();
                              setState(() {
                                _selectedRatioKey = option.key;
                                _transformCtrl.value = Matrix4.identity();
                              });
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: selected
                                    ? theme.primary.withValues(alpha: 0.14)
                                    : theme.bg,
                                borderRadius: BorderRadius.circular(11),
                                border: Border.all(
                                  color: selected ? theme.primary : theme.border,
                                  width: selected ? 1.5 : 1,
                                ),
                              ),
                              child: Text(
                                option.label,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: selected ? theme.primary : theme.text,
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CropGuidePainter extends CustomPainter {
  final bool isCircular;
  final Color borderColor;

  _CropGuidePainter({
    required this.isCircular,
    required this.borderColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final borderPaint = Paint()
      ..color = borderColor.withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;

    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    if (isCircular) {
      final radius = (size.shortestSide / 2) - 1;
      canvas.drawCircle(size.center(Offset.zero), radius, borderPaint);
    } else {
      final rect = Offset.zero & size;
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect.deflate(1), const Radius.circular(18)),
        borderPaint,
      );
      for (int i = 1; i <= 2; i++) {
        final dx = size.width * (i / 3);
        final dy = size.height * (i / 3);
        canvas.drawLine(Offset(dx, 0), Offset(dx, size.height), gridPaint);
        canvas.drawLine(Offset(0, dy), Offset(size.width, dy), gridPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CropGuidePainter oldDelegate) {
    return oldDelegate.isCircular != isCircular ||
        oldDelegate.borderColor != borderColor;
  }
}
