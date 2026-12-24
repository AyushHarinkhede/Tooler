import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../services/sound_service.dart';
import '../theme/stationery_theme.dart';
import '../utils/text_diff_utils.dart';
import 'bouncy_tap.dart';
import 'tooler_hover_sheet.dart';

/// Text Diff & Line Deduplicator modal integrated inside Tasks & Notes.
class TextDiffDedupeSheet extends StatefulWidget {
  final StationeryTheme theme;
  final String? initialText;
  final ValueChanged<String>? onSaveAsNote;

  const TextDiffDedupeSheet({
    super.key,
    required this.theme,
    this.initialText,
    this.onSaveAsNote,
  });

  static Future<void> show({
    required BuildContext context,
    required StationeryTheme theme,
    String? initialText,
    ValueChanged<String>? onSaveAsNote,
  }) {
    return ToolerHoverSheet.show<void>(
      context: context,
      title: 'Text Diff & Dedupe',
      subtitle: 'Compare Lines or Clean Duplicates',
      tag: 'Text Tools',
      theme: theme,
      child: TextDiffDedupeSheet(
        theme: theme,
        initialText: initialText,
        onSaveAsNote: onSaveAsNote,
      ),
    );
  }

  @override
  State<TextDiffDedupeSheet> createState() => _TextDiffDedupeSheetState();
}

class _TextDiffDedupeSheetState extends State<TextDiffDedupeSheet> {
  int _mode = 0; // 0 = Diff, 1 = Dedupe
  late final TextEditingController _leftCtrl;
  late final TextEditingController _rightCtrl;
  late final TextEditingController _dedupeCtrl;
  bool _ignoreCase = false;
  bool _trimLines = true;
  bool _removeEmpty = false;
  bool _sortOutput = false;

  @override
  void initState() {
    super.initState();
    _leftCtrl = TextEditingController(text: widget.initialText ?? '');
    _rightCtrl = TextEditingController();
    _dedupeCtrl = TextEditingController(text: widget.initialText ?? '');
  }

