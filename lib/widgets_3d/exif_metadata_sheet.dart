import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../services/media_tools_service.dart';
import '../services/sound_service.dart';
import '../theme/stationery_theme.dart';
import '../utils/exif_metadata_utils.dart';
import 'bouncy_tap.dart';
import 'tooler_hover_sheet.dart';

/// Modal sheet to inspect and losslessly strip EXIF / XMP / IPTC / PNG text metadata.
/// Reused inside Secure Folder photo viewer and vault toolbar (no duplicate home tile).
class ExifMetadataSheet extends StatefulWidget {
  final StationeryTheme theme;
  final Uint8List? initialBytes;
  final String? initialName;

  const ExifMetadataSheet({
    super.key,
    required this.theme,
    this.initialBytes,
    this.initialName,
  });

  static Future<void> show({
    required BuildContext context,
    required StationeryTheme theme,
    Uint8List? initialBytes,
    String? initialName,
  }) {
    return ToolerHoverSheet.show<void>(
      context: context,
      title: 'EXIF & Metadata',
      subtitle: 'Inspect & Strip Hidden Tags',
      tag: 'Privacy',
      theme: theme,
      child: ExifMetadataSheet(
        theme: theme,
        initialBytes: initialBytes,
        initialName: initialName,
      ),
    );
  }

  @override
  State<ExifMetadataSheet> createState() => _ExifMetadataSheetState();
}

