import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../services/backup_service.dart';
import '../services/sound_service.dart';
import '../theme/stationery_theme.dart';
import 'bouncy_tap.dart';
import 'tooler_hover_sheet.dart';

/// Slide-up hover sheet for creating and restoring local-first encrypted Tooler backups.
class BackupRestoreSheet extends StatefulWidget {
  final StationeryTheme theme;
  final VoidCallback? onRestored;

  const BackupRestoreSheet({
    super.key,
    required this.theme,
    this.onRestored,
  });

  static Future<void> show({
    required BuildContext context,
    required StationeryTheme theme,
    VoidCallback? onRestored,
  }) {
    return ToolerHoverSheet.show<void>(
      context: context,
      title: 'Encrypted Backup',
      subtitle: 'Local-First Export & Restore',
      tag: 'Security',
      theme: theme,
      child: BackupRestoreSheet(
        theme: theme,
        onRestored: onRestored,
      ),
    );
  }

  @override
  State<BackupRestoreSheet> createState() => _BackupRestoreSheetState();
}

class _BackupRestoreSheetState extends State<BackupRestoreSheet> {
  final BackupService _service = BackupService();
  final TextEditingController _exportPassCtrl = TextEditingController();
  final TextEditingController _restorePassCtrl = TextEditingController();
  final TextEditingController _restoreDataCtrl = TextEditingController();

  bool _isWorking = false;
  bool _obscureExport = true;
  bool _obscureRestore = true;
  String? _statusMessage;
  bool _isError = false;
  String? _lastExportPayload;
  List<File> _localFiles = const [];

  @override
  void initState() {
    super.initState();
    _refreshLocalFiles();
  }