  @override
  void dispose() {
    _leftCtrl.dispose();
    _rightCtrl.dispose();
    _dedupeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _modeChip(theme, 'Line Diff', 0, Icons.difference_rounded),
              const SizedBox(width: 8),
              _modeChip(theme, 'Deduplicate', 1, Icons.filter_list_off_rounded),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _optionToggle(theme, 'Trim', _trimLines, (v) => setState(() => _trimLines = v)),
              _optionToggle(theme, 'Ignore case', _ignoreCase, (v) => setState(() => _ignoreCase = v)),
              if (_mode == 1) ...[
                _optionToggle(theme, 'Drop empty', _removeEmpty, (v) => setState(() => _removeEmpty = v)),
                _optionToggle(theme, 'Sort A–Z', _sortOutput, (v) => setState(() => _sortOutput = v)),
              ],
            ],
          ),
          const SizedBox(height: 12),
          if (_mode == 0) _buildDiffView(theme) else _buildDedupeView(theme),
        ],
      ),
    );
  }

  Widget _buildDiffView(StationeryTheme theme) {
    final result = TextDiffUtils.diffLines(
      _leftCtrl.text,
      _rightCtrl.text,
      ignoreCase: _ignoreCase,
      trimLines: _trimLines,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _editorBox(theme, 'Original Text', _leftCtrl, 'Paste original lines...'),
        const SizedBox(height: 10),
        _editorBox(theme, 'Modified Text', _rightCtrl, 'Paste updated lines...'),
        const SizedBox(height: 12),
        Row(
          children: [
            _countBadge('+${result.addedCount} added', const Color(0xFF10B981)),
            const SizedBox(width: 8),
            _countBadge('-${result.removedCount} removed', const Color(0xFFF43F5E)),
            const SizedBox(width: 8),
            _countBadge('${result.unchangedCount} same', theme.textSecondary),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          constraints: const BoxConstraints(minHeight: 84),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: theme.cardBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: theme.border),
          ),
          child: result.lines.isEmpty
              ? Text(
                  'Enter text above to see inline line-by-line differences.',
                  style: GoogleFonts.plusJakartaSans(fontSize: 12, color: theme.textSecondary),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: result.lines.map((l) {
                    final color = l.kind == DiffKind.added
                        ? const Color(0xFF10B981)
                        : l.kind == DiffKind.removed
                            ? const Color(0xFFF43F5E)
                            : theme.textSecondary;
                    final prefix = l.kind == DiffKind.added
                        ? '+ '
                        : l.kind == DiffKind.removed
                            ? '- '
                            : '  ';
                    return Container(
                      margin: const EdgeInsets.only(bottom: 2),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: l.kind == DiffKind.unchanged
                            ? Colors.transparent
                            : color.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '$prefix${l.text}',
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: l.kind == DiffKind.unchanged ? theme.text : color,
                        ),
                      ),
                    );
                  }).toList(),
                ),
        ),
      ],
    );
  }

  Widget _buildDedupeView(StationeryTheme theme) {
    final result = TextDiffUtils.deduplicateLines(
      _dedupeCtrl.text,
      trimWhitespace: _trimLines,
      ignoreCase: _ignoreCase,
      removeEmpty: _removeEmpty,
      sortOutput: _sortOutput,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _editorBox(theme, 'Input Lines', _dedupeCtrl, 'Paste notes or lists with duplicate lines...'),
        const SizedBox(height: 12),
        Row(
          children: [
            _countBadge('${result.duplicatesRemoved} dupes cut', theme.primary),
            const SizedBox(width: 8),
            _countBadge('${result.outputLines} unique', const Color(0xFF10B981)),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          constraints: const BoxConstraints(minHeight: 84),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.cardBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: theme.border),
          ),
          child: SelectableText(
            result.output.isEmpty ? 'Unique lines will appear here.' : result.output,
            style: GoogleFonts.jetBrainsMono(
              fontSize: 12,
              color: result.output.isEmpty ? theme.textSecondary : theme.text,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: BouncyTap(
                key: const ValueKey('dedupe_copy_btn'),
                onTap: () {
                  Clipboard.setData(ClipboardData(text: result.output));
                  SoundService().playSuccess();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Copied deduplicated text.'),
                      behavior: SnackBarBehavior.floating,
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
                    'Copy Output',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: ToolerTokens.onColor(theme.primary),
                    ),
                  ),
                ),
              ),
            ),
            if (widget.onSaveAsNote != null && result.output.isNotEmpty) ...[
              const SizedBox(width: 8),
              Expanded(
                child: BouncyTap(
                  onTap: () {
                    SoundService().playClick();
                    widget.onSaveAsNote!(result.output);
                    Navigator.pop(context);
                  },
                  child: Container(
                    height: 44,
                    decoration: BoxDecoration(
                      color: theme.cardBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: theme.primary, width: 1.3),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'Save as Task',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: theme.primary,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _editorBox(
    StationeryTheme theme,
    String label,
    TextEditingController ctrl,
    String hint,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: theme.textSecondary,
          ),
        ),
        const SizedBox(height: 5),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: theme.cardBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: theme.border),
          ),
          child: TextField(
            controller: ctrl,
            minLines: 3,
            maxLines: 5,
            onChanged: (_) => setState(() {}),
            style: GoogleFonts.jetBrainsMono(fontSize: 12, color: theme.text),
            decoration: InputDecoration(
              border: InputBorder.none,
              hintText: hint,
              hintStyle: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                color: theme.textSecondary.withValues(alpha: 0.7),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _modeChip(StationeryTheme theme, String label, int idx, IconData icon) {
    final active = _mode == idx;
    return Expanded(
      child: BouncyTap(
        onTap: () {
          SoundService().playTap();
          setState(() => _mode = idx);
        },
        child: Container(
          height: 42,
          decoration: BoxDecoration(
            color: active ? theme.primary : theme.cardBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: active ? theme.primary : theme.border),
          ),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 16,
                color: active ? ToolerTokens.onColor(theme.primary) : theme.primary,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: active ? ToolerTokens.onColor(theme.primary) : theme.text,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _optionToggle(
    StationeryTheme theme,
    String label,
    bool value,
    ValueChanged<bool> onChanged,
  ) {
    return FilterChip(
      label: Text(label),
      selected: value,
      onSelected: onChanged,
      selectedColor: theme.primary.withValues(alpha: 0.2),
      checkmarkColor: theme.primary,
      backgroundColor: theme.cardBg,
      side: BorderSide(color: value ? theme.primary : theme.border),
      labelStyle: GoogleFonts.plusJakartaSans(
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
        color: value ? theme.primary : theme.text,
      ),
    );
  }

  Widget _countBadge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: GoogleFonts.jetBrainsMono(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }
}
