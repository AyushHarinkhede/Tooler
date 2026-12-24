import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../models/task_model.dart';
import '../services/media_tools_service.dart';
import '../services/sound_service.dart';
import '../services/storage_service.dart';
import '../theme/stationery_theme.dart';
import '../widgets_3d/bouncy_tap.dart';

/// Dedicated Tool: On-Device OCR Text Scanner (Camera / Gallery -> Copy or Save to Tasks & Notes).
class OcrScannerScreen extends StatefulWidget {
  final StationeryTheme theme;

  const OcrScannerScreen({super.key, required this.theme});

  @override
  State<OcrScannerScreen> createState() => _OcrScannerScreenState();
}

class _OcrScannerScreenState extends State<OcrScannerScreen> {
  final MediaToolsService _media = MediaToolsService();
  final TextEditingController _textCtrl = TextEditingController();

  Uint8List? _imageBytes;
  String? _imageName;
  bool _isScanning = false;
  int _blockCount = 0;
  String? _statusMessage;
  bool _isError = false;

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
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
      _imageName = picked.name ?? (fromCamera ? 'Camera Capture' : 'Selected Image');
    });

    final ocr = await _media.recognizeText(picked.bytes!);
    if (!mounted) return;
    setState(() {
      _isScanning = false;
      if (ocr.ok) {
        _textCtrl.text = ocr.text;
        _blockCount = ocr.blockCount;
        _isError = false;
        _statusMessage = ocr.text.trim().isEmpty
            ? 'No readable text detected in this image.'
            : 'Extracted ${ocr.blockCount} text block${ocr.blockCount == 1 ? '' : 's'} on-device.';
        if (ocr.text.trim().isNotEmpty) SoundService().playSuccess();
      } else {
        _isError = true;
        _statusMessage = ocr.error ?? 'On-device OCR failed.';
      }
    });
  }

  Future<void> _copyText() async {
    final text = _textCtrl.text.trim();
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    SoundService().playSuccess();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Copied scanned text to clipboard.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _saveToTasks() async {
    final text = _textCtrl.text.trim();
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
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Saved extracted text to Tasks & Notes.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final words = _textCtrl.text.trim().isEmpty
        ? 0
        : _textCtrl.text.trim().split(RegExp(r'\s+')).length;
    final chars = _textCtrl.text.length;

    return Scaffold(
      backgroundColor: theme.bg,
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Privacy & Offline badge banner
              Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: theme.lavenderCard,
                  borderRadius: BorderRadius.circular(ToolerTokens.radiusInner),
                  border: Border.all(
                    color: theme.primary.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(Icons.document_scanner_rounded,
                        color: theme.primary, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'On-device OCR powered locally on Android. Images never leave your phone.',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          height: 1.35,
                          color: theme.text,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              // Capture / Pick action row
              Row(
                children: [
                  Expanded(
                    child: BouncyTap(
                      key: const ValueKey('ocr_camera_btn'),
                      onTap: _isScanning ? null : () => _loadAndScan(fromCamera: true),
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
                            const SizedBox(width: 8),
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
                      onTap: _isScanning ? null : () => _loadAndScan(fromCamera: false),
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
                            Icon(Icons.photo_library_outlined,
                                size: 18, color: theme.primary),
                            const SizedBox(width: 8),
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
                LinearProgressIndicator(
                  color: theme.primary,
                  backgroundColor: theme.border.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(8),
                ),
              ],
              if (_statusMessage != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    color: (_isError
                            ? const Color(0xFFE11D48)
                            : const Color(0xFF10B981))
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _isError
                          ? const Color(0xFFE11D48)
                          : const Color(0xFF10B981),
                    ),
                  ),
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
              if (_imageBytes != null) ...[
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    constraints: const BoxConstraints(maxHeight: 200),
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: theme.cardBg,
                      border: Border.all(color: theme.border),
                    ),
                    child: Image.memory(
                      _imageBytes!,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
                if (_imageName != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _imageName!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 10.5,
                      color: theme.textSecondary,
                    ),
                  ),
                ],
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  Text(
                    'Extracted Text',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: theme.text,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '$_blockCount blk • $words w • $chars ch',
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: theme.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.cardBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: theme.border, width: 1.2),
                ),
                child: TextField(
                  key: const ValueKey('ocr_result_field'),
                  controller: _textCtrl,
                  minLines: 6,
                  maxLines: 14,
                  onChanged: (_) => setState(() {}),
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13.5,
                    height: 1.45,
                    color: theme.text,
                  ),
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    hintText:
                        'Capture a document/receipt or pick an image to extract editable text here.',
                    hintStyle: GoogleFonts.plusJakartaSans(
                      fontSize: 12.5,
                      color: theme.textSecondary.withValues(alpha: 0.72),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: BouncyTap(
                      key: const ValueKey('ocr_copy_btn'),
                      onTap: _textCtrl.text.trim().isEmpty ? null : _copyText,
                      child: Container(
                        height: 46,
                        decoration: BoxDecoration(
                          color: theme.cardBg,
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(color: theme.primary, width: 1.3),
                        ),
                        alignment: Alignment.center,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.copy_rounded, size: 17, color: theme.primary),
                            const SizedBox(width: 6),
                            Text(
                              'Copy Text',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: theme.primary,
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
                      onTap: _textCtrl.text.trim().isEmpty ? null : _saveToTasks,
                      child: Container(
                        height: 46,
                        decoration: BoxDecoration(
                          color: theme.primary,
                          borderRadius: BorderRadius.circular(13),
                        ),
                        alignment: Alignment.center,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.note_add_outlined,
                              size: 17,
                              color: ToolerTokens.onColor(theme.primary),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Save to Notes',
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
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