  @override
  void dispose() {
    _exportPassCtrl.dispose();
    _restorePassCtrl.dispose();
    _restoreDataCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshLocalFiles() async {
    final files = await _service.listLocalBackupFiles();
    if (mounted) {
      setState(() => _localFiles = files);
    }
  }

  Future<void> _handleExport() async {
    if (_isWorking) return;
    SoundService().playClick();
    setState(() {
      _isWorking = true;
      _statusMessage = null;
      _isError = false;
    });
    try {
      final result = await _service.createEncryptedBackup(
        _exportPassCtrl.text,
        saveToLocalFile: true,
      );
      await Clipboard.setData(ClipboardData(text: result.payload));
      await _refreshLocalFiles();
      if (!mounted) return;
      SoundService().playSuccess();
      setState(() {
        _lastExportPayload = result.payload;
        _isError = false;
        _statusMessage =
            'Encrypted backup copied (${result.summary.totalItems} items'
            '${result.summary.filePath != null ? ', saved locally' : ''}).';
      });
    } on BackupException catch (e) {
      SoundService().playErrorHaptic();
      if (!mounted) return;
      setState(() {
        _isError = true;
        _statusMessage = e.message;
      });
    } catch (_) {
      SoundService().playErrorHaptic();
      if (!mounted) return;
      setState(() {
        _isError = true;
        _statusMessage = 'Could not create backup. Please try again.';
      });
    } finally {
      if (mounted) setState(() => _isWorking = false);
    }
  }

  Future<void> _handleRestore() async {
    if (_isWorking) return;
    SoundService().playClick();
    final raw = _restoreDataCtrl.text.trim();
    if (raw.isEmpty) {
      setState(() {
        _isError = true;
        _statusMessage = 'Paste an encrypted backup string or tap a saved file.';
      });
      return;
    }
    setState(() {
      _isWorking = true;
      _statusMessage = null;
      _isError = false;
    });
    try {
      final summary = await _service.restoreEncryptedBackup(
        raw,
        _restorePassCtrl.text,
      );
      if (!mounted) return;
      SoundService().playSuccess();
      widget.onRestored?.call();
      setState(() {
        _isError = false;
        _statusMessage =
            'Restored ${summary.totalItems} items (${summary.taskCount} tasks, '
            '${summary.counterCount} tallies, ${summary.calendarEventCount} events).';
      });
    } on BackupException catch (e) {
      SoundService().playErrorHaptic();
      if (!mounted) return;
      setState(() {
        _isError = true;
        _statusMessage = e.message;
      });
    } catch (_) {
      SoundService().playErrorHaptic();
      if (!mounted) return;
      setState(() {
        _isError = true;
        _statusMessage = 'Could not restore backup.';
      });
    } finally {
      if (mounted) setState(() => _isWorking = false);
    }
  }

  Future<void> _loadFileIntoRestore(File file) async {
    try {
      final text = await file.readAsString();
      if (!mounted) return;
      SoundService().playTap();
      setState(() {
        _restoreDataCtrl.text = text;
        _isError = false;
        _statusMessage = 'Loaded ${file.uri.pathSegments.last}. Enter passphrase to restore.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isError = true;
        _statusMessage = 'Could not read local backup file.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        bottomInset > 0 ? bottomInset + 16 : 24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Encryption summary banner
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: theme.lavenderCard,
              borderRadius: BorderRadius.circular(ToolerTokens.radiusInner),
              border: Border.all(
                color: theme.primary.withValues(alpha: 0.30),
                width: 1.1,
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.lock_rounded, size: 19, color: theme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'ChaCha20 + HMAC-SHA256 + PBKDF2. Encrypts Tasks, Notes, Tallies, Calendar Events, Alarms, World Clocks & Preferences completely offline.',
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

          if (_statusMessage != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
              decoration: BoxDecoration(
                color: (_isError
                        ? const Color(0xFFE11D48)
                        : const Color(0xFF10B981))
                    .withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(ToolerTokens.radiusChip),
                border: Border.all(
                  color: _isError
                      ? const Color(0xFFE11D48)
                      : const Color(0xFF10B981),
                  width: 1.1,
                ),
              ),
              child: Text(
                _statusMessage!,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: _isError
                      ? const Color(0xFFE11D48)
                      : const Color(0xFF059669),
                ),
              ),
            ),
          ],

          const SizedBox(height: 16),

          // EXPORT CARD
          _buildCard(
            theme,
            title: 'Create Encrypted Backup',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildPassField(
                  theme,
                  controller: _exportPassCtrl,
                  hint: 'Set passphrase (min 4 chars)',
                  obscure: _obscureExport,
                  onToggle: () =>
                      setState(() => _obscureExport = !_obscureExport),
                ),
                const SizedBox(height: 10),
                BouncyTap(
                  key: const ValueKey('backup_export_btn'),
                  onTap: _isWorking ? null : _handleExport,
                  child: Container(
                    height: 46,
                    decoration: BoxDecoration(
                      color: theme.primary,
                      borderRadius:
                          BorderRadius.circular(ToolerTokens.radiusControl),
                    ),
                    alignment: Alignment.center,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.file_upload_outlined,
                          size: 18,
                          color: ToolerTokens.onColor(theme.primary),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _isWorking
                              ? 'Encrypting...'
                              : 'Encrypt, Save & Copy Backup',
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
                if (_lastExportPayload != null) ...[
                  const SizedBox(height: 8),
                  BouncyTap(
                    onTap: () {
                      Clipboard.setData(
                          ClipboardData(text: _lastExportPayload!));
                      SoundService().playTap();
                    },
                    child: Text(
                      'Tap to copy latest backup string again (${_lastExportPayload!.length} bytes)',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: theme.primary,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 14),

          // RESTORE CARD
          _buildCard(
            theme,
            title: 'Restore From Backup',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_localFiles.isNotEmpty) ...[
                  Text(
                    'Saved on device',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: theme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _localFiles.take(4).map((f) {
                      final name = f.uri.pathSegments.last;
                      return BouncyTap(
                        onTap: () => _loadFileIntoRestore(f),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: theme.lavenderCard,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: theme.border),
                          ),
                          child: Text(
                            name,
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: theme.text,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                ],
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: theme.bg,
                    borderRadius:
                        BorderRadius.circular(ToolerTokens.radiusControl),
                    border: Border.all(color: theme.border, width: 1.1),
                  ),
                  child: TextField(
                    controller: _restoreDataCtrl,
                    minLines: 2,
                    maxLines: 4,
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 11.5,
                      color: theme.text,
                    ),
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      hintText: 'Paste TOOLER-BACKUP-V1 JSON here',
                      hintStyle: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        color: theme.textSecondary.withValues(alpha: 0.75),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                _buildPassField(
                  theme,
                  controller: _restorePassCtrl,
                  hint: 'Enter backup passphrase',
                  obscure: _obscureRestore,
                  onToggle: () =>
                      setState(() => _obscureRestore = !_obscureRestore),
                ),
                const SizedBox(height: 10),
                BouncyTap(
                  key: const ValueKey('backup_restore_btn'),
                  onTap: _isWorking ? null : _handleRestore,
                  child: Container(
                    height: 46,
                    decoration: BoxDecoration(
                      color: theme.cardBg,
                      borderRadius:
                          BorderRadius.circular(ToolerTokens.radiusControl),
                      border: Border.all(color: theme.primary, width: 1.4),
                    ),
                    alignment: Alignment.center,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.file_download_outlined,
                          size: 18,
                          color: theme.primary,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _isWorking
                              ? 'Decrypting...'
                              : 'Verify & Restore Backup',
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
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCard(
    StationeryTheme theme, {
    required String title,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(ToolerTokens.radiusCard),
        border: Border.all(color: theme.border, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: theme.text,
            ),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  Widget _buildPassField(
    StationeryTheme theme, {
    required TextEditingController controller,
    required String hint,
    required bool obscure,
    required VoidCallback onToggle,
  }) {
    return Container(
      padding: const EdgeInsets.only(left: 12, right: 4),
      decoration: BoxDecoration(
        color: theme.bg,
        borderRadius: BorderRadius.circular(ToolerTokens.radiusControl),
        border: Border.all(color: theme.border, width: 1.1),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              obscureText: obscure,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: theme.text,
              ),
              decoration: InputDecoration(
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                hintText: hint,
                hintStyle: GoogleFonts.plusJakartaSans(
                  fontSize: 12.5,
                  color: theme.textSecondary.withValues(alpha: 0.75),
                ),
              ),
            ),
          ),
          IconButton(
            onPressed: onToggle,
            icon: Icon(
              obscure
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              size: 18,
              color: theme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
