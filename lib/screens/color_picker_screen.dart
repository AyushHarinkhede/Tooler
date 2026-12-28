import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../models/task_model.dart';
import '../services/color_camera_service.dart';
import '../services/media_tools_service.dart';
import '../services/sound_service.dart';
import '../services/storage_service.dart';
import '../theme/stationery_theme.dart';
import '../utils/color_palette_utils.dart';
import '../widgets_3d/bouncy_tap.dart';
import 'character_illustrations_screen.dart';

enum _ColorTabMode { formats, sliders, harmony }

/// Dedicated Tool: Color Picker & Palette Extractor with Live Camera2 Eyedropper,
/// image eyedropper, offline human-readable color naming, HEX/RGB/HSL/HSV/CMYK/Flutter
/// formats, RGB/HSL sliders, harmony generator, saved swatches, and export actions.
class ColorPickerScreen extends StatefulWidget {
  final StationeryTheme theme;

  const ColorPickerScreen({super.key, required this.theme});

  @override
  State<ColorPickerScreen> createState() => _ColorPickerScreenState();
}

class _ColorPickerScreenState extends State<ColorPickerScreen>
    with WidgetsBindingObserver {
  final MediaToolsService _media = MediaToolsService();
  final ColorCameraService _colorCam = ColorCameraService();
  late Color _selectedColor;
  late final TextEditingController _hexCtrl;

  // Image eyedropper state
  Uint8List? _imageBytes;
  Uint8List? _rgbaBytes;
  int _imgWidth = 0;
  int _imgHeight = 0;
  Offset? _samplePointNorm;
  bool _isDraggingImage = false;

  // Live camera eyedropper state
  bool _liveCameraActive = false;
  bool _liveCameraStarting = false;
  bool _liveCameraFrozen = false;
  ColorCameraSessionInfo? _camInfo;
  Offset _camReticleNorm = const Offset(0.5, 0.5);
  StreamSubscription<Color>? _liveColorSub;

  List<Color> _extractedPalette = const [];
  final List<Color> _savedSwatches = <Color>[];
  String _harmonyMode = 'analogous';
  _ColorTabMode _tabMode = _ColorTabMode.formats;
  String? _statusMessage;
  String _copiedBadge = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _selectedColor = widget.theme.primary;
    _hexCtrl =
        TextEditingController(text: ColorPaletteUtils.toHex(_selectedColor));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _liveCameraActive) {
      _stopLiveCamera();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _liveColorSub?.cancel();
    if (_liveCameraActive) {
      _colorCam.stop();
    }
    _hexCtrl.dispose();
    super.dispose();
  }

  void _setColor(Color c, {bool syncHex = true}) {
    setState(() {
      _selectedColor = c;
      if (syncHex) _hexCtrl.text = ColorPaletteUtils.toHex(c);
    });
  }

  void _saveSwatch(Color c) {
    SoundService().playClick();
    HapticFeedback.lightImpact();
    setState(() {
      _savedSwatches.removeWhere((e) => e.toARGB32() == c.toARGB32());
      _savedSwatches.insert(0, c);
      if (_savedSwatches.length > 10) _savedSwatches.removeLast();
    });
  }

  Future<void> _toggleLiveCamera() async {
    SoundService().playClick();
    if (_liveCameraActive) {
      await _stopLiveCamera();
      return;
    }
    setState(() {
      _liveCameraStarting = true;
      _statusMessage = null;
    });
    final info = await _colorCam.start();
    if (!mounted) {
      if (info.ok) await _colorCam.stop();
      return;
    }
    if (!info.ok || info.textureId == null) {
      setState(() {
        _liveCameraStarting = false;
        _liveCameraActive = false;
        _statusMessage = info.error ?? 'Could not start live camera.';
      });
      return;
    }
    _camReticleNorm = const Offset(0.5, 0.5);
    await _colorCam.setSamplePoint(_camReticleNorm);
    _liveColorSub?.cancel();
    _liveColorSub = _colorCam.liveColorStream.listen((color) {
      if (!mounted || _liveCameraFrozen || !_liveCameraActive) return;
      _setColor(color);
    });
    setState(() {
      _camInfo = info;
      _liveCameraActive = true;
      _liveCameraStarting = false;
      _liveCameraFrozen = false;
      _statusMessage = 'Aim or tap on the live camera preview to inspect color.';
    });
  }

  Future<void> _stopLiveCamera() async {
    _liveColorSub?.cancel();
    _liveColorSub = null;
    await _colorCam.stop();
    if (!mounted) return;
    setState(() {
      _liveCameraActive = false;
      _liveCameraStarting = false;
      _liveCameraFrozen = false;
      _camInfo = null;
    });
  }

  Future<void> _flipLiveCamera() async {
    if (!_liveCameraActive) return;
    SoundService().playClick();
    final info = await _colorCam.flip();
    if (!mounted) return;
    if (info.ok && info.textureId != null) {
      setState(() {
        _camInfo = info;
        _liveCameraFrozen = false;
      });
      await _colorCam.setSamplePoint(_camReticleNorm);
    }
  }

  Future<void> _toggleLiveTorch() async {
    final cur = _camInfo;
    if (cur == null || !cur.hasFlash || cur.facing == 'front') return;
    SoundService().playTap();
    final next = !cur.torchEnabled;
    final ok = await _colorCam.setTorch(next);
    if (!mounted || !ok) return;
    setState(() {
      _camInfo = ColorCameraSessionInfo(
        ok: true,
        textureId: cur.textureId,
        width: cur.width,
        height: cur.height,
        facing: cur.facing,
        hasFlash: cur.hasFlash,
        torchEnabled: next,
        sensorOrientation: cur.sensorOrientation,
        handlesCropAndRotation: cur.handlesCropAndRotation,
      );
    });
  }

  Future<void> _toggleFreezeLive() async {
    if (!_liveCameraActive) return;
    SoundService().playTap();
    HapticFeedback.selectionClick();
    final next = !_liveCameraFrozen;
    await _colorCam.setFrozen(next);
    if (!mounted) return;
    setState(() => _liveCameraFrozen = next);
  }

  void _updateCamReticle(Offset localPos, Size boxSize) {
    final nx = (localPos.dx / boxSize.width).clamp(0.04, 0.96);
    final ny = (localPos.dy / boxSize.height).clamp(0.04, 0.96);
    setState(() => _camReticleNorm = Offset(nx, ny));
    _colorCam.setSamplePoint(_camReticleNorm);
  }

  Future<void> _loadImage({required bool fromCamera}) async {
    if (_liveCameraActive) await _stopLiveCamera();
    SoundService().playClick();
    final res =
        fromCamera ? await _media.captureImage() : await _media.pickImage();
    if (!mounted) return;
    if (!res.ok || res.bytes == null) {
      if (!res.cancelled) {
        setState(() => _statusMessage = res.error ?? 'Could not open image.');
      }
      return;
    }

    try {
      final codec = await ui.instantiateImageCodec(
        res.bytes!,
        targetWidth: 360,
      );
      final frame = await codec.getNextFrame();
      final img = frame.image;
      final byteData =
          await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      final w = img.width;
      final h = img.height;
      img.dispose();
      codec.dispose();

      if (byteData == null || !mounted) return;
      final rgba = byteData.buffer.asUint8List();
      final palette =
          ColorPaletteUtils.extractPaletteFromRgba(rgba, maxColors: 6);
      setState(() {
        _imageBytes = res.bytes;
        _rgbaBytes = rgba;
        _imgWidth = w;
        _imgHeight = h;
        _extractedPalette = palette;
        _samplePointNorm = const Offset(0.5, 0.5);
        _statusMessage = 'Tap or drag on the image to sample exact pixel color.';
      });
      if (palette.isNotEmpty) {
        _setColor(palette.first);
      }
      SoundService().playSuccess();
    } catch (_) {
      if (!mounted) return;
      setState(() => _statusMessage = 'Could not decode image pixels.');
    }
  }

  void _sampleAtLocal(Offset localPos, Size boxSize) {
    final rgba = _rgbaBytes;
    if (rgba == null || _imgWidth <= 0 || _imgHeight <= 0) return;
    final nx = (localPos.dx / boxSize.width).clamp(0.0, 0.999);
    final ny = (localPos.dy / boxSize.height).clamp(0.0, 0.999);
    final px = (nx * _imgWidth).floor().clamp(0, _imgWidth - 1);
    final py = (ny * _imgHeight).floor().clamp(0, _imgHeight - 1);
    final idx = (py * _imgWidth + px) * 4;
    if (idx + 3 >= rgba.length) return;
    final sampled =
        Color.fromARGB(255, rgba[idx], rgba[idx + 1], rgba[idx + 2]);
    _samplePointNorm = Offset(nx, ny);
    _setColor(sampled);
  }

  Future<void> _copyValue(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    HapticFeedback.lightImpact();
    SoundService().playTap();
    if (!mounted) return;
    setState(() => _copiedBadge = label);
    Future.delayed(const Duration(milliseconds: 1300), () {
      if (mounted && _copiedBadge == label) {
        setState(() => _copiedBadge = '');
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Copied $label: $value'),
        duration: const Duration(milliseconds: 1300),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _exportPaletteCss() async {
    final palette = _activeExportPalette();
    final css = palette
        .asMap()
        .entries
        .map((e) =>
            '--tooler-swatch-${e.key + 1}: ${ColorPaletteUtils.toHex(e.value)};')
        .join('\n');
    await _copyValue('CSS Palette', css);
  }

  Future<void> _exportFlutterColors() async {
    final palette = _activeExportPalette();
    final code = palette
        .asMap()
        .entries
        .map((e) =>
            'static const swatch${e.key + 1} = ${ColorPaletteUtils.toFlutterHex(e.value)};')
        .join('\n');
    await _copyValue('Flutter', code);
  }

  Future<void> _savePaletteToNotes() async {
    final palette = _activeExportPalette();
    final lines = palette.map((c) {
      final f = ColorPaletteUtils.describe(c);
      return '${f.name}  •  ${f.hex}  •  ${f.rgb}  •  ${f.hsl}';
    }).join('\n');
    final storage = StorageService();
    final existing = await storage.loadTasks();
    final task = TaskItem(
      id: DateTime.now().millisecondsSinceEpoch,
      text: 'Color Palette ${ColorPaletteUtils.toHex(_selectedColor)}',
      notes: lines,
      category: 'Ideas',
    );
    await storage.saveTasks([task, ...existing]);
    SoundService().playSuccess();
    if (!mounted) return;
    setState(() => _statusMessage = 'Saved palette to Tasks & Notes.');
  }

  List<Color> _activeExportPalette() {
    if (_savedSwatches.isNotEmpty) return _savedSwatches;
    if (_extractedPalette.isNotEmpty) return _extractedPalette;
    return ColorPaletteUtils.buildHarmony(_selectedColor, mode: _harmonyMode);
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final info = ColorPaletteUtils.describe(_selectedColor);
    final harmony =
        ColorPaletteUtils.buildHarmony(_selectedColor, mode: _harmonyMode);
    final onSwatch = ToolerTokens.onColor(_selectedColor);
    final wcagRatio = ToolerTokens.contrastRatio(_selectedColor, onSwatch);
    final wcagGrade = wcagRatio >= 7.0 ? 'AAA' : (wcagRatio >= 4.5 ? 'AA' : 'A');

    return Scaffold(
      backgroundColor: theme.bg,
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Active Color Hero Swatch
              Container(
                key: const ValueKey('color_picker_preview_swatch'),
                height: 122,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: _selectedColor,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: theme.border, width: 1.2),
                  boxShadow: [
                    BoxShadow(
                      color: _selectedColor.withValues(alpha: 0.28),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                info.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: onSwatch.withValues(alpha: 0.85),
                                ),
                              ),
                              Text(
                                info.hex,
                                style: GoogleFonts.jetBrainsMono(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w900,
                                  color: onSwatch,
                                  height: 1.08,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: onSwatch.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                'WCAG $wcagGrade ${wcagRatio.toStringAsFixed(1)}:1',
                                style: GoogleFonts.jetBrainsMono(
                                  fontSize: 9.8,
                                  fontWeight: FontWeight.w800,
                                  color: onSwatch,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            GestureDetector(
                              onTap: () => _saveSwatch(_selectedColor),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: onSwatch.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.bookmark_add_outlined,
                                      size: 13,
                                      color: onSwatch,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      'Save',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                        color: onSwatch,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${info.rgb}  •  ${info.hsl}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: onSwatch.withValues(alpha: 0.9),
                            ),
                          ),
                        ),
                        GestureDetector(
                          onTap: () => _copyValue('HEX', info.hex),
                          child: Icon(
                            Icons.copy_rounded,
                            size: 16,
                            color: onSwatch,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // 2. Capture Source Row: Live Camera | Photo | Pick Image
              Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: BouncyTap(
                      key: const ValueKey('cp_live_camera_btn'),
                      onTap: _liveCameraStarting ? null : _toggleLiveCamera,
                      child: Container(
                        height: 46,
                        decoration: BoxDecoration(
                          color: _liveCameraActive
                              ? const Color(0xFFE11D48)
                              : theme.primary,
                          borderRadius: BorderRadius.circular(13),
                        ),
                        alignment: Alignment.center,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_liveCameraStarting)
                              SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: ToolerTokens.onColor(theme.primary),
                                ),
                              )
                            else
                              Icon(
                                _liveCameraActive
                                    ? Icons.videocam_off_rounded
                                    : Icons.videocam_rounded,
                                size: 17,
                                color: _liveCameraActive
                                    ? Colors.white
                                    : ToolerTokens.onColor(theme.primary),
                              ),
                            const SizedBox(width: 6),
                            Text(
                              _liveCameraActive ? 'Stop Live' : 'Live Cam',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: _liveCameraActive
                                    ? Colors.white
                                    : ToolerTokens.onColor(theme.primary),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    flex: 4,
                    child: BouncyTap(
                      key: const ValueKey('cp_camera_btn'),
                      onTap: () => _loadImage(fromCamera: true),
                      child: Container(
                        height: 46,
                        decoration: BoxDecoration(
                          color: theme.cardBg,
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(color: theme.border, width: 1.2),
                        ),
                        alignment: Alignment.center,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.photo_camera_outlined,
                                size: 16.5, color: theme.primary),
                            const SizedBox(width: 5),
                            Text(
                              'Photo',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: theme.text,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    flex: 4,
                    child: BouncyTap(
                      key: const ValueKey('cp_gallery_btn'),
                      onTap: () => _loadImage(fromCamera: false),
                      child: Container(
                        height: 46,
                        decoration: BoxDecoration(
                          color: theme.cardBg,
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(color: theme.border, width: 1.2),
                        ),
                        alignment: Alignment.center,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.colorize_rounded,
                                size: 16.5, color: theme.primary),
                            const SizedBox(width: 5),
                            Text(
                              'Image',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: theme.text,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),

              if (_statusMessage != null) ...[
                const SizedBox(height: 8),
                Text(
                  _statusMessage!,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: theme.textSecondary,
                  ),
                ),
              ],

              // 3. Live Camera Eyedropper Preview
              if (_liveCameraActive && _camInfo?.textureId != null) ...[
                const SizedBox(height: 12),
                _buildLiveCameraCard(theme, info),
              ],

              // 4. Static Image Eyedropper with Magnifier Ring
              if (!_liveCameraActive && _imageBytes != null) ...[
                const SizedBox(height: 12),
                _buildImageEyedropper(theme, info),
              ],

              // 5. Saved / Recent Swatches
              if (_savedSwatches.isNotEmpty) ...[
                const SizedBox(height: 14),
                Row(
                  children: [
                    Text(
                      'Saved Swatches',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: theme.text,
                      ),
                    ),
                    const Spacer(),
                    GestureDetector(
                      onTap: () => setState(() => _savedSwatches.clear()),
                      child: Text(
                        'Clear',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: theme.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: _savedSwatches.map((c) {
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: GestureDetector(
                          onTap: () {
                            SoundService().playTap();
                            _setColor(c);
                          },
                          onLongPress: () => _copyValue('HEX', ColorPaletteUtils.toHex(c)),
                          child: Column(
                            children: [
                              Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: c,
                                  borderRadius: BorderRadius.circular(11),
                                  border: Border.all(
                                    color: c == _selectedColor
                                        ? theme.primary
                                        : theme.border,
                                    width: c == _selectedColor ? 2.2 : 1,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                ColorPaletteUtils.toHex(c),
                                style: GoogleFonts.jetBrainsMono(
                                  fontSize: 8.5,
                                  fontWeight: FontWeight.w700,
                                  color: theme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],

              // 6. Extracted Dominant Palette
              if (_extractedPalette.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  'Extracted Palette',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: theme.text,
                  ),
                ),
                const SizedBox(height: 8),
                _swatchRow(_extractedPalette),
              ],

              const SizedBox(height: 14),

              // 7. Segmented Tabs (matching OCR Scanner UX)
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: theme.cardBg,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: theme.border),
                ),
                child: Row(
                  children: [
                    _modeTab(theme, 'Formats', _ColorTabMode.formats, Icons.code_rounded),
                    _modeTab(theme, 'Sliders', _ColorTabMode.sliders, Icons.tune_rounded),
                    _modeTab(theme, 'Harmony', _ColorTabMode.harmony, Icons.palette_outlined),
                  ],
                ),
              ),
              const SizedBox(height: 10),

              if (_tabMode == _ColorTabMode.formats)
                _buildFormatsPanel(theme, info)
              else if (_tabMode == _ColorTabMode.sliders)
                _buildSlidersPanel(theme, info)
              else
                _buildHarmonyPanel(theme, harmony),

              const SizedBox(height: 14),

              // 8. Export Actions Row
              Row(
                children: [
                  Expanded(
                    child: BouncyTap(
                      onTap: _exportPaletteCss,
                      child: Container(
                        height: 44,
                        decoration: BoxDecoration(
                          color: theme.cardBg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: theme.primary, width: 1.25),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          _copiedBadge == 'CSS Palette' ? 'Copied' : 'CSS',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: theme.primary,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: BouncyTap(
                      onTap: _exportFlutterColors,
                      child: Container(
                        height: 44,
                        decoration: BoxDecoration(
                          color: theme.cardBg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: theme.border, width: 1.2),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          _copiedBadge == 'Flutter' ? 'Copied' : 'Dart',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: theme.text,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: BouncyTap(
                      onTap: _savePaletteToNotes,
                      child: Container(
                        height: 44,
                        decoration: BoxDecoration(
                          color: theme.cardBg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: theme.border, width: 1.2),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          'Save Note',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: theme.text,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: BouncyTap(
                      key: const ValueKey('cp_open_studio_btn'),
                      onTap: () {
                        SoundService().playClick();
                        final customTheme = StationeryTheme.custom(
                          isDark: theme.isDark,
                          accent: theme.accentPalette,
                        );
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => CharacterIllustrationsScreen(
                              theme: customTheme,
                            ),
                          ),
                        );
                      },
                      child: Container(
                        height: 44,
                        decoration: BoxDecoration(
                          color: theme.primary,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          'Studio',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: ToolerTokens.onColor(theme.primary),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLiveCameraCard(StationeryTheme theme, ColorFormats info) {
    final cam = _camInfo!;
    final quarterTurns = cam.handlesCropAndRotation
        ? 0
        : ((cam.sensorOrientation ~/ 90) % 4);
    final previewAspect = cam.height > 0 && cam.width > 0
        ? (cam.height / cam.width)
        : (3.0 / 4.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.black,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: theme.primary.withValues(alpha: 0.65), width: 1.5),
        ),
        child: Column(
          children: [
            AspectRatio(
              aspectRatio: previewAspect.clamp(0.72, 1.35),
              child: LayoutBuilder(
                builder: (ctx, constraints) {
                  final boxSize = Size(constraints.maxWidth, constraints.maxHeight);
                  final rx = _camReticleNorm.dx * boxSize.width;
                  final ry = _camReticleNorm.dy * boxSize.height;
                  return GestureDetector(
                    onTapDown: (d) => _updateCamReticle(d.localPosition, boxSize),
                    onPanUpdate: (d) => _updateCamReticle(d.localPosition, boxSize),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        FittedBox(
                          fit: BoxFit.cover,
                          clipBehavior: Clip.hardEdge,
                          child: SizedBox(
                            width: quarterTurns.isOdd
                                ? cam.height.toDouble()
                                : cam.width.toDouble(),
                            height: quarterTurns.isOdd
                                ? cam.width.toDouble()
                                : cam.height.toDouble(),
                            child: Transform.flip(
                              flipX: cam.facing == 'front',
                              child: RotatedBox(
                                quarterTurns: quarterTurns,
                                child: Texture(textureId: cam.textureId!),
                              ),
                            ),
                          ),
                        ),
                        // Live Reticle Crosshair
                        Positioned(
                          left: rx - 22,
                          top: ry - 22,
                          child: IgnorePointer(
                            child: Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white,
                                  width: 2.2,
                                ),
                                boxShadow: const [
                                  BoxShadow(color: Colors.black54, blurRadius: 8),
                                ],
                              ),
                              alignment: Alignment.center,
                              child: Container(
                                width: 16,
                                height: 16,
                                decoration: BoxDecoration(
                                  color: _selectedColor,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white, width: 1.8),
                                ),
                              ),
                            ),
                          ),
                        ),
                        // Live HEX chip pill above bottom bar
                        Positioned(
                          left: 10,
                          top: 10,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.62),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 11,
                                  height: 11,
                                  decoration: BoxDecoration(
                                    color: _selectedColor,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: Colors.white, width: 1.2),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '${info.hex} • ${info.name}',
                                  style: GoogleFonts.jetBrainsMono(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            // Camera controls strip
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              color: const Color(0xFF111216),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _camCtrlBtn(
                    icon: _liveCameraFrozen
                        ? Icons.play_arrow_rounded
                        : Icons.pause_rounded,
                    label: _liveCameraFrozen ? 'Resume' : 'Freeze',
                    active: _liveCameraFrozen,
                    onTap: _toggleFreezeLive,
                  ),
                  _camCtrlBtn(
                    icon: Icons.bookmark_add_rounded,
                    label: 'Snap',
                    active: true,
                    onTap: () => _saveSwatch(_selectedColor),
                  ),
                  if (cam.hasFlash && cam.facing == 'back')
                    _camCtrlBtn(
                      icon: cam.torchEnabled
                          ? Icons.flash_on_rounded
                          : Icons.flash_off_rounded,
                      label: 'Torch',
                      active: cam.torchEnabled,
                      onTap: _toggleLiveTorch,
                    ),
                  _camCtrlBtn(
                    icon: Icons.cameraswitch_rounded,
                    label: 'Flip',
                    active: false,
                    onTap: _flipLiveCamera,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _camCtrlBtn({
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    final c = active ? const Color(0xFFFACC15) : Colors.white;
    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: c),
            const SizedBox(height: 2),
            Text(
              label,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
                color: c.withValues(alpha: 0.92),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildImageEyedropper(StationeryTheme theme, ColorFormats info) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final boxW = constraints.maxWidth;
        final aspect = _imgWidth > 0 && _imgHeight > 0
            ? (_imgWidth / _imgHeight).clamp(0.7, 2.2)
            : 1.4;
        final boxH = (boxW / aspect).clamp(150.0, 260.0);
        final sx = (_samplePointNorm?.dx ?? 0.5) * boxW;
        final sy = (_samplePointNorm?.dy ?? 0.5) * boxH;
        return GestureDetector(
          onTapDown: (d) {
            setState(() => _isDraggingImage = true);
            _sampleAtLocal(d.localPosition, Size(boxW, boxH));
          },
          onPanUpdate: (d) => _sampleAtLocal(d.localPosition, Size(boxW, boxH)),
          onPanEnd: (_) => setState(() => _isDraggingImage = false),
          onTapUp: (_) => setState(() => _isDraggingImage = false),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Stack(
              children: [
                SizedBox(
                  width: boxW,
                  height: boxH,
                  child: Image.memory(_imageBytes!, fit: BoxFit.fill),
                ),
                if (_samplePointNorm != null)
                  Positioned(
                    left: (sx - 15).clamp(0.0, math.max(0.0, boxW - 30)),
                    top: (sy - 15).clamp(0.0, math.max(0.0, boxH - 30)),
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: _selectedColor,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2.6),
                        boxShadow: const [
                          BoxShadow(color: Colors.black54, blurRadius: 8),
                        ],
                      ),
                    ),
                  ),
                if (_isDraggingImage && _samplePointNorm != null)
                  Positioned(
                    left: (sx - 42).clamp(6.0, math.max(6.0, boxW - 90)),
                    top: (sy - 52).clamp(6.0, math.max(6.0, boxH - 34)),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.78),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        info.hex,
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _modeTab(
    StationeryTheme theme,
    String label,
    _ColorTabMode mode,
    IconData icon,
  ) {
    final selected = _tabMode == mode;
    final fg =
        selected ? ToolerTokens.onColor(theme.primary) : theme.textSecondary;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          SoundService().playTap();
          setState(() => _tabMode = mode);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 36,
          decoration: BoxDecoration(
            color: selected ? theme.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: fg),
              const SizedBox(width: 4),
              Text(
                label,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFormatsPanel(StationeryTheme theme, ColorFormats info) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('cp_hex_input'),
            controller: _hexCtrl,
            onChanged: (v) {
              final parsed = ColorPaletteUtils.parseHex(v);
              if (parsed != null) _setColor(parsed, syncHex: false);
            },
            style: GoogleFonts.jetBrainsMono(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: theme.text,
            ),
            decoration: InputDecoration(
              labelText: 'Enter HEX (#RRGGBB)',
              labelStyle: GoogleFonts.plusJakartaSans(
                fontSize: 11.5,
                color: theme.textSecondary,
              ),
              filled: true,
              fillColor: theme.bg,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(11),
              ),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          _copyRow(theme, 'HEX', info.hex),
          Divider(color: theme.border, height: 12),
          _copyRow(theme, 'RGB', info.rgb),
          Divider(color: theme.border, height: 12),
          _copyRow(theme, 'HSL', info.hsl),
          Divider(color: theme.border, height: 12),
          _copyRow(theme, 'HSV', info.hsv),
          Divider(color: theme.border, height: 12),
          _copyRow(theme, 'CMYK', info.cmyk),
          Divider(color: theme.border, height: 12),
          _copyRow(theme, 'Dart', info.flutterHex),
        ],
      ),
    );
  }

  Widget _buildSlidersPanel(StationeryTheme theme, ColorFormats info) {
    final hsl = HSLColor.fromColor(_selectedColor);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sliderRow(
            theme,
            'R',
            (_selectedColor.r * 255).round(),
            255,
            const Color(0xFFF43F5E),
            (v) => _setColor(Color.fromARGB(
              255,
              v.round(),
              (_selectedColor.g * 255).round(),
              (_selectedColor.b * 255).round(),
            )),
          ),
          _sliderRow(
            theme,
            'G',
            (_selectedColor.g * 255).round(),
            255,
            const Color(0xFF10B981),
            (v) => _setColor(Color.fromARGB(
              255,
              (_selectedColor.r * 255).round(),
              v.round(),
              (_selectedColor.b * 255).round(),
            )),
          ),
          _sliderRow(
            theme,
            'B',
            (_selectedColor.b * 255).round(),
            255,
            const Color(0xFF3B82F6),
            (v) => _setColor(Color.fromARGB(
              255,
              (_selectedColor.r * 255).round(),
              (_selectedColor.g * 255).round(),
              v.round(),
            )),
          ),
          Divider(color: theme.border, height: 16),
          _sliderRow(
            theme,
            'H°',
            hsl.hue.round(),
            360,
            theme.primary,
            (v) => _setColor(hsl.withHue(v.clamp(0.0, 360.0)).toColor()),
          ),
          _sliderRow(
            theme,
            'S%',
            (hsl.saturation * 100).round(),
            100,
            theme.primary,
            (v) => _setColor(
              hsl.withSaturation((v / 100.0).clamp(0.0, 1.0)).toColor(),
            ),
          ),
          _sliderRow(
            theme,
            'L%',
            (hsl.lightness * 100).round(),
            100,
            theme.primary,
            (v) => _setColor(
              hsl.withLightness((v / 100.0).clamp(0.0, 1.0)).toColor(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHarmonyPanel(StationeryTheme theme, List<Color> harmony) {
    final modes = [
      ('analogous', 'Analogous'),
      ('complementary', 'Complementary'),
      ('split', 'Split'),
      ('triadic', 'Triadic'),
      ('tetradic', 'Tetradic'),
      ('monochrome', 'Monochrome'),
    ];
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: modes.map((entry) {
              final selected = _harmonyMode == entry.$1;
              return GestureDetector(
                onTap: () {
                  SoundService().playTap();
                  setState(() => _harmonyMode = entry.$1);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: selected ? theme.primary : theme.bg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: selected ? theme.primary : theme.border,
                    ),
                  ),
                  child: Text(
                    entry.$2,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: selected
                          ? ToolerTokens.onColor(theme.primary)
                          : theme.text,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          _swatchRow(harmony),
        ],
      ),
    );
  }

  Widget _swatchRow(List<Color> colors) {
    return Row(
      children: colors.map((c) {
        final hex = ColorPaletteUtils.toHex(c);
        return Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: GestureDetector(
              onTap: () {
                SoundService().playTap();
                _setColor(c);
              },
              onLongPress: () => _saveSwatch(c),
              child: Column(
                children: [
                  Container(
                    height: 48,
                    decoration: BoxDecoration(
                      color: c,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: c == _selectedColor
                            ? Colors.white
                            : widget.theme.border,
                        width: c == _selectedColor ? 2.4 : 1,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    hex,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 8.5,
                      fontWeight: FontWeight.w700,
                      color: widget.theme.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _copyRow(StationeryTheme theme, String label, String value) {
    return Row(
      children: [
        SizedBox(
          width: 44,
          child: Text(
            label,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: theme.textSecondary,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.jetBrainsMono(
              fontSize: 11.8,
              fontWeight: FontWeight.w700,
              color: theme.text,
            ),
          ),
        ),
        IconButton(
          constraints: const BoxConstraints(),
          padding: const EdgeInsets.all(5),
          icon: Icon(
            _copiedBadge == label ? Icons.check_rounded : Icons.copy_rounded,
            size: 16,
            color: _copiedBadge == label
                ? const Color(0xFF10B981)
                : theme.primary,
          ),
          onPressed: () => _copyValue(label, value),
        ),
      ],
    );
  }

  Widget _sliderRow(
    StationeryTheme theme,
    String channel,
    int value,
    double maxVal,
    Color activeColor,
    ValueChanged<double> onChanged,
  ) {
    return Row(
      children: [
        SizedBox(
          width: 24,
          child: Text(
            channel,
            style: GoogleFonts.jetBrainsMono(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: activeColor,
            ),
          ),
        ),
        Expanded(
          child: Slider(
            value: value.toDouble().clamp(0.0, maxVal),
            min: 0,
            max: maxVal,
            activeColor: activeColor,
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 34,
          child: Text(
            '$value',
            textAlign: TextAlign.end,
            style: GoogleFonts.jetBrainsMono(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: theme.text,
            ),
          ),
        ),
      ],
    );
  }
}
