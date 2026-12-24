import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../models/task_model.dart';
import '../services/media_tools_service.dart';
import '../services/sound_service.dart';
import '../services/storage_service.dart';
import '../theme/stationery_theme.dart';
import '../utils/color_palette_utils.dart';
import '../widgets_3d/bouncy_tap.dart';
import 'character_illustrations_screen.dart';

/// Dedicated Tool: Color Picker & Palette Extractor (HEX / RGB / HSL, image eyedropper,
/// harmony generator, and Character Studio / Tasks export).
class ColorPickerScreen extends StatefulWidget {
  final StationeryTheme theme;

  const ColorPickerScreen({super.key, required this.theme});

  @override
  State<ColorPickerScreen> createState() => _ColorPickerScreenState();
}

class _ColorPickerScreenState extends State<ColorPickerScreen> {
  final MediaToolsService _media = MediaToolsService();
  late Color _selectedColor;
  late final TextEditingController _hexCtrl;

  Uint8List? _imageBytes;
  Uint8List? _rgbaBytes;
  int _imgWidth = 0;
  int _imgHeight = 0;
  Offset? _samplePointNorm;
  List<Color> _extractedPalette = const [];
  String _harmonyMode = 'analogous';
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _selectedColor = widget.theme.primary;
    _hexCtrl = TextEditingController(text: ColorPaletteUtils.toHex(_selectedColor));
  }

  @override
  void dispose() {
    _hexCtrl.dispose();
    super.dispose();
  }

  void _setColor(Color c, {bool syncHex = true}) {
    setState(() {
      _selectedColor = c;
      if (syncHex) _hexCtrl.text = ColorPaletteUtils.toHex(c);
    });
  }

  Future<void> _loadImage({required bool fromCamera}) async {
    SoundService().playClick();
    final res = fromCamera ? await _media.captureImage() : await _media.pickImage();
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
      final byteData = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      final w = img.width;
      final h = img.height;
      img.dispose();
      codec.dispose();

      if (byteData == null || !mounted) return;
      final rgba = byteData.buffer.asUint8List();
      final palette = ColorPaletteUtils.extractPaletteFromRgba(rgba, maxColors: 6);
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
    final sampled = Color.fromARGB(255, rgba[idx], rgba[idx + 1], rgba[idx + 2]);
    _samplePointNorm = Offset(nx, ny);
    _setColor(sampled);
  }

  Future<void> _copyValue(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    SoundService().playTap();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Copied $label: $value'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _exportPaletteCss() async {
    final palette = _activeExportPalette();
    final css = palette
        .asMap()
        .entries
        .map((e) => '--tooler-swatch-${e.key + 1}: ${ColorPaletteUtils.toHex(e.value)};')
        .join('\n');
    await Clipboard.setData(ClipboardData(text: css));
    SoundService().playSuccess();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Copied CSS palette variables to clipboard.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _savePaletteToNotes() async {
    final palette = _activeExportPalette();
    final lines = palette.map((c) {
      final f = ColorPaletteUtils.describe(c);
      return '${f.hex}  •  ${f.rgb}  •  ${f.hsl}';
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
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Saved palette to Tasks & Notes.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  List<Color> _activeExportPalette() => _extractedPalette.isNotEmpty
      ? _extractedPalette
      : ColorPaletteUtils.buildHarmony(_selectedColor, mode: _harmonyMode);

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final info = ColorPaletteUtils.describe(_selectedColor);
    final harmony = ColorPaletteUtils.buildHarmony(_selectedColor, mode: _harmonyMode);
    final onSwatch = ToolerTokens.onColor(_selectedColor);

    return Scaffold(
      backgroundColor: theme.bg,
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Active Color Hero Preview Swatch
              Container(
                key: const ValueKey('color_picker_preview_swatch'),
                height: 112,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: _selectedColor,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: theme.border, width: 1.2),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          info.hex,
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                            color: onSwatch,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: onSwatch.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            'WCAG ${ToolerTokens.contrastRatio(_selectedColor, onSwatch).toStringAsFixed(1)}:1',
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: onSwatch,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      '${info.rgb}  •  ${info.hsl}',
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: onSwatch.withValues(alpha: 0.9),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              // Camera & Gallery pickers
              Row(
                children: [
                  Expanded(
                    child: BouncyTap(
                      key: const ValueKey('cp_camera_btn'),
                      onTap: () => _loadImage(fromCamera: true),
                      child: Container(
                        height: 44,
                        decoration: BoxDecoration(
                          color: theme.primary,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        alignment: Alignment.center,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.photo_camera_rounded,
                                size: 17, color: ToolerTokens.onColor(theme.primary)),
                            const SizedBox(width: 6),
                            Text(
                              'Camera',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: ToolerTokens.onColor(theme.primary),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: BouncyTap(
                      key: const ValueKey('cp_gallery_btn'),
                      onTap: () => _loadImage(fromCamera: false),
                      child: Container(
                        height: 44,
                        decoration: BoxDecoration(
                          color: theme.cardBg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: theme.border, width: 1.2),
                        ),
                        alignment: Alignment.center,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.colorize_rounded, size: 17, color: theme.primary),
                            const SizedBox(width: 6),
                            Text(
                              'Pick Image',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13,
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
                    color: theme.textSecondary,
                  ),
                ),
              ],
              // Interactive Image Eyedropper Surface
              if (_imageBytes != null) ...[
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final boxW = constraints.maxWidth;
                    final aspect = _imgWidth > 0 && _imgHeight > 0
                        ? (_imgWidth / _imgHeight).clamp(0.7, 2.2)
                        : 1.4;
                    final boxH = (boxW / aspect).clamp(140.0, 260.0);
                    return GestureDetector(
                      onTapDown: (d) => _sampleAtLocal(d.localPosition, Size(boxW, boxH)),
                      onPanUpdate: (d) => _sampleAtLocal(d.localPosition, Size(boxW, boxH)),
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
                                left: _samplePointNorm!.dx * boxW - 14,
                                top: _samplePointNorm!.dy * boxH - 14,
                                child: Container(
                                  width: 28,
                                  height: 28,
                                  decoration: BoxDecoration(
                                    color: _selectedColor,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: Colors.white, width: 2.5),
                                    boxShadow: const [
                                      BoxShadow(color: Colors.black54, blurRadius: 6),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
              if (_extractedPalette.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  'Extracted Palette',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: theme.text,
                  ),
                ),
                const SizedBox(height: 8),
                _swatchRow(_extractedPalette),
              ],
              const SizedBox(height: 14),
              // Format Copy Cards + Manual HEX Entry
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: theme.cardBg,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: theme.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _copyRow(theme, 'HEX', info.hex),
                    Divider(color: theme.border, height: 14),
                    _copyRow(theme, 'RGB', info.rgb),
                    Divider(color: theme.border, height: 14),
                    _copyRow(theme, 'HSL', info.hsl),
                    Divider(color: theme.border, height: 14),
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
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    _sliderRow(theme, 'R', (_selectedColor.r * 255).round(), const Color(0xFFF43F5E), (v) {
                      _setColor(Color.fromARGB(255, v, (_selectedColor.g * 255).round(), (_selectedColor.b * 255).round()));
                    }),
                    _sliderRow(theme, 'G', (_selectedColor.g * 255).round(), const Color(0xFF10B981), (v) {
                      _setColor(Color.fromARGB(255, (_selectedColor.r * 255).round(), v, (_selectedColor.b * 255).round()));
                    }),
                    _sliderRow(theme, 'B', (_selectedColor.b * 255).round(), const Color(0xFF3B82F6), (v) {
                      _setColor(Color.fromARGB(255, (_selectedColor.r * 255).round(), (_selectedColor.g * 255).round(), v));
                    }),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              // Harmony Strip
              Text(
                'Color Harmony',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: theme.text,
                ),
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final m in ['analogous', 'complementary', 'triadic', 'monochrome'])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(m[0].toUpperCase() + m.substring(1)),
                          selected: _harmonyMode == m,
                          onSelected: (_) => setState(() => _harmonyMode = m),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              _swatchRow(harmony),
              const SizedBox(height: 14),
              // Export actions + Character Studio tie-in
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
                          border: Border.all(color: theme.primary, width: 1.3),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          'Copy CSS',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: theme.primary,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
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
                  const SizedBox(width: 8),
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
              child: Column(
                children: [
                  Container(
                    height: 44,
                    decoration: BoxDecoration(
                      color: c,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: c == _selectedColor ? Colors.white : widget.theme.border,
                        width: c == _selectedColor ? 2.4 : 1,
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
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
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: theme.textSecondary,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: GoogleFonts.jetBrainsMono(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: theme.text,
            ),
          ),
        ),
        IconButton(
          constraints: const BoxConstraints(),
          padding: const EdgeInsets.all(6),
          icon: Icon(Icons.copy_rounded, size: 16, color: theme.primary),
          onPressed: () => _copyValue(label, value),
        ),
      ],
    );
  }

  Widget _sliderRow(
    StationeryTheme theme,
    String channel,
    int value,
    Color activeColor,
    ValueChanged<int> onChanged,
  ) {
    return Row(
      children: [
        SizedBox(
          width: 18,
          child: Text(
            channel,
            style: GoogleFonts.jetBrainsMono(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: activeColor,
            ),
          ),
        ),
        Expanded(
          child: Slider(
            value: value.toDouble(),
            min: 0,
            max: 255,
            activeColor: activeColor,
            onChanged: (v) => onChanged(v.round()),
          ),
        ),
        SizedBox(
          width: 30,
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
