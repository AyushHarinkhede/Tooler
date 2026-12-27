import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../services/backup_service.dart';
import '../services/media_tools_service.dart';
import '../services/security_service.dart';
import '../services/sound_service.dart';
import '../services/storage_service.dart';
import '../theme/stationery_theme.dart';
import 'bouncy_tap.dart';
import 'tooler_hover_sheet.dart';

/// Slide-up hover sheet combining Data Integrity Protection & Encrypted `.tooler` Backup/Restore.
class BackupRestoreSheet extends StatefulWidget {
  final StationeryTheme theme;
  final String initialMode; // 'both', 'export', or 'import'
  final VoidCallback? onRestored;

  const BackupRestoreSheet({
    super.key,
    required this.theme,
    this.initialMode = 'both',
    this.onRestored,
  });

  static Future<void> show({
    required BuildContext context,
    required StationeryTheme theme,
    String initialMode = 'both',
    VoidCallback? onRestored,
  }) {
    return ToolerHoverSheet.show<void>(
      context: context,
      title: initialMode == 'export'
          ? 'Export Backup (.tooler)'
          : initialMode == 'import'
              ? 'Restore Backup (.tooler)'
              : 'Data Protection & Backup',
      subtitle: 'HMAC-SHA256 • AES-256-GCM • Offline',
      tag: 'Security',
      theme: theme,
      child: BackupRestoreSheet(
        theme: theme,
        initialMode: initialMode,
        onRestored: onRestored,
      ),
    );
  }

  @override
  State<BackupRestoreSheet> createState() => _BackupRestoreSheetState();
}

class _BackupRestoreSheetState extends State<BackupRestoreSheet> {
  final BackupService _service = BackupService();
  final MediaToolsService _media = MediaToolsService();
  final StorageService _storage = StorageService();

  final TextEditingController _exportPassCtrl = TextEditingController();
  final TextEditingController _exportConfirmCtrl = TextEditingController();
  final TextEditingController _restorePassCtrl = TextEditingController();
  final TextEditingController _restoreDataCtrl = TextEditingController();

  bool _isWorking = false;
  bool _isAuditing = false;
  bool _obscureExport = true;
  bool _obscureExportConfirm = true;
  bool _obscureRestore = true;
  bool _mergeRestore = false;

  String? _statusMessage;
  bool _isError = false;
  String? _lastExportPayload;
  String? _loadedFileName;
  BackupEnvelopeInfo? _envelopeInfo;
  BackupPreview? _restorePreview;
  IntegrityAuditReport? _auditReport;
  List<File> _localFiles = const [];

  @override
  void initState() {
    super.initState();
    _exportPassCtrl.addListener(_onExportPassChanged);
    _restoreDataCtrl.addListener(_onRestoreDataChanged);
    _refreshLocalFiles();
    _runIntegrityAudit(silent: true);
  }

  @override
  void dispose() {
    _exportPassCtrl.removeListener(_onExportPassChanged);
    _restoreDataCtrl.removeListener(_onRestoreDataChanged);
    _exportPassCtrl.dispose();
    _exportConfirmCtrl.dispose();
    _restorePassCtrl.dispose();
    _restoreDataCtrl.dispose();
    super.dispose();
  }

  void _onExportPassChanged() {
    if (mounted) setState(() {});
  }

  void _onRestoreDataChanged() {
    final text = _restoreDataCtrl.text.trim();
    final info = text.isEmpty ? null : BackupService.inspectEnvelope(text);
    if (!mounted) return;
    setState(() {
      _envelopeInfo = info;
      _restorePreview = null;
    });
  }

  Future<void> _refreshLocalFiles() async {
    final files = await _service.listLocalBackupFiles();
    if (mounted) {
      setState(() => _localFiles = files);
    }
  }

  Future<void> _runIntegrityAudit({bool silent = false}) async {
    if (_isAuditing) return;
    if (!silent) SoundService().playClick();
    setState(() => _isAuditing = true);
    try {
      final report = await _storage.verifyAndResealAll();
      if (!mounted) return;
      if (!silent) {
        if (report.isHealthy) {
          SoundService().playSuccess();
        } else {
          SoundService().playErrorHaptic();
        }
      }
      setState(() {
        _auditReport = report;
        if (!silent) {
          _isError = !report.isHealthy;
          if (!report.protectionEnabled) {
            _statusMessage =
                'Tamper protection is paused. Enable it in Security & Data Shield to seal changes.';
          } else if (report.isHealthy) {
            final extras = <String>[];
            if (report.upgradedStores > 0) {
              extras.add('${report.upgradedStores} upgraded');
            }
            if (report.resealedStores > 0) {
              extras.add('${report.resealedStores} sealed');
            }
            final suffix = extras.isEmpty ? '' : ' (${extras.join(', ')})';
            _statusMessage =
                'Verified ${report.checkedStores} data stores with HMAC-SHA256$suffix.';
          } else {
            _statusMessage =
                'Integrity mismatch detected in: ${report.tamperedStores.join(', ')}.';
          }
        }
      });
    } finally {
      if (mounted) setState(() => _isAuditing = false);
    }
  }

