import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../models/task_model.dart';
import '../services/media_tools_service.dart';
import '../services/sound_service.dart';
import '../services/storage_service.dart';
import '../theme/stationery_theme.dart';
import '../widgets_3d/bouncy_tap.dart';

enum _OcrViewMode { formatted, words, edit }

/// Dedicated Tool: On-Device OCR Text Scanner with structured block cards,
/// interactive word chips, smart entity extraction, text cleanup & Tasks export.
class OcrScannerScreen extends StatefulWidget {
  final StationeryTheme theme;

  const OcrScannerScreen({super.key, required this.theme});

  @override
  State<OcrScannerScreen> createState() => _OcrScannerScreenState();
}

class _OcrScannerScreenState extends State<OcrScannerScreen> {
  final MediaToolsService _media = MediaToolsService();
  final TextEditingController _textCtrl = TextEditingController();
  final TextEditingController _wordSearchCtrl = TextEditingController();

  Uint8List? _imageBytes;
  String? _imageName;
  bool _isScanning = false;
  List<OcrTextBlock> _blocks = const [];
  int _blockCount = 0;
  String? _statusMessage;
  bool _isError = false;
  _OcrViewMode _viewMode = _OcrViewMode.formatted;
  final Set<int> _selectedWordIndices = <int>{};
  String _copiedBadge = '';

  @override
  void dispose() {
    _textCtrl.dispose();
    _wordSearchCtrl.dispose();
    super.dispose();
  }