class _ExifMetadataSheetState extends State<ExifMetadataSheet> {
  Uint8List? _bytes;
  String? _fileName;
  ImageMetadataReport? _report;
  String? _statusMessage;
  bool _isError = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialBytes != null && widget.initialBytes!.isNotEmpty) {
      _bytes = widget.initialBytes;
      _fileName = widget.initialName ?? 'vault_photo';
      _report = ExifMetadataUtils.inspect(_bytes!);
    }
  }

  Future<void> _pickPhoto() async {
    SoundService().playClick();
    setState(() {
      _busy = true;
      _statusMessage = null;
      _isError = false;
    });
    final res = await MediaToolsService().pickImage();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (res.ok && res.bytes != null) {
        _bytes = res.bytes;
        _fileName = res.name ?? 'selected_image';
        _report = ExifMetadataUtils.inspect(_bytes!);
      } else if (!res.cancelled) {
        _isError = true;
        _statusMessage = res.error ?? 'Could not open image.';
      }
    });
  }

  Future<void> _stripAndInspect() async {
    final current = _bytes;
    if (current == null || _busy) return;
    SoundService().playSpecialClick();
    setState(() => _busy = true);
    final stripped = ExifMetadataUtils.stripMetadata(current);
    final newReport = ExifMetadataUtils.inspect(stripped.cleanedBytes);
    if (!mounted) return;
    setState(() {
      _bytes = stripped.cleanedBytes;
      _report = newReport;
      _busy = false;
      _isError = false;
      _statusMessage = stripped.removedBytes > 0
          ? 'Stripped ${stripped.removedSegments.length} segments (${stripped.removedBytes} B removed).'
          : 'No removable metadata segments found.';
    });
  }

  Future<void> _saveCleanedCopy() async {
    final current = _bytes;
    if (current == null || _busy) return;
    SoundService().playClick();
    final isPng = ExifMetadataUtils.isPng(current);
    final ext = isPng ? 'png' : 'jpg';
    final baseName = (_fileName ?? 'photo').replaceAll(RegExp(r'\.[^.]+$'), '');
    setState(() => _busy = true);
    final saveRes = await MediaToolsService().saveFile(
      suggestedName: '${baseName}_clean.$ext',
      mimeType: isPng ? 'image/png' : 'image/jpeg',
      bytes: current,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (saveRes.ok) {
        SoundService().playSuccess();
        _isError = false;
        _statusMessage = 'Saved clean copy: ${saveRes.name ?? 'file'}';
      } else if (!saveRes.cancelled) {
        _isError = true;
        _statusMessage = saveRes.error ?? 'Could not save cleaned image.';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final report = _report;

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: theme.lavenderCard,
              borderRadius: BorderRadius.circular(ToolerTokens.radiusInner),
              border: Border.all(color: theme.primary.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                Icon(Icons.privacy_tip_outlined, color: theme.primary, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '100% offline JPEG/PNG parser. Removes EXIF, GPS location, camera model, XMP, IPTC, comments & PNG text chunks losslessly.',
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
          if (_statusMessage != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: (_isError ? const Color(0xFFE11D48) : const Color(0xFF10B981))
                    .withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _isError ? const Color(0xFFE11D48) : const Color(0xFF10B981),
                ),
              ),
              child: Text(
                _statusMessage!,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: _isError ? const Color(0xFFE11D48) : const Color(0xFF10B981),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              Expanded(
                child: BouncyTap(
                  key: const ValueKey('exif_pick_btn'),
                  onTap: _busy ? null : _pickPhoto,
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
                        Icon(Icons.photo_library_outlined, size: 17, color: theme.primary),
                        const SizedBox(width: 6),
                        Text(
                          'Pick Image',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: theme.text,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (report != null) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: BouncyTap(
                    key: const ValueKey('exif_strip_btn'),
                    onTap: _busy || !report.hasRemovableMetadata ? null : _stripAndInspect,
                    child: Container(
                      height: 44,
                      decoration: BoxDecoration(
                        color: report.hasRemovableMetadata
                            ? theme.primary
                            : theme.border.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        report.hasRemovableMetadata ? 'Strip Metadata' : 'Clean ✓',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: report.hasRemovableMetadata
                              ? ToolerTokens.onColor(theme.primary)
                              : theme.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (report != null) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _tagChip(theme, 'Format: ${report.format}', false),
                _tagChip(theme, report.hasGps ? 'GPS Found!' : 'No GPS', report.hasGps),
                _tagChip(theme, report.hasExif ? 'EXIF Present' : 'No EXIF', report.hasExif),
                if (report.hasXmpOrIptc) _tagChip(theme, 'XMP / IPTC', true),
                if (report.hasCommentsOrText) _tagChip(theme, 'Text / Comment', true),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: theme.cardBg,
                borderRadius: BorderRadius.circular(ToolerTokens.radiusCard),
                border: Border.all(color: theme.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _fileName ?? 'Image',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: theme.text,
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (final f in report.fields) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 112,
                            child: Text(
                              f.key,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: f.isSensitive
                                    ? const Color(0xFFF59E0B)
                                    : theme.textSecondary,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              f.value,
                              style: GoogleFonts.jetBrainsMono(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: theme.text,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Divider(color: theme.border.withValues(alpha: 0.5), height: 8),
                  ],
                  if (report.removableSegments.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Removable Segments: ${report.removableSegments.join(', ')}',
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 10.5,
                        color: theme.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            BouncyTap(
              key: const ValueKey('exif_save_btn'),
              onTap: _busy ? null : _saveCleanedCopy,
              child: Container(
                height: 46,
                decoration: BoxDecoration(
                  color: theme.cardBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: theme.primary, width: 1.4),
                ),
                alignment: Alignment.center,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.save_alt_rounded, size: 18, color: theme.primary),
                    const SizedBox(width: 8),
                    Text(
                      'Export Clean Copy',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: theme.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ] else ...[
            const SizedBox(height: 24),
            Center(
              child: Text(
                'Pick a JPEG or PNG photo to inspect hidden tags and strip metadata.',
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12.5,
                  color: theme.textSecondary,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _tagChip(StationeryTheme theme, String label, bool warn) {
    final c = warn ? const Color(0xFFF59E0B) : const Color(0xFF10B981);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.withValues(alpha: 0.5)),
      ),
      child: Text(
        label,
        style: GoogleFonts.jetBrainsMono(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          color: c,
        ),
      ),
    );
  }
}