  Future<void> _handleExport({bool saveViaPicker = false}) async {
    if (_isWorking) return;
    final pass = _exportPassCtrl.text.trim();
    final confirm = _exportConfirmCtrl.text.trim();
    if (pass.length < 4) {
      SoundService().playErrorHaptic();
      setState(() {
        _isError = true;
        _statusMessage = 'Passphrase must be at least 4 characters.';
      });
      return;
    }
    if (confirm.isNotEmpty && confirm != pass) {
      SoundService().playErrorHaptic();
      setState(() {
        _isError = true;
        _statusMessage = 'Passphrases do not match.';
      });
      return;
    }

    SoundService().playClick();
    setState(() {
      _isWorking = true;
      _statusMessage = null;
      _isError = false;
    });
    try {
      final result = await _service.createEncryptedBackup(
        pass,
        saveToLocalFile: true,
      );
      await Clipboard.setData(ClipboardData(text: result.payload));
      String extraMsg =
          result.summary.filePath != null ? ', saved on device' : '';
      if (saveViaPicker) {
        final saveRes = await _media.saveFile(
          suggestedName: BackupService.suggestedFileName(),
          mimeType: 'application/octet-stream',
          bytes: Uint8List.fromList(utf8.encode(result.payload)),
        );
        if (saveRes.ok) {
          extraMsg = ', exported ${saveRes.name ?? '.tooler'}';
        } else if (!saveRes.cancelled && saveRes.error != null) {
          extraMsg = ' (${saveRes.error})';
        }
      }
      await _refreshLocalFiles();
      if (!mounted) return;
      SoundService().playSuccess();
      _exportPassCtrl.clear();
      _exportConfirmCtrl.clear();
      setState(() {
        _lastExportPayload = result.payload;
        _isError = false;
        _statusMessage =
            'Encrypted .tooler backup ready (${result.summary.totalItems} items$extraMsg, copied).';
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

  Future<void> _handlePickExternalFile() async {
    SoundService().playClick();
    final res = await _media.pickFile();
    if (!mounted) return;
    if (res.ok && res.bytes != null) {
      try {
        final content = utf8.decode(res.bytes!);
        final info = BackupService.inspectEnvelope(content);
        if (!info.isValid) {
          SoundService().playErrorHaptic();
          setState(() {
            _isError = true;
            _statusMessage =
                info.error ?? 'Selected file is not a valid .tooler backup.';
          });
          return;
        }
        setState(() {
          _loadedFileName = res.name ?? 'backup.tooler';
          _restoreDataCtrl.text = content;
          _envelopeInfo = info;
          _restorePreview = null;
          _isError = false;
          _statusMessage =
              'Loaded ${_loadedFileName!} (${info.formatLabel}). Enter passphrase to preview or restore.';
        });
        SoundService().playTap();
      } catch (_) {
        SoundService().playErrorHaptic();
        setState(() {
          _isError = true;
          _statusMessage =
              'Selected file is corrupted or not a valid .tooler backup.';
        });
      }
    } else if (!res.cancelled) {
      setState(() {
        _isError = true;
        _statusMessage = res.error ?? 'Could not open backup file.';
      });
    }
  }

  Future<void> _handlePreview() async {
    if (_isWorking) return;
    SoundService().playClick();
    final raw = _restoreDataCtrl.text.trim();
    if (raw.isEmpty) {
      setState(() {
        _isError = true;
        _statusMessage =
            'Choose a .tooler file, tap a saved backup, or paste backup JSON.';
      });
      return;
    }
    setState(() {
      _isWorking = true;
      _statusMessage = null;
      _isError = false;
      _restorePreview = null;
    });
    try {
      final preview = await _service.previewEncryptedBackup(
        raw,
        _restorePassCtrl.text,
      );
      if (!mounted) return;
      SoundService().playSuccess();
      setState(() {
        _restorePreview = preview;
        _isError = false;
        _statusMessage =
            'Verified ${preview.format} backup (${preview.totalItems} items). Review below and restore.';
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
        _statusMessage = 'Could not verify backup.';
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
        _statusMessage =
            'Choose a .tooler file, tap a saved backup, or paste backup JSON.';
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
        merge: _mergeRestore,
      );
      if (!mounted) return;
      SoundService().playSuccess();
      widget.onRestored?.call();
      await _runIntegrityAudit(silent: true);
      _restorePassCtrl.clear();
      setState(() {
        _restorePreview = null;
        _isError = false;
        final verb = _mergeRestore ? 'Merged' : 'Restored';
        _statusMessage =
            '$verb ${summary.totalItems} items (${summary.taskCount} tasks, '
            '${summary.counterCount} tallies, ${summary.calendarEventCount} events) & re-sealed.';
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
      final info = BackupService.inspectEnvelope(text);
      final name = file.uri.pathSegments.last;
      SoundService().playTap();
      setState(() {
        _loadedFileName = name;
        _restoreDataCtrl.text = text;
        _envelopeInfo = info;
        _restorePreview = null;
        _isError = !info.isValid;
        _statusMessage = info.isValid
            ? 'Loaded $name (${info.formatLabel}). Enter passphrase to preview or restore.'
            : (info.error ?? 'Saved backup file appears corrupted.');
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isError = true;
        _statusMessage = 'Could not read local backup file.';
      });
    }
  }

  Future<void> _deleteLocalFile(File file) async {
    SoundService().playClick();
    final name = file.uri.pathSegments.last;
    final deleted = await _service.deleteLocalBackupFile(file);
    await _refreshLocalFiles();
    if (!mounted) return;
    setState(() {
      _isError = !deleted;
      _statusMessage =
          deleted ? 'Removed $name.' : 'Could not remove backup file.';
    });
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  String _formatDateShort(DateTime dt) {
    final local = dt.toLocal();
    final d = local.day.toString().padLeft(2, '0');
    final m = local.month.toString().padLeft(2, '0');
    final h = local.hour.toString().padLeft(2, '0');
    final min = local.minute.toString().padLeft(2, '0');
    return '$d/$m/${local.year} $h:$min';
  }

  Color _strengthColor(int score, StationeryTheme theme) {
    switch (score) {
      case 1:
        return const Color(0xFFE11D48);
      case 2:
        return const Color(0xFFF59E0B);
      case 3:
        return const Color(0xFF10B981);
      case 4:
        return const Color(0xFF06B6D4);
      default:
        return theme.border;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final passScore = BackupService.scorePassphrase(_exportPassCtrl.text);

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
          _buildProtectionStatusCard(theme),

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
                      ? (theme.isDark
                          ? const Color(0xFFFB7185)
                          : const Color(0xFFE11D48))
                      : (theme.isDark
                          ? const Color(0xFF34D399)
                          : const Color(0xFF047857)),
                ),
              ),
            ),
          ],

          const SizedBox(height: 14),

          // EXPORT CARD
          if (widget.initialMode != 'import')
            _buildCard(
              theme,
              title: 'Export Encrypted Backup (.tooler)',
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
                  if (_exportPassCtrl.text.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        for (int i = 1; i <= 4; i++) ...[
                          if (i > 1) const SizedBox(width: 4),
                          Expanded(
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              height: 4,
                              decoration: BoxDecoration(
                                color: passScore.score >= i
                                    ? _strengthColor(passScore.score, theme)
                                    : theme.border.withValues(alpha: 0.6),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(width: 8),
                        Text(
                          passScore.label,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: passScore.score > 0
                                ? _strengthColor(passScore.score, theme)
                                : theme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 8),
                  _buildPassField(
                    theme,
                    controller: _exportConfirmCtrl,
                    hint: 'Confirm passphrase',
                    obscure: _obscureExportConfirm,
                    onToggle: () => setState(
                      () => _obscureExportConfirm = !_obscureExportConfirm,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: BouncyTap(
                          key: const ValueKey('backup_export_btn'),
                          onTap: _isWorking
                              ? null
                              : () => _handleExport(saveViaPicker: true),
                          child: Container(
                            height: 46,
                            decoration: BoxDecoration(
                              color: theme.primary,
                              borderRadius: BorderRadius.circular(
                                ToolerTokens.radiusControl,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_isWorking)
                                  SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color:
                                          ToolerTokens.onColor(theme.primary),
                                    ),
                                  )
                                else
                                  Icon(
                                    Icons.file_upload_outlined,
                                    size: 18,
                                    color: ToolerTokens.onColor(theme.primary),
                                  ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    _isWorking
                                        ? 'Encrypting...'
                                        : 'Save .tooler',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color:
                                          ToolerTokens.onColor(theme.primary),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      BouncyTap(
                        key: const ValueKey('backup_copy_export_btn'),
                        onTap: _isWorking
                            ? null
                            : () => _handleExport(saveViaPicker: false),
                        child: Container(
                          height: 46,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: theme.lavenderCard,
                            borderRadius: BorderRadius.circular(
                              ToolerTokens.radiusControl,
                            ),
                            border: Border.all(color: theme.border),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.copy_rounded,
                            size: 18,
                            color: theme.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_lastExportPayload != null) ...[
                    const SizedBox(height: 8),
                    BouncyTap(
                      onTap: () {
                        Clipboard.setData(
                          ClipboardData(text: _lastExportPayload!),
                        );
                        SoundService().playTap();
                      },
                      child: Text(
                        'Copy latest backup again (${_formatBytes(_lastExportPayload!.length)})',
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

          if (widget.initialMode == 'both') const SizedBox(height: 14),

          // RESTORE CARD
          if (widget.initialMode != 'export')
            _buildCard(
              theme,
              title: 'Import / Restore Backup (.tooler)',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  BouncyTap(
                    key: const ValueKey('backup_pick_file_btn'),
                    onTap: _isWorking ? null : _handlePickExternalFile,
                    child: Container(
                      height: 42,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: theme.lavenderCard,
                        borderRadius:
                            BorderRadius.circular(ToolerTokens.radiusControl),
                        border: Border.all(
                          color: theme.primary.withValues(alpha: 0.45),
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.folder_open_rounded,
                            size: 17,
                            color: theme.primary,
                          ),
                          const SizedBox(width: 7),
                          Flexible(
                            child: Text(
                              'Choose .tooler / .tlrbak File',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: theme.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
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
                    for (final f in _localFiles.take(4)) _buildSavedFileRow(f, theme),
                    const SizedBox(height: 6),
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
                        hintText: 'Paste TOOLER-BACKUP-V2 / V1 JSON here',
                        hintStyle: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          color: theme.textSecondary.withValues(alpha: 0.75),
                        ),
                      ),
                    ),
                  ),
                  if (_envelopeInfo != null) ...[
                    const SizedBox(height: 8),
                    _buildEnvelopeBadge(_envelopeInfo!, theme),
                  ],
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
                  // Replace / Merge mode switch
                  Row(
                    children: [
                      Expanded(
                        child: _buildModeChip(
                          theme,
                          key: const ValueKey('backup_mode_replace'),
                          label: 'Replace All',
                          selected: !_mergeRestore,
                          onTap: () => setState(() => _mergeRestore = false),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildModeChip(
                          theme,
                          key: const ValueKey('backup_mode_merge'),
                          label: 'Merge Existing',
                          selected: _mergeRestore,
                          onTap: () => setState(() => _mergeRestore = true),
                        ),
                      ),
                    ],
                  ),
                  if (_restorePreview != null) ...[
                    const SizedBox(height: 10),
                    _buildPreviewBox(_restorePreview!, theme),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      BouncyTap(
                        key: const ValueKey('backup_preview_btn'),
                        onTap: _isWorking ? null : _handlePreview,
                        child: Container(
                          height: 46,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: theme.lavenderCard,
                            borderRadius: BorderRadius.circular(
                              ToolerTokens.radiusControl,
                            ),
                            border: Border.all(color: theme.border),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            'Preview',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: theme.text,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: BouncyTap(
                          key: const ValueKey('backup_restore_btn'),
                          onTap: _isWorking ? null : _handleRestore,
                          child: Container(
                            height: 46,
                            decoration: BoxDecoration(
                              color: theme.cardBg,
                              borderRadius: BorderRadius.circular(
                                ToolerTokens.radiusControl,
                              ),
                              border:
                                  Border.all(color: theme.primary, width: 1.4),
                            ),
                            alignment: Alignment.center,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_isWorking)
                                  SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: theme.primary,
                                    ),
                                  )
                                else
                                  Icon(
                                    Icons.file_download_outlined,
                                    size: 18,
                                    color: theme.primary,
                                  ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    _isWorking
                                        ? 'Decrypting...'
                                        : (_mergeRestore
                                            ? 'Merge & Restore'
                                            : 'Verify & Restore'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: theme.primary,
                                    ),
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
        ],
      ),
    );
  }

  Widget _buildProtectionStatusCard(StationeryTheme theme) {
    final sec = SecurityService();
    final enabled = _auditReport?.protectionEnabled ?? sec.tamperProtectionEnabled;
    final healthy = (_auditReport?.isHealthy ?? true) && sec.tamperEventsCount == 0;
    final statusColor = !enabled
        ? theme.textSecondary
        : (healthy ? const Color(0xFF10B981) : const Color(0xFFE11D48));
    final checkedCount = _auditReport?.checkedStores ?? 0;

    return Container(
      key: const ValueKey('backup_integrity_status_card'),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: theme.lavenderCard,
        borderRadius: BorderRadius.circular(ToolerTokens.radiusInner),
        border: Border.all(
          color: statusColor.withValues(alpha: 0.35),
          width: 1.1,
        ),
      ),
      child: Row(
        children: [
          Icon(
            enabled
                ? (healthy ? Icons.verified_user_rounded : Icons.gpp_maybe_rounded)
                : Icons.shield_outlined,
            size: 20,
            color: statusColor,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  !enabled
                      ? 'Tamper Protection Paused'
                      : (healthy
                          ? 'HMAC-SHA256 Shield Active'
                          : 'Integrity Alert (${sec.tamperedStores.length})'),
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: theme.text,
                  ),
                ),
                Text(
                  !enabled
                      ? 'Turn on App Data Tamper Protection to verify stores'
                      : (healthy
                          ? '$checkedCount stores verified • AES-256-GCM offline backups'
                          : 'Modified: ${sec.tamperedStores.join(', ')}'),
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11,
                    color: theme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          BouncyTap(
            key: const ValueKey('backup_verify_integrity_btn'),
            onTap: _isAuditing ? null : () => _runIntegrityAudit(),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: theme.cardBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: theme.border),
              ),
              child: Text(
                _isAuditing ? '...' : 'Verify',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: theme.primary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSavedFileRow(File f, StationeryTheme theme) {
    final name = f.uri.pathSegments.last;
    int sizeBytes = 0;
    try {
      sizeBytes = f.lengthSync();
    } catch (_) {}
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
        decoration: BoxDecoration(
          color: theme.lavenderCard,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: theme.border),
        ),
        child: Row(
          children: [
            Expanded(
              child: BouncyTap(
                onTap: () => _loadFileIntoRestore(f),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: theme.text,
                      ),
                    ),
                    if (sizeBytes > 0)
                      Text(
                        _formatBytes(sizeBytes),
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 10,
                          color: theme.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Delete backup',
              onPressed: () => _deleteLocalFile(f),
              icon: Icon(
                Icons.delete_outline_rounded,
                size: 16,
                color: theme.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEnvelopeBadge(BackupEnvelopeInfo info, StationeryTheme theme) {
    final color = info.isValid
        ? const Color(0xFF10B981)
        : const Color(0xFFE11D48);
    return Container(
      key: const ValueKey('backup_envelope_badge'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(
            info.isValid ? Icons.check_circle_outline_rounded : Icons.error_outline_rounded,
            size: 15,
            color: color,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              info.isValid
                  ? '${info.formatLabel} • ${info.cipherLabel} • ${_formatBytes(info.byteLength)}'
                  : (info.error ?? 'Invalid backup'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModeChip(
    StationeryTheme theme, {
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return BouncyTap(
      key: key,
      onTap: () {
        SoundService().playTap();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? theme.primary : theme.bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? theme.primary : theme.border,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: selected
                ? ToolerTokens.onColor(theme.primary)
                : theme.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _buildPreviewBox(BackupPreview preview, StationeryTheme theme) {
    return Container(
      key: const ValueKey('backup_preview_box'),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: theme.lavenderCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.primary.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${preview.format} • ${preview.totalItems} items • ${_formatDateShort(preview.createdAt)}',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: theme.text,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Tasks: ${preview.taskCount}  •  Events: ${preview.calendarEventCount}  •  Tallies: ${preview.counterCount}  •  Alarms: ${preview.alarmCount}  •  Clocks: ${preview.worldClockCount}  •  Calc: ${preview.calcHistoryCount}  •  NFC: ${preview.nfcItemCount}  •  IR: ${preview.irRemoteCount}',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 10.5,
              height: 1.35,
              color: theme.textSecondary,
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