  List<String> get _allWords {
    final fromText = _textCtrl.text.trim();
    if (fromText.isEmpty) return const [];
    if (_blocks.isNotEmpty && _viewMode != _OcrViewMode.edit) {
      final collected = <String>[];
      for (final b in _blocks) {
        if (b.words.isNotEmpty) {
          collected.addAll(b.words);
        } else {
          collected.addAll(
            b.text.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty),
          );
        }
      }
      if (collected.isNotEmpty) return collected;
    }
    return fromText.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  }

  List<OcrTextBlock> get _effectiveBlocks {
    if (_blocks.isNotEmpty) return _blocks;
    final raw = _textCtrl.text.trim();
    if (raw.isEmpty) return const [];
    final chunks = raw
        .split(RegExp(r'\n\s*\n'))
        .map((c) => c.trim())
        .where((c) => c.isNotEmpty)
        .toList();
    return chunks
        .map(
          (c) => OcrTextBlock(
            text: c,
            lines: c
                .split('\n')
                .map((l) => l.trim())
                .where((l) => l.isNotEmpty)
                .toList(),
            words: c.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList(),
          ),
        )
        .toList();
  }

  List<({String label, String value, IconData icon})> _extractSmartEntities(
    String text,
  ) {
    final items = <({String label, String value, IconData icon})>[];
    final seen = <String>{};

    void addUnique(String label, String raw, IconData icon) {
      final v = raw.trim();
      if (v.isEmpty || !seen.add('$label:$v')) return;
      items.add((label: label, value: v, icon: icon));
    }

    for (final m in RegExp(r'https?://[^\s<>"]+').allMatches(text)) {
      addUnique('URL', m.group(0)!, Icons.link_rounded);
    }
    for (final m
        in RegExp(r'[\w.+-]+@[\w-]+\.[\w.-]+').allMatches(text)) {
      addUnique('Email', m.group(0)!, Icons.alternate_email_rounded);
    }
    for (final m
        in RegExp(r'(?:\+?\d[\d\s\-()]{6,}\d)').allMatches(text)) {
      final clean = m.group(0)!.replaceAll(RegExp(r'\s+'), ' ');
      final digits = clean.replaceAll(RegExp(r'\D'), '');
      if (digits.length >= 7 && digits.length <= 15) {
        addUnique('Phone', clean, Icons.phone_outlined);
      }
    }
    return items.take(8).toList();
  }

  Future<void> _loadAndScan({required bool fromCamera}) async {
    if (_isScanning) return;
    SoundService().playClick();
    setState(() {
      _isScanning = true;
      _statusMessage = null;
      _isError = false;
    });

    final picked =
        fromCamera ? await _media.captureImage() : await _media.pickImage();
    if (!mounted) return;
    if (!picked.ok || picked.bytes == null) {
      setState(() {
        _isScanning = false;
        if (!picked.cancelled) {
          _isError = true;
          _statusMessage = picked.error ?? 'Could not load image.';
        }
      });
      return;
    }

    setState(() {
      _imageBytes = picked.bytes;
      _imageName =
          picked.name ?? (fromCamera ? 'Camera Capture' : 'Selected Image');
    });

    await _runOcrOnBytes(picked.bytes!);
  }

  Future<void> _runOcrOnBytes(Uint8List bytes) async {
    setState(() {
      _isScanning = true;
      _statusMessage = null;
      _isError = false;
    });
    final ocr = await _media.recognizeText(bytes);
    if (!mounted) return;
    setState(() {
      _isScanning = false;
      _selectedWordIndices.clear();
      if (ocr.ok) {
        _textCtrl.text = ocr.text;
        _blocks = ocr.blocks;
        _blockCount = ocr.blockCount > 0 ? ocr.blockCount : _effectiveBlocks.length;
        _isError = false;
        _statusMessage = ocr.text.trim().isEmpty
            ? 'No readable text detected.'
            : 'Extracted $_blockCount block${_blockCount == 1 ? '' : 's'} locally.';
        if (ocr.text.trim().isNotEmpty) {
          SoundService().playSuccess();
          _viewMode = _OcrViewMode.formatted;
        }
      } else {
        _isError = true;
        _statusMessage = ocr.error ?? 'On-device OCR failed.';
      }
    });
  }

  Future<void> _copyValue(String value, {String label = 'Copied'}) async {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: trimmed));
    HapticFeedback.lightImpact();
    SoundService().playSuccess();
    if (!mounted) return;
    setState(() => _copiedBadge = label);
    Future.delayed(const Duration(milliseconds: 1400), () {
      if (mounted && _copiedBadge == label) {
        setState(() => _copiedBadge = '');
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          trimmed.length > 48 ? '$label (${trimmed.substring(0, 48)}…)' : '$label: $trimmed',
        ),
        duration: const Duration(milliseconds: 1400),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _saveToTasks([String? overrideText]) async {
    final text = (overrideText ?? _textCtrl.text).trim();
    if (text.isEmpty) return;
    SoundService().playSpecialClick();
    final firstLine = text.split('\n').first.trim();
    final title = firstLine.length > 48
        ? '${firstLine.substring(0, 48)}…'
        : (firstLine.isEmpty ? 'OCR Scan Note' : firstLine);
    final storage = StorageService();
    final existing = await storage.loadTasks();
    final newTask = TaskItem(
      id: DateTime.now().millisecondsSinceEpoch,
      text: title,
      notes: text,
      category: 'Ideas',
    );
    await storage.saveTasks([newTask, ...existing]);
    if (!mounted) return;
    SoundService().playSuccess();
    setState(() {
      _isError = false;
      _statusMessage = 'Saved to Tasks & Notes ("$title").';
    });
  }

  void _applyTextTransform(String mode) {
    final cur = _textCtrl.text;
    if (cur.trim().isEmpty) return;
    SoundService().playTap();
    String next = cur;
    switch (mode) {
      case 'clean':
        next = cur
            .split('\n')
            .map((l) => l.trim().replaceAll(RegExp(r'\s+'), ' '))
            .where((l) => l.isNotEmpty)
            .join('\n');
        break;
      case 'upper':
        next = cur.toUpperCase();
        break;
      case 'lower':
        next = cur.toLowerCase();
        break;
      case 'title':
        next = cur.replaceAllMapped(
          RegExp(r'\b([a-zA-Z])'),
          (m) => m.group(1)!.toUpperCase(),
        );
        break;
      case 'clear':
        next = '';
        _blocks = const [];
        _blockCount = 0;
        _selectedWordIndices.clear();
        break;
    }
    setState(() {
      _textCtrl.text = next;
      if (mode != 'clear') {
        _blocks = const [];
      }
    });
  }

  void _openImageViewer() {
    final bytes = _imageBytes;
    if (bytes == null) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Stack(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: InteractiveViewer(
                minScale: 1,
                maxScale: 4,
                child: Image.memory(bytes, fit: BoxFit.contain),
              ),
            ),
            Positioned(
              top: 10,
              right: 10,
              child: IconButton(
                style: IconButton.styleFrom(
                  backgroundColor: Colors.black54,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.of(ctx).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final hasText = _textCtrl.text.trim().isNotEmpty;
    final blocks = _effectiveBlocks;
    final words = _allWords;
    final lineCount = hasText
        ? _textCtrl.text
            .split('\n')
            .where((l) => l.trim().isNotEmpty)
            .length
        : 0;
    final charCount = _textCtrl.text.length;
    final entities = hasText
        ? _extractSmartEntities(_textCtrl.text)
        : const <({String label, String value, IconData icon})>[];

    return Scaffold(
      backgroundColor: theme.bg,
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Offline privacy strip
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                decoration: BoxDecoration(
                  color: theme.lavenderCard,
                  borderRadius: BorderRadius.circular(ToolerTokens.radiusInner),
                  border: Border.all(
                    color: theme.primary.withValues(alpha: 0.32),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: theme.primary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.document_scanner_rounded,
                        color: theme.primary,
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'On-device OCR — scanned text stays completely offline.',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          height: 1.32,
                          color: theme.text,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // 2. Capture / Gallery Actions
              Row(
                children: [
                  Expanded(
                    child: BouncyTap(
                      key: const ValueKey('ocr_camera_btn'),
                      onTap: _isScanning
                          ? null
                          : () => _loadAndScan(fromCamera: true),
                      child: Container(
                        height: 48,
                        decoration: BoxDecoration(
                          color: theme.primary,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        alignment: Alignment.center,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.photo_camera_rounded,
                              size: 18,
                              color: ToolerTokens.onColor(theme.primary),
                            ),
                            const SizedBox(width: 7),
                            Text(
                              'Scan Camera',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: ToolerTokens.onColor(theme.primary),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: BouncyTap(
                      key: const ValueKey('ocr_gallery_btn'),
                      onTap: _isScanning
                          ? null
                          : () => _loadAndScan(fromCamera: false),
                      child: Container(
                        height: 48,
                        decoration: BoxDecoration(
                          color: theme.cardBg,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: theme.border, width: 1.2),
                        ),
                        alignment: Alignment.center,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.photo_library_outlined,
                              size: 18,
                              color: theme.primary,
                            ),
                            const SizedBox(width: 7),
                            Text(
                              'Pick Image',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13.5,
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

              if (_isScanning) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: theme.cardBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: theme.border),
                  ),
                  child: Column(
                    children: [
                      LinearProgressIndicator(
                        color: theme.primary,
                        backgroundColor: theme.border.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Reading text on-device…',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: theme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              if (_statusMessage != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    color: (_isError
                            ? const Color(0xFFE11D48)
                            : const Color(0xFF10B981))
                        .withValues(alpha: 0.13),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: (_isError
                              ? const Color(0xFFE11D48)
                              : const Color(0xFF10B981))
                          .withValues(alpha: 0.55),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _isError
                            ? Icons.error_outline_rounded
                            : Icons.check_circle_rounded,
                        size: 16,
                        color: _isError
                            ? const Color(0xFFE11D48)
                            : const Color(0xFF10B981),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _statusMessage!,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: _isError
                                ? const Color(0xFFE11D48)
                                : const Color(0xFF10B981),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // 3. Scanned Image Card
              if (_imageBytes != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: theme.cardBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: theme.border),
                  ),
                  child: Row(
                    children: [
                      GestureDetector(
                        onTap: _openImageViewer,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(11),
                          child: SizedBox(
                            width: 72,
                            height: 72,
                            child: Image.memory(
                              _imageBytes!,
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _imageName ?? 'Scanned Image',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: theme.text,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Tap thumbnail to zoom',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 10.5,
                                color: theme.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            GestureDetector(
                              onTap: _isScanning
                                  ? null
                                  : () => _runOcrOnBytes(_imageBytes!),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: theme.primary.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  'Rescan',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: theme.primary,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 14),

              // 4. Stats Pills
              Row(
                children: [
                  _statPill(theme, 'Blocks', '${blocks.length}'),
                  const SizedBox(width: 7),
                  _statPill(theme, 'Lines', '$lineCount'),
                  const SizedBox(width: 7),
                  _statPill(theme, 'Words', '${words.length}'),
                  const SizedBox(width: 7),
                  _statPill(theme, 'Chars', '$charCount'),
                ],
              ),
              const SizedBox(height: 12),

              // 5. Smart Detected Entities (URLs / Emails / Phones)
              if (entities.isNotEmpty) ...[
                Text(
                  'Detected Details',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: theme.text,
                  ),
                ),
                const SizedBox(height: 7),
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: entities.map((e) {
                    return BouncyTap(
                      onTap: () => _copyValue(e.value, label: e.label),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: theme.cardBg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: theme.primary.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(e.icon, size: 13.5, color: theme.primary),
                            const SizedBox(width: 5),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 190),
                              child: Text(
                                e.value,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.jetBrainsMono(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: theme.text,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
              ],

              // 6. Mode Segmented Tabs (Formatted / Words / Edit)
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: theme.cardBg,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: theme.border),
                ),
                child: Row(
                  children: [
                    _modeTab(theme, 'Formatted', _OcrViewMode.formatted, Icons.view_agenda_outlined),
                    _modeTab(theme, 'Words', _OcrViewMode.words, Icons.grid_view_rounded),
                    _modeTab(theme, 'Edit', _OcrViewMode.edit, Icons.edit_outlined),
                  ],
                ),
              ),
              const SizedBox(height: 10),

              // 7. Mode Content
              if (_viewMode == _OcrViewMode.formatted)
                _buildFormattedView(theme, blocks)
              else if (_viewMode == _OcrViewMode.words)
                _buildWordsView(theme, words)
              else
                _buildEditView(theme),

              const SizedBox(height: 14),

              // 8. Primary Bottom Actions
              Row(
                children: [
                  Expanded(
                    child: BouncyTap(
                      key: const ValueKey('ocr_copy_btn'),
                      onTap: !hasText
                          ? null
                          : () => _copyValue(_textCtrl.text, label: 'Copied All'),
                      child: Container(
                        height: 46,
                        decoration: BoxDecoration(
                          color: theme.cardBg,
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(
                            color: hasText
                                ? theme.primary
                                : theme.border,
                            width: 1.3,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.copy_rounded,
                              size: 17,
                              color: hasText ? theme.primary : theme.textSecondary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              _copiedBadge == 'Copied All' ? 'Copied' : 'Copy All',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: hasText ? theme.primary : theme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: BouncyTap(
                      key: const ValueKey('ocr_save_task_btn'),
                      onTap: !hasText ? null : () => _saveToTasks(),
                      child: Container(
                        height: 46,
                        decoration: BoxDecoration(
                          color: hasText
                              ? theme.primary
                              : theme.border.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(13),
                        ),
                        alignment: Alignment.center,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.note_add_outlined,
                              size: 17,
                              color: hasText
                                  ? ToolerTokens.onColor(theme.primary)
                                  : theme.textSecondary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Save Note',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: hasText
                                    ? ToolerTokens.onColor(theme.primary)
                                    : theme.textSecondary,
                              ),
                            ),
                          ],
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

  Widget _statPill(StationeryTheme theme, String label, String value) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: BoxDecoration(
          color: theme.cardBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: theme.border),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: GoogleFonts.jetBrainsMono(
                fontSize: 13.5,
                fontWeight: FontWeight.w900,
                color: theme.primary,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              label,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
                color: theme.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _modeTab(
    StationeryTheme theme,
    String label,
    _OcrViewMode mode,
    IconData icon,
  ) {
    final selected = _viewMode == mode;
    final fg = selected ? ToolerTokens.onColor(theme.primary) : theme.textSecondary;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          SoundService().playTap();
          setState(() => _viewMode = mode);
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

  Widget _buildFormattedView(
    StationeryTheme theme,
    List<OcrTextBlock> blocks,
  ) {
    if (blocks.isEmpty) {
      return _emptyCard(
        theme,
        'Scan a receipt, note, or page to view clean readable blocks and words here.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (int i = 0; i < blocks.length; i++) ...[
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: theme.cardBg,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: theme.border, width: 1.1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: theme.primary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'Block ${i + 1}',
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          color: theme.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${blocks[i].words.isNotEmpty ? blocks[i].words.length : blocks[i].text.split(RegExp(r'\s+')).length} words',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: theme.textSecondary,
                      ),
                    ),
                    const Spacer(),
                    BouncyTap(
                      onTap: () => _copyValue(
                        blocks[i].text,
                        label: 'Block ${i + 1}',
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: theme.bg,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: theme.border),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.copy_rounded,
                                size: 12, color: theme.primary),
                            const SizedBox(width: 4),
                            Text(
                              'Copy',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: theme.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 9),
                if (blocks[i].lines.length > 1)
                  ...blocks[i].lines.map(
                    (line) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: SelectableText(
                        line,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13.5,
                          height: 1.48,
                          fontWeight: FontWeight.w600,
                          color: theme.text,
                        ),
                      ),
                    ),
                  )
                else
                  SelectableText(
                    blocks[i].text,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13.5,
                      height: 1.5,
                      fontWeight: FontWeight.w600,
                      color: theme.text,
                    ),
                  ),
              ],
            ),
          ),
          if (i < blocks.length - 1) const SizedBox(height: 9),
        ],
      ],
    );
  }

  Widget _buildWordsView(StationeryTheme theme, List<String> words) {
    if (words.isEmpty) {
      return _emptyCard(
        theme,
        'Extracted words appear here as interactive chips. Tap to copy any word.',
      );
    }

    final query = _wordSearchCtrl.text.trim().toLowerCase();
    final filtered = <({int index, String word})>[];
    for (int i = 0; i < words.length; i++) {
      if (query.isEmpty || words[i].toLowerCase().contains(query)) {
        filtered.add((index: i, word: words[i]));
      }
    }

    final selectedText = _selectedWordIndices.isEmpty
        ? ''
        : (_selectedWordIndices.toList()..sort())
            .where((i) => i >= 0 && i < words.length)
            .map((i) => words[i])
            .join(' ');

    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _wordSearchCtrl,
            onChanged: (_) => setState(() {}),
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12.5,
              color: theme.text,
            ),
            decoration: InputDecoration(
              hintText: 'Filter words… (tap copies · long-press selects)',
              hintStyle: GoogleFonts.plusJakartaSans(
                fontSize: 11.5,
                color: theme.textSecondary,
              ),
              prefixIcon: Icon(
                Icons.search_rounded,
                size: 18,
                color: theme.textSecondary,
              ),
              suffixIcon: query.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close_rounded, size: 16),
                      onPressed: () {
                        _wordSearchCtrl.clear();
                        setState(() {});
                      },
                    ),
              isDense: true,
              filled: true,
              fillColor: theme.bg,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(11),
                borderSide: BorderSide(color: theme.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(11),
                borderSide: BorderSide(color: theme.border),
              ),
            ),
          ),
          if (_selectedWordIndices.isNotEmpty) ...[
            const SizedBox(height: 9),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: theme.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: theme.primary.withValues(alpha: 0.4)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${_selectedWordIndices.length} selected: $selectedText',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: theme.text,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  TextButton(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 30),
                    ),
                    onPressed: () =>
                        _copyValue(selectedText, label: 'Selected'),
                    child: Text(
                      'Copy',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: theme.primary,
                      ),
                    ),
                  ),
                  IconButton(
                    constraints: const BoxConstraints(),
                    padding: const EdgeInsets.all(4),
                    icon: Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: theme.textSecondary,
                    ),
                    onPressed: () =>
                        setState(() => _selectedWordIndices.clear()),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 11),
          if (filtered.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'No matching words found.',
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  color: theme.textSecondary,
                ),
              ),
            )
          else
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: filtered.map((item) {
                final isSelected = _selectedWordIndices.contains(item.index);
                return GestureDetector(
                  onTap: () {
                    if (_selectedWordIndices.isNotEmpty) {
                      setState(() {
                        if (isSelected) {
                          _selectedWordIndices.remove(item.index);
                        } else {
                          _selectedWordIndices.add(item.index);
                        }
                      });
                      HapticFeedback.selectionClick();
                    } else {
                      _copyValue(item.word, label: 'Word');
                    }
                  },
                  onLongPress: () {
                    HapticFeedback.mediumImpact();
                    setState(() {
                      if (isSelected) {
                        _selectedWordIndices.remove(item.index);
                      } else {
                        _selectedWordIndices.add(item.index);
                      }
                    });
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6.5,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected ? theme.primary : theme.bg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isSelected ? theme.primary : theme.border,
                        width: 1.1,
                      ),
                    ),
                    child: Text(
                      item.word,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: isSelected
                            ? ToolerTokens.onColor(theme.primary)
                            : theme.text,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }

  Widget _buildEditView(StationeryTheme theme) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.border, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _formatChip(theme, 'Clean', () => _applyTextTransform('clean')),
                const SizedBox(width: 6),
                _formatChip(theme, 'UPPER', () => _applyTextTransform('upper')),
                const SizedBox(width: 6),
                _formatChip(theme, 'lower', () => _applyTextTransform('lower')),
                const SizedBox(width: 6),
                _formatChip(theme, 'Title', () => _applyTextTransform('title')),
                const SizedBox(width: 6),
                _formatChip(theme, 'Clear', () => _applyTextTransform('clear'),
                    danger: true),
              ],
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('ocr_result_field'),
            controller: _textCtrl,
            minLines: 7,
            maxLines: 16,
            onChanged: (_) => setState(() {
              _blocks = const [];
            }),
            style: GoogleFonts.plusJakartaSans(
              fontSize: 13.5,
              height: 1.5,
              color: theme.text,
            ),
            decoration: InputDecoration(
              border: InputBorder.none,
              hintText:
                  'Capture a document or pick an image to extract editable text here.',
              hintStyle: GoogleFonts.plusJakartaSans(
                fontSize: 12.5,
                color: theme.textSecondary.withValues(alpha: 0.72),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _formatChip(
    StationeryTheme theme,
    String label,
    VoidCallback onTap, {
    bool danger = false,
  }) {
    final c = danger ? const Color(0xFFE11D48) : theme.primary;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: c.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: c.withValues(alpha: 0.32)),
        ),
        child: Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
            color: c,
          ),
        ),
      ),
    );
  }

  Widget _emptyCard(StationeryTheme theme, String message) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 28),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.border),
      ),
      child: Column(
        children: [
          Icon(
            Icons.text_snippet_outlined,
            size: 32,
            color: theme.primary.withValues(alpha: 0.7),
          ),
          const SizedBox(height: 10),
          Text(
            message,
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12.5,
              height: 1.45,
              fontWeight: FontWeight.w600,
              color: theme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
