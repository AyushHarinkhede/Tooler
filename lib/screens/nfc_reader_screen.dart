import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/stationery_theme.dart';
import '../services/nfc_service.dart';
import '../services/sound_service.dart';
import '../services/storage_service.dart';
import '../widgets_3d/bouncy_tap.dart';

/// ---------------------------------------------------------------------------
/// TOOLER NFC READER, WRITER, MEMORY INSPECTOR & AUTOMATION SCREEN
/// - Unifies Read (Tag hardware & NDEF details), Write (Text/URL/Wi-Fi/vCard/App),
///   Saved NFC Messages, Tag Tools (Copy, Infinity Clone, Erase, Lock, HEX Dump,
///   Format, Password, Advanced APDU/NfcA commands), and Conditional NFC Tasks.
/// ---------------------------------------------------------------------------
class NfcReaderScreen extends StatefulWidget {
  final StationeryTheme theme;

  const NfcReaderScreen({super.key, required this.theme});

  @override
  State<NfcReaderScreen> createState() => _NfcReaderScreenState();
}

class _NfcReaderScreenState extends State<NfcReaderScreen>
    with WidgetsBindingObserver {
  final NfcService _nfc = NfcService();

  int _selectedTab = 0; // 0: Read, 1: Write, 2: Other/Tools, 3: Tasks
  NfcHardwareStatus _status = const NfcHardwareStatus();
  StreamSubscription<Map<String, dynamic>>? _eventSub;

  NfcTagData? _lastTag;
  List<NfcTagData> _scanHistory = [];
  List<NfcRecordItem> _writeQueue = [];
  int _estimatedWriteBytes = 0;
  List<SavedNfcMessage> _savedMessages = [];
  List<NfcTaskProfile> _taskProfiles = [];

  bool _isDialogArmed = false;
  bool _isCopyToInfinityActive = false;
  String? _advancedLastLog;
  String? _pendingBindTaskId;
  bool _pendingCopyReadPhase = false;

  void Function(void Function())? _modalSetState;
  String _modalStatusText = 'Approach an NFC Tag';
  String? _modalErrorText;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadInitialState();
    _eventSub = _nfc.events.listen(_handleNfcEvent);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _eventSub?.cancel();
    _nfc.stopSession();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshStatus();
    } else if (state == AppLifecycleState.paused) {
      _nfc.stopSession();
    }
  }

  Future<void> _loadInitialState() async {
    await _refreshStatus();
    final histRaw = await StorageService().loadNfcHistory();
    final savedRaw = await StorageService().loadNfcSavedMessages();
    final tasksRaw = await StorageService().loadNfcTasks();

    if (!mounted) return;
    setState(() {
      _scanHistory = histRaw.map(NfcTagData.fromMap).toList();
      if (_scanHistory.isNotEmpty) _lastTag = _scanHistory.first;
      _savedMessages = savedRaw.map(SavedNfcMessage.fromJson).toList();
      _taskProfiles = tasksRaw.map(NfcTaskProfile.fromJson).toList();
    });

    final pendingUri = await _nfc.consumePendingNfcLaunch();
    if (pendingUri != null && pendingUri.isNotEmpty) {
      _executeTaskByLaunchUri(pendingUri);
    }
  }

  Future<void> _refreshStatus() async {
    final s = await _nfc.getStatus();
    if (mounted) {
      setState(() => _status = s);
    }
  }

  Future<void> _recalcWriteBytes() async {
    final bytes = await _nfc.estimateNdefBytes(_writeQueue);
    if (mounted) {
      setState(() => _estimatedWriteBytes = bytes);
    }
  }

  Future<void> _handleNfcEvent(Map<String, dynamic> ev) async {
    if (!mounted) return;
    final kind = ev['event']?.toString() ?? '';

    if (kind == 'tag_read') {
      final tag = NfcTagData.fromMap(ev);
      SoundService().playSuccess();

      if (_pendingCopyReadPhase) {
        _pendingCopyReadPhase = false;
        _closeArmedDialogIfOpen();
        if (tag.records.isEmpty) {
          _showSnack('Source tag has no NDEF records to copy');
          return;
        }
        setState(() {
          _writeQueue = List<NfcRecordItem>.from(tag.records);
          _lastTag = tag;
        });
        await _recalcWriteBytes();
        _armWriteDialog(
          title: 'Write Cloned Tag',
          mode: _isCopyToInfinityActive ? 'copy_infinity' : 'copy_once',
          records: _writeQueue,
        );
        return;
      }

      if (_pendingBindTaskId != null) {
        final taskId = _pendingBindTaskId!;
        _pendingBindTaskId = null;
        _closeArmedDialogIfOpen();
        _bindUidToTask(taskId, tag.uidHex);
        return;
      }

      setState(() {
        _lastTag = tag;
        _scanHistory.removeWhere((t) => t.uidHex == tag.uidHex);
        _scanHistory.insert(0, tag);
        if (_scanHistory.length > 20) {
          _scanHistory = _scanHistory.sublist(0, 20);
        }
      });
      await StorageService()
          .saveNfcHistory(_scanHistory.map((t) => t.toJson()).toList());
      await _nfc.stopSession();
      _closeArmedDialogIfOpen();
      _checkAndRunMatchedTasks(tag);
    } else if (kind == 'memory_dump') {
      final tag = NfcTagData.fromMap(ev);
      SoundService().playSuccess();
      setState(() => _lastTag = tag);
      await _nfc.stopSession();
      _closeArmedDialogIfOpen();
      if (mounted) {
        _showMemoryHexSheet(tag);
      }
    } else if (kind == 'write_success') {
      SoundService().playSuccess();
      final bytes = (ev['bytesWritten'] as num?)?.toInt() ?? 0;
      final continuous = ev['continuous'] == true;
      final count = (ev['cloneCount'] as num?)?.toInt() ?? 1;
      if (continuous) {
        _modalSetState?.call(() {
          _modalErrorText = null;
          _modalStatusText = 'Tag #$count written ($bytes B)!\nTap next tag to keep cloning';
        });
      } else {
        _closeArmedDialogIfOpen();
        _showSnack('Written $bytes bytes to tag (${ev['uidHex'] ?? ''})');
      }
    } else if (kind == 'op_success') {
      SoundService().playSuccess();
      _closeArmedDialogIfOpen();
      _showSnack(ev['message']?.toString() ?? 'NFC operation complete');
    } else if (kind == 'advanced_response') {
      SoundService().playSuccess();
      _closeArmedDialogIfOpen();
      final summary =
          '[${ev['tech']}] UID: ${ev['uidHex']}\nTX: ${ev['txHex']}\nRX: ${ev['rxHex']}\nLatency: ${ev['durationMs']} ms';
      setState(() => _advancedLastLog = summary);
      _showAdvancedResultDialog(summary);
    } else if (kind == 'op_error') {
      final err = ev['error']?.toString() ?? 'NFC error';
      if (_isDialogArmed && _modalSetState != null) {
        _modalSetState?.call(() {
          _modalErrorText = err;
          _modalStatusText = 'Hold tag steady & try again';
        });
      } else {
        _showSnack(err, isError: true);
      }
    }
  }

  void _closeArmedDialogIfOpen() {
    if (_isDialogArmed && mounted) {
      _isDialogArmed = false;
      _modalSetState = null;
      final nav = Navigator.of(context, rootNavigator: true);
      if (nav.canPop()) {
        nav.pop();
      }
    }
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: GoogleFonts.plusJakartaSans(
            color: Colors.white,
            fontWeight: FontWeight.w700,
            fontSize: 12.5,
          ),
        ),
        backgroundColor: isError ? const Color(0xFFEF4444) : widget.theme.primary,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _armSessionWithModal({
    required String title,
    required String mode,
    List<NfcRecordItem> records = const [],
    String password = '',
    String oldPassword = '',
    String commandHex = '',
    String dumpHex = '',
    String initialPrompt = 'Approach an NFC Tag',
  }) async {
    SoundService().playClick();
    final res = await _nfc.startSession(
      mode: mode,
      records: records,
      password: password,
      oldPassword: oldPassword,
      commandHex: commandHex,
      dumpHex: dumpHex,
    );
    if (!mounted) return;
    if (res['ok'] != true) {
      _pendingCopyReadPhase = false;
      _pendingBindTaskId = null;
      _showSnack(res['error']?.toString() ?? 'Unable to start NFC hardware',
          isError: true);
      return;
    }

    _modalStatusText = initialPrompt;
    _modalErrorText = null;
    _isDialogArmed = true;

    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Cancel',
      barrierColor: Colors.black.withValues(alpha: 0.62),
      transitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (ctx, _, __) => StatefulBuilder(
        builder: (ctx, setModalState) {
          _modalSetState = setModalState;
          return Center(
            child: Material(
              color: Colors.transparent,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: _NfcApproachCard(
                  theme: widget.theme,
                  title: title,
                  statusText: _modalStatusText,
                  errorText: _modalErrorText,
                  onCancel: () {
                    Navigator.of(ctx).pop();
                  },
                ),
              ),
            ),
          );
        },
      ),
    ).whenComplete(() {
      _isDialogArmed = false;
      _modalSetState = null;
      _pendingCopyReadPhase = false;
      _pendingBindTaskId = null;
      _isCopyToInfinityActive = false;
      _nfc.stopSession();
    });
  }

  Future<void> _armWriteDialog({
    required String title,
    required String mode,
    required List<NfcRecordItem> records,
  }) =>
      _armSessionWithModal(
        title: title,
        mode: mode,
        records: records,
        initialPrompt: mode == 'copy_infinity'
            ? 'Approach Tags to Clone Continuously'
            : 'Approach an NFC Tag',
      );

  // ===========================================================================
  // TASK AUTOMATION EXECUTION
  // ===========================================================================
  Future<void> _checkAndRunMatchedTasks(NfcTagData tag) async {
    NfcTaskProfile? match;
    for (final rec in tag.records) {
      if (rec.kind == 'tooler_task' && rec.value.contains('id=')) {
        final uri = Uri.tryParse(rec.value);
        final id = uri?.queryParameters['id'];
        if (id != null) {
          match = _taskProfiles.where((t) => t.id == id).firstOrNull;
          if (match != null) break;
        }
      }
    }
    match ??= _taskProfiles.where((t) => t.boundUidHex == tag.uidHex).firstOrNull;
    if (match != null) {
      await _executeTaskProfile(match);
    }
  }

  Future<void> _executeTaskByLaunchUri(String uriStr) async {
    final uri = Uri.tryParse(uriStr);
    final id = uri?.queryParameters['id'];
    if (id == null) return;
    final match = _taskProfiles.where((t) => t.id == id).firstOrNull;
    if (match != null) {
      await _executeTaskProfile(match);
    }
  }

  Future<void> _executeTaskProfile(NfcTaskProfile profile) async {
    final nextCount = profile.scanCount + 1;
    final idx = _taskProfiles.indexWhere((t) => t.id == profile.id);
    if (idx >= 0 && mounted) {
      setState(() {
        _taskProfiles[idx] = profile.copyWith(scanCount: nextCount);
      });
      await StorageService()
          .saveNfcTasks(_taskProfiles.map((e) => e.toJson()).toList());
    }

    int ranCount = 0;
    for (final act in profile.actions) {
      if (act.kind == 'condition_scan_count') {
        final everyN = int.tryParse(act.params['every'] ?? '1') ?? 1;
        if (everyN > 1 && nextCount % everyN != 0) {
          _showSnack('Skipped "${profile.name}": Scan #$nextCount (runs every $everyN)');
          return;
        }
      } else if (act.kind == 'open_url') {
        final url = act.params['url'] ?? '';
        if (url.isNotEmpty) {
          final norm = url.contains('://') ? url : 'https://$url';
          await launchUrl(Uri.parse(norm), mode: LaunchMode.externalApplication);
          ranCount++;
        }
      } else if (act.kind == 'copy_text') {
        final txt = act.params['text'] ?? '';
        await Clipboard.setData(ClipboardData(text: txt));
        ranCount++;
      } else if (act.kind == 'wifi_settings') {
        await _nfc.openNfcSettings();
        ranCount++;
      } else if (act.kind == 'sound_alert') {
        SoundService().playSpecialClick();
        ranCount++;
      }
    }
    _showSnack('Ran "${profile.name}" ($ranCount actions, scan #$nextCount)');
  }

  Future<void> _bindUidToTask(String taskId, String uidHex) async {
    final idx = _taskProfiles.indexWhere((t) => t.id == taskId);
    if (idx < 0) return;
    setState(() {
      _taskProfiles[idx] = _taskProfiles[idx].copyWith(boundUidHex: uidHex);
    });
    await StorageService()
        .saveNfcTasks(_taskProfiles.map((e) => e.toJson()).toList());
    _showSnack('Task "${_taskProfiles[idx].name}" bound to UID $uidHex');
  }

  // ===========================================================================
  // BUILD UI
  // ===========================================================================
  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final isDark = theme.isDark;

    return Scaffold(
      backgroundColor: theme.bg,
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 30),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Hardware Adapter Bar
              _buildHardwareBanner(theme, isDark),

              const SizedBox(height: 12),

              // 2. 4-Tab Stationery Bar (Read, Write, Other/Tools, Tasks)
              _buildTabSelector(theme, isDark),

              const SizedBox(height: 14),

              if (_selectedTab == 0) _buildReadTab(theme, isDark),
              if (_selectedTab == 1) _buildWriteTab(theme, isDark),
              if (_selectedTab == 2) _buildOtherToolsTab(theme, isDark),
              if (_selectedTab == 3) _buildTasksTab(theme, isDark),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHardwareBanner(StationeryTheme theme, bool isDark) {
    final Color statusColor;
    final IconData icon;
    final String title;
    final String subtitle;

    if (!_status.supported) {
      statusColor = const Color(0xFFEF4444);
      icon = Icons.portable_wifi_off_rounded;
      title = 'NFC Hardware Unavailable';
      subtitle = 'This device does not report an active NFC controller chip';
    } else if (!_status.enabled) {
      statusColor = const Color(0xFFF59E0B);
      icon = Icons.nfc_rounded;
      title = 'NFC Radio Is Turned Off';
      subtitle = 'Enable NFC in Settings to read, write, clone & program tags';
    } else {
      statusColor = const Color(0xFF10B981);
      icon = Icons.nfc_rounded;
      title = 'NFC Hardware Ready';
      subtitle = _status.hceSupported
          ? 'Reader Mode + HCE supported${_status.secureNfcEnabled ? " • Secure NFC" : ""}'
          : 'ISO 14443-A/B • FeliCa • ISO 15693 Reader Ready';
    }

    return Container(
      key: const ValueKey('nfc_hardware_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      decoration: BoxDecoration(
        color: statusColor.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: statusColor.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 19, color: statusColor),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: theme.text,
                  ),
                ),
                Text(
                  subtitle,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    color: theme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          if (_status.supported && !_status.enabled)
            BouncyTap(
              onTap: () => _nfc.openNfcSettings(),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: statusColor,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  'ENABLE',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTabSelector(StationeryTheme theme, bool isDark) {
    const tabs = ['READ', 'WRITE', 'OTHER', 'TASKS'];
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: theme.border, width: 1.2),
      ),
      child: Row(
        children: List.generate(tabs.length, (idx) {
          final isSel = idx == _selectedTab;
          return Expanded(
            child: GestureDetector(
              key: ValueKey('nfc_tab_${tabs[idx].toLowerCase()}'),
              onTap: () {
                SoundService().playTap();
                setState(() => _selectedTab = idx);
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: BoxDecoration(
                  color: isSel ? theme.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Text(
                  tabs[idx],
                  textAlign: TextAlign.center,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.4,
                    color: isSel ? Colors.white : theme.textSecondary,
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  // ===========================================================================
  // TAB 1: READ NFC TAG + INSPECTOR
  // ===========================================================================
  Widget _buildReadTab(StationeryTheme theme, bool isDark) {
    final tag = _lastTag;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Hero Read NFC Tag Button
        BouncyTap(
          key: const ValueKey('nfc_read_tag_btn'),
          onTap: () => _armSessionWithModal(
            title: 'Read NFC Tag',
            mode: 'read',
            initialPrompt: 'Hold back of phone near NFC tag',
          ),
          scaleFraction: 0.96,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 18),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  theme.primary,
                  theme.primary.withValues(alpha: 0.84),
                ],
              ),
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: theme.primary.withValues(alpha: 0.28),
                  blurRadius: 12,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.contactless_rounded,
                    size: 26, color: Colors.white),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    'Read NFC Tag',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 14),

        if (tag == null)
          _buildEmptyReadCard(theme)
        else ...[
          // Decoded NDEF Records section (first if any records present)
          if (tag.records.isNotEmpty) ...[
            _buildSectionTitle(
                theme, 'NDEF Records (${tag.records.length})', Icons.layers_rounded),
            const SizedBox(height: 8),
            ...tag.records.map((rec) => _buildReadRecordCard(theme, rec)),
            const SizedBox(height: 12),
          ],

          // Hardware Spec List (Image 1 match!)
          Row(
            children: [
              Expanded(
                child: _buildSectionTitle(
                    theme, 'Tag Hardware Details', Icons.memory_rounded),
              ),
              BouncyTap(
                onTap: () => _armSessionWithModal(
                  title: 'Read Memory : HEX',
                  mode: 'read_memory',
                  initialPrompt: 'Approach tag to read raw HEX memory',
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: theme.lavenderBubble,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: theme.border),
                  ),
                  child: Text(
                    'HEX Memory',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: theme.primary,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.cardBg,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: theme.border, width: 1.2),
            ),
            child: Column(
              children: [
                _tagInfoRow(theme, Icons.waves_rounded, 'Tag type : ${tag.tagType}', tag.chipModel),
                _tagInfoRow(theme, Icons.info_outline_rounded, 'Technologies available', tag.technologies.join(', ')),
                _tagInfoRow(theme, Icons.vpn_key_outlined, 'Serial number (UID)', tag.uidHex, copyable: true),
                _tagInfoRow(theme, Icons.abc_rounded, 'ATQA / SAK', '${tag.atqa}  •  SAK: ${tag.sak}'),
                _tagInfoRow(
                  theme,
                  Icons.lock_outline_rounded,
                  'Protected by password',
                  tag.passwordProtected == null ? 'Unknown' : (tag.passwordProtected! ? 'Yes' : 'No'),
                ),
                _tagInfoRow(theme, Icons.storage_rounded, 'Memory information', tag.memoryInfo),
                _tagInfoRow(theme, Icons.sd_storage_outlined, 'Data format', tag.dataFormat),
                _tagInfoRow(
                  theme,
                  Icons.pie_chart_outline_rounded,
                  'Size',
                  tag.ndefMaxSize > 0 ? '${tag.ndefSize} / ${tag.ndefMaxSize} Bytes' : '${tag.ndefSize} Bytes',
                ),
                _tagInfoRow(theme, Icons.edit_rounded, 'Writable', tag.isWritable ? 'Yes' : 'No'),
                _tagInfoRow(
                  theme,
                  Icons.lock_rounded,
                  'Can be made Read-Only',
                  tag.canMakeReadOnly ? 'Yes' : 'No',
                  isLast: true,
                ),
              ],
            ),
          ),
        ],

        if (_scanHistory.length > 1) ...[
          const SizedBox(height: 16),
          _buildSectionTitle(
              theme, 'Recent Tag Scans (${_scanHistory.length})', Icons.history_rounded),
          const SizedBox(height: 8),
          ..._scanHistory.skip(1).take(5).map((item) => Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: BouncyTap(
                  onTap: () => setState(() => _lastTag = item),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: theme.cardBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: theme.border),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.nfc_rounded, size: 17, color: theme.primary),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            '${item.chipModel} • ${item.uidHex}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: theme.text,
                            ),
                          ),
                        ),
                        Text(
                          '${item.records.length} rec',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            color: theme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )),
        ],
      ],
    );
  }

  Widget _buildEmptyReadCard(StationeryTheme theme) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 34),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: theme.border, width: 1.2),
      ),
      child: Column(
        children: [
          Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: theme.lavenderBubble,
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.contactless_rounded, size: 36, color: theme.primary),
          ),
          const SizedBox(height: 12),
          Text(
            'No NFC Tag Scanned Yet',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: theme.text,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            'Tap "Read NFC Tag" above, then touch any NFC sticker, keyfob, smart card, or access pass to the back of your phone.',
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              color: theme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _tagInfoRow(
    StationeryTheme theme,
    IconData icon,
    String title,
    String value, {
    bool copyable = false,
    bool isLast = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
      decoration: BoxDecoration(
        border: isLast
            ? null
            : Border(bottom: BorderSide(color: theme.border.withValues(alpha: 0.65))),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: theme.bg,
              shape: BoxShape.circle,
              border: Border.all(color: theme.border),
            ),
            child: Icon(icon, size: 17, color: theme.primary),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: theme.text,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  value,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: theme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          if (copyable)
            IconButton(
              icon: Icon(Icons.copy_rounded, size: 16, color: theme.primary),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: value));
                _showSnack('$title copied');
              },
            ),
        ],
      ),
    );
  }

  Widget _buildReadRecordCard(StationeryTheme theme, NfcRecordItem rec) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: BouncyTap(
        onTap: () => _showRecordActionsDialog(rec),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
          decoration: BoxDecoration(
            color: theme.cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: theme.primary.withValues(alpha: 0.4)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: theme.lavenderBubble,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(_iconForRecordKind(rec.kind), size: 19, color: theme.primary),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${rec.title} • ${rec.estimatedBytes()} B',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: theme.primary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      rec.value,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: theme.text,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.more_vert_rounded, size: 18, color: theme.textSecondary),
            ],
          ),
        ),
      ),
    );
  }

  /// Image 2: Record popup with Open / View details / Copy to clipboard / Save / Cancel
  void _showRecordActionsDialog(NfcRecordItem rec) {
    final theme = widget.theme;
    SoundService().playTap();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text(
          'Record · ${rec.title}',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: theme.text,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: theme.bg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: theme.border),
              ),
              child: Text(
                rec.value,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: theme.text,
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (rec.actionUri != null || rec.kind == 'url' || rec.kind == 'tel' || rec.kind == 'email')
              _recordActionOption(theme, Icons.open_in_new_rounded, 'Open', () async {
                Navigator.of(ctx).pop();
                final ok = await _nfc.executeRecordAction(rec);
                if (!ok) _showSnack('No app found to open ${rec.value}', isError: true);
              }),
            _recordActionOption(theme, Icons.code_rounded, 'View details', () {
              Navigator.of(ctx).pop();
              _showRecordDetailsDialog(rec);
            }),
            _recordActionOption(theme, Icons.copy_rounded, 'Copy to clipboard', () {
              Navigator.of(ctx).pop();
              Clipboard.setData(ClipboardData(text: rec.value));
              _showSnack('Copied to clipboard');
            }),
            _recordActionOption(theme, Icons.bookmark_add_outlined, 'Save to Saved Messages', () {
              Navigator.of(ctx).pop();
              _saveRecordToLibrary(rec);
            }),
            _recordActionOption(theme, Icons.edit_rounded, 'Load into Writer Queue', () {
              Navigator.of(ctx).pop();
              setState(() {
                _writeQueue.add(rec);
                _selectedTab = 1;
              });
              _recalcWriteBytes();
            }),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('Cancel', style: TextStyle(color: theme.textSecondary)),
          ),
        ],
      ),
    );
  }

  Widget _recordActionOption(
      StationeryTheme theme, IconData icon, String label, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: BouncyTap(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            color: theme.bg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: theme.border),
          ),
          child: Row(
            children: [
              Icon(icon, size: 17, color: theme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: theme.text,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showRecordDetailsDialog(NfcRecordItem rec) {
    final theme = widget.theme;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text('Record Inspector',
            style: GoogleFonts.plusJakartaSans(
                fontWeight: FontWeight.w800, color: theme.text)),
        content: SingleChildScrollView(
          child: Text(
            'Kind: ${rec.kind}\nTNF: ${rec.tnf}\nType: ${rec.typeStr}\nBytes: ${rec.estimatedBytes()}\n\nValue:\n${rec.value}\n\nPayload HEX:\n${rec.payloadHex}',
            style: GoogleFonts.jetBrainsMono(fontSize: 11.5, color: theme.text),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('Close', style: TextStyle(color: theme.primary)),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // TAB 2: WRITE NFC TAG (Images 3, 4, 8, 10, 11, 12, 13)
  // ===========================================================================
  Widget _buildWriteTab(StationeryTheme theme, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Top Action Buttons matching Image 3 + Saved NFC Messages (Image 11)
        _writeActionTile(
          key: const ValueKey('nfc_add_record_btn'),
          theme: theme,
          icon: Icons.add_circle_rounded,
          title: 'Add a record',
          subtitle: 'URL, Text, Wi-Fi, Business Card, Tel, SMS, Email, App',
          onTap: _showAddRecordTypeSheet,
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _writeActionTile(
                key: const ValueKey('nfc_saved_msgs_btn'),
                theme: theme,
                icon: Icons.bookmarks_rounded,
                title: 'Saved (${_savedMessages.length})',
                subtitle: 'Reusable cards',
                onTap: _showSavedMessagesSheet,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _writeActionTile(
                key: const ValueKey('nfc_more_options_btn'),
                theme: theme,
                icon: Icons.tune_rounded,
                title: 'More options',
                subtitle: 'Clone / Clear',
                onTap: _showWriteMoreOptions,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // Quick 1-Tap Creators matching NFC.cool (Business Card + Wi-Fi Share)
        Row(
          children: [
            Expanded(
              child: _miniQuickChip(
                theme,
                Icons.badge_rounded,
                'Business Card',
                () => _openRecordEditor(kind: 'vcard'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _miniQuickChip(
                theme,
                Icons.wifi_rounded,
                'Wi-Fi Card',
                () => _openRecordEditor(kind: 'wifi'),
              ),
            ),
          ],
        ),

        const SizedBox(height: 10),

        // Write / XX Bytes Hero Button (Image 3)
        BouncyTap(
          key: const ValueKey('nfc_write_bytes_btn'),
          onTap: _writeQueue.isEmpty
              ? () => _showSnack('Add at least one record first')
              : () => _armWriteDialog(
                    title: 'Write on NFC Tag',
                    mode: 'write',
                    records: _writeQueue,
                  ),
          scaleFraction: 0.96,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
            decoration: BoxDecoration(
              color: _writeQueue.isEmpty
                  ? theme.primary.withValues(alpha: 0.45)
                  : theme.primary,
              borderRadius: BorderRadius.circular(18),
              boxShadow: _writeQueue.isEmpty
                  ? []
                  : [
                      BoxShadow(
                        color: theme.primary.withValues(alpha: 0.28),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.download_for_offline_rounded,
                    size: 20, color: Colors.white),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Write / $_estimatedWriteBytes Bytes',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 14),

        if (_writeQueue.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 18),
            decoration: BoxDecoration(
              color: theme.cardBg,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: theme.border),
            ),
            child: Column(
              children: [
                Icon(Icons.note_add_outlined, size: 32, color: theme.primary),
                const SizedBox(height: 8),
                Text(
                  'Write Queue Empty',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: theme.text,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Tap "Add a record", "Business Card", or "Wi-Fi Card" above so any device sees the exact same content when tapping your tag.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    color: theme.textSecondary,
                  ),
                ),
              ],
            ),
          )
        else
          ...List.generate(_writeQueue.length, (i) {
            final rec = _writeQueue[i];
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: theme.cardBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: theme.border, width: 1.2),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: theme.lavenderBubble,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(_iconForRecordKind(rec.kind),
                          size: 18, color: theme.primary),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: GestureDetector(
                        onTap: () => _openRecordEditor(kind: rec.kind, editIndex: i),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${rec.title} : ${rec.estimatedBytes()} Bytes',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: theme.text,
                              ),
                            ),
                            Text(
                              rec.value,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11.5,
                                color: theme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.bookmark_add_outlined,
                          size: 17, color: theme.primary),
                      tooltip: 'Save',
                      onPressed: () => _saveRecordToLibrary(rec),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        InkWell(
                          onTap: i > 0
                              ? () {
                                  setState(() {
                                    final item = _writeQueue.removeAt(i);
                                    _writeQueue.insert(i - 1, item);
                                  });
                                }
                              : null,
                          child: Icon(Icons.arrow_drop_up_rounded,
                              size: 20,
                              color: i > 0 ? theme.text : theme.border),
                        ),
                        InkWell(
                          onTap: i < _writeQueue.length - 1
                              ? () {
                                  setState(() {
                                    final item = _writeQueue.removeAt(i);
                                    _writeQueue.insert(i + 1, item);
                                  });
                                }
                              : null,
                          child: Icon(Icons.arrow_drop_down_rounded,
                              size: 20,
                              color: i < _writeQueue.length - 1
                                  ? theme.text
                                  : theme.border),
                        ),
                      ],
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded,
                          size: 17, color: Color(0xFFEF4444)),
                      onPressed: () {
                        setState(() => _writeQueue.removeAt(i));
                        _recalcWriteBytes();
                      },
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _writeActionTile({
    Key? key,
    required StationeryTheme theme,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return BouncyTap(
      key: key,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
        decoration: BoxDecoration(
          color: theme.cardBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: theme.border, width: 1.2),
        ),
        child: Row(
          children: [
            Icon(icon, size: 22, color: theme.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: theme.text,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 10.5,
                      color: theme.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniQuickChip(
      StationeryTheme theme, IconData icon, String label, VoidCallback onTap) {
    return BouncyTap(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        decoration: BoxDecoration(
          color: theme.lavenderBubble.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: theme.primary.withValues(alpha: 0.3)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 15, color: theme.primary),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: theme.text,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Image 12: Create NFC Message type picker popup
  void _showAddRecordTypeSheet() {
    final theme = widget.theme;
    const types = [
      ('url', 'Web Link', 'https:// URL opened on tap', Icons.language_rounded),
      ('wifi', 'Wi-Fi', 'Auto Wi-Fi join card (WFA)', Icons.wifi_rounded),
      ('vcard', 'Business Card', 'Digital contact card (vCard)', Icons.badge_rounded),
      ('text', 'Text', 'Plain UTF-8 note on tag', Icons.description_outlined),
      ('tel', 'Telephone Number', 'One-tap dial phone number', Icons.call_rounded),
      ('sms', 'SMS', 'Pre-filled text message', Icons.sms_outlined),
      ('email', 'Email', 'Pre-filled email & subject', Icons.alternate_email_rounded),
      ('location', 'Location', 'GPS geo coordinates pin', Icons.location_on_outlined),
      ('app', 'Application', 'Launch Android package by ID', Icons.apps_rounded),
      ('custom_uri', 'Custom URI', 'Deep link / scheme URI', Icons.link_rounded),
    ];

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(
          'Create NFC Message',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: theme.text,
          ),
        ),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: types.map((entry) {
                final (kind, title, sub, icon) = entry;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 7),
                  child: BouncyTap(
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _openRecordEditor(kind: kind);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: theme.bg,
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(color: theme.border),
                      ),
                      child: Row(
                        children: [
                          Icon(icon, size: 19, color: theme.primary),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(title,
                                    style: GoogleFonts.plusJakartaSans(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                        color: theme.text)),
                                Text(sub,
                                    style: GoogleFonts.plusJakartaSans(
                                        fontSize: 10.5,
                                        color: theme.textSecondary)),
                              ],
                            ),
                          ),
                          Icon(Icons.chevron_right_rounded,
                              size: 18, color: theme.textSecondary),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
      ),
    );
  }

  /// Record Editor supporting Web Link, Wi-Fi (Image 13), Business Card (Image 10), Text, Tel, SMS, Email, Location, App
  void _openRecordEditor({required String kind, int? editIndex}) {
    final theme = widget.theme;
    final existing = editIndex != null ? _writeQueue[editIndex] : null;
    final c1 = TextEditingController(
      text: kind == 'wifi'
          ? (existing?.extras['ssid'] ?? '')
          : kind == 'vcard'
              ? (existing?.extras['name'] ?? '')
              : kind == 'location'
                  ? (existing?.extras['lat'] ?? '')
                  : (existing?.value ?? ''),
    );
    final c2 = TextEditingController(
      text: kind == 'wifi'
          ? (existing?.extras['password'] ?? '')
          : kind == 'vcard'
              ? (existing?.extras['phone'] ?? '')
              : kind == 'sms' || kind == 'email'
                  ? (existing?.extras['body'] ?? '')
                  : kind == 'location'
                      ? (existing?.extras['lng'] ?? '')
                      : '',
    );
    final c3 = TextEditingController(
      text: kind == 'vcard'
          ? (existing?.extras['email'] ?? '')
          : kind == 'email'
              ? (existing?.extras['subject'] ?? '')
              : '',
    );
    final c4 = TextEditingController(text: existing?.extras['org'] ?? '');
    final c5 = TextEditingController(text: existing?.extras['role'] ?? '');
    final c6 = TextEditingController(text: existing?.extras['website'] ?? '');
    String wifiAuth = existing?.extras['auth'] ?? 'WPA2';

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => AlertDialog(
          backgroundColor: theme.cardBg,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: Text(
            kind == 'vcard'
                ? 'NFC Business Card'
                : kind == 'wifi'
                    ? 'Wi-Fi Share'
                    : 'Configure ${_labelForKind(kind)}',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 16.5,
              fontWeight: FontWeight.w800,
              color: theme.text,
            ),
          ),
          content: SizedBox(
            width: 360,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _editorField(
                    theme,
                    c1,
                    label: switch (kind) {
                      'wifi' => 'Network Name (SSID)',
                      'vcard' => 'Full Name',
                      'url' => 'Website URL (e.g. tooler.app)',
                      'tel' => 'Phone Number',
                      'sms' => 'Recipient Phone Number',
                      'email' => 'Recipient Email',
                      'location' => 'Latitude (e.g. 28.6139)',
                      'app' => 'Android Package (e.g. com.tooler.tooler)',
                      _ => 'Content',
                    },
                  ),
                  if (kind == 'wifi') ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: wifiAuth,
                      dropdownColor: theme.cardBg,
                      decoration: InputDecoration(
                        labelText: 'Security',
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      items: const ['WPA2', 'WPA', 'Open']
                          .map((a) => DropdownMenuItem(value: a, child: Text(a)))
                          .toList(),
                      onChanged: (v) => setModal(() => wifiAuth = v ?? 'WPA2'),
                    ),
                    const SizedBox(height: 8),
                    _editorField(theme, c2, label: 'Wi-Fi Password'),
                  ] else if (kind == 'vcard') ...[
                    const SizedBox(height: 8),
                    _editorField(theme, c2, label: 'Phone'),
                    const SizedBox(height: 8),
                    _editorField(theme, c3, label: 'Email'),
                    const SizedBox(height: 8),
                    _editorField(theme, c4, label: 'Company / Organization'),
                    const SizedBox(height: 8),
                    _editorField(theme, c5, label: 'Job Title / Role'),
                    const SizedBox(height: 8),
                    _editorField(theme, c6, label: 'Website URL'),
                  ] else if (kind == 'sms') ...[
                    const SizedBox(height: 8),
                    _editorField(theme, c2, label: 'Message Body'),
                  ] else if (kind == 'email') ...[
                    const SizedBox(height: 8),
                    _editorField(theme, c3, label: 'Subject'),
                    const SizedBox(height: 8),
                    _editorField(theme, c2, label: 'Email Body'),
                  ] else if (kind == 'location') ...[
                    const SizedBox(height: 8),
                    _editorField(theme, c2, label: 'Longitude (e.g. 77.2090)'),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text('Cancel', style: TextStyle(color: theme.textSecondary)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: theme.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () {
                final v1 = c1.text.trim();
                if (v1.isEmpty) return;
                NfcRecordItem built;
                final id = existing?.id ?? 'rec_${DateTime.now().microsecondsSinceEpoch}';
                if (kind == 'wifi') {
                  built = NfcRecordItem(
                    id: id,
                    kind: 'wifi',
                    title: 'Wi-Fi',
                    value: '$v1 ($wifiAuth)',
                    extras: {
                      'ssid': v1,
                      'password': c2.text,
                      'auth': wifiAuth,
                    },
                  );
                } else if (kind == 'vcard') {
                  final extras = {
                    'name': v1,
                    'phone': c2.text.trim(),
                    'email': c3.text.trim(),
                    'org': c4.text.trim(),
                    'role': c5.text.trim(),
                    'website': c6.text.trim(),
                  };
                  extras['rawVcard'] = NfcRecordItem.buildVcardString(extras);
                  built = NfcRecordItem(
                    id: id,
                    kind: 'vcard',
                    title: 'Business Card',
                    value: v1,
                    extras: extras,
                  );
                } else if (kind == 'location') {
                  built = NfcRecordItem(
                    id: id,
                    kind: 'location',
                    title: 'Location',
                    value: 'geo:$v1,${c2.text.trim()}',
                    extras: {'lat': v1, 'lng': c2.text.trim()},
                  );
                } else if (kind == 'sms') {
                  built = NfcRecordItem(
                    id: id,
                    kind: 'sms',
                    title: 'SMS',
                    value: v1,
                    extras: {'body': c2.text.trim()},
                  );
                } else if (kind == 'email') {
                  built = NfcRecordItem(
                    id: id,
                    kind: 'email',
                    title: 'Email',
                    value: v1,
                    extras: {'subject': c3.text.trim(), 'body': c2.text.trim()},
                  );
                } else {
                  built = NfcRecordItem(
                    id: id,
                    kind: kind,
                    title: _labelForKind(kind),
                    value: v1,
                  );
                }

                setState(() {
                  if (editIndex != null) {
                    _writeQueue[editIndex] = built;
                  } else {
                    _writeQueue.add(built);
                  }
                });
                _recalcWriteBytes();
                Navigator.of(ctx).pop();
              },
              child: const Text('Save Record'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _editorField(
      StationeryTheme theme, TextEditingController controller, {required String label}) {
    return TextField(
      controller: controller,
      style: GoogleFonts.plusJakartaSans(fontSize: 13.5, color: theme.text),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: GoogleFonts.plusJakartaSans(fontSize: 12, color: theme.textSecondary),
        filled: true,
        fillColor: theme.bg,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  void _showWriteMoreOptions() {
    final theme = widget.theme;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text('Write Queue Options',
            style: GoogleFonts.plusJakartaSans(
                fontWeight: FontWeight.w800, color: theme.text)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _recordActionOption(theme, Icons.copy_all_rounded, 'Clone Records from Last Read Tag', () {
              Navigator.of(ctx).pop();
              if (_lastTag == null || _lastTag!.records.isEmpty) {
                _showSnack('Read a tag with NDEF records first');
                return;
              }
              setState(() => _writeQueue = List.from(_lastTag!.records));
              _recalcWriteBytes();
              _showSnack('Cloned ${_writeQueue.length} records into queue');
            }),
            _recordActionOption(theme, Icons.delete_sweep_rounded, 'Clear Write Queue', () {
              Navigator.of(ctx).pop();
              setState(() => _writeQueue.clear());
              _recalcWriteBytes();
            }),
          ],
        ),
      ),
    );
  }

  Future<void> _saveRecordToLibrary(NfcRecordItem rec) async {
    final saved = SavedNfcMessage(
      id: 'saved_${DateTime.now().microsecondsSinceEpoch}',
      name: rec.title,
      record: rec,
      createdAt: DateTime.now(),
    );
    setState(() => _savedMessages.insert(0, saved));
    await StorageService()
        .saveNfcSavedMessages(_savedMessages.map((e) => e.toJson()).toList());
    _showSnack('Saved "${rec.title}" to Saved Messages');
  }

  /// Image 11: Saved NFC Messages library sheet
  void _showSavedMessagesSheet() {
    final theme = widget.theme;
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => AlertDialog(
          backgroundColor: theme.cardBg,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: Text('Saved NFC Messages',
              style: GoogleFonts.plusJakartaSans(
                  fontSize: 17, fontWeight: FontWeight.w800, color: theme.text)),
          content: SizedBox(
            width: 360,
            child: _savedMessages.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      'No saved NFC cards yet. Tap the bookmark icon on any Write record or Read record to reuse it forever.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.plusJakartaSans(
                          fontSize: 12.5, color: theme.textSecondary),
                    ),
                  )
                : SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: List.generate(_savedMessages.length, (i) {
                        final msg = _savedMessages[i];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: BouncyTap(
                            onTap: () {
                              Navigator.of(ctx).pop();
                              setState(() => _writeQueue.add(msg.record));
                              _recalcWriteBytes();
                              _showSnack('Added "${msg.name}" to Write Queue');
                            },
                            child: Container(
                              padding: const EdgeInsets.all(11),
                              decoration: BoxDecoration(
                                color: theme.bg,
                                borderRadius: BorderRadius.circular(13),
                                border: Border.all(color: theme.border),
                              ),
                              child: Row(
                                children: [
                                  Icon(_iconForRecordKind(msg.record.kind),
                                      size: 20, color: theme.primary),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(msg.record.title.toUpperCase(),
                                            style: GoogleFonts.plusJakartaSans(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w800,
                                                color: theme.primary)),
                                        Text(
                                          msg.record.value,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.plusJakartaSans(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: theme.text),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.delete_outline_rounded,
                                        size: 17, color: Color(0xFFEF4444)),
                                    onPressed: () async {
                                      setState(() => _savedMessages.removeAt(i));
                                      setModal(() {});
                                      await StorageService().saveNfcSavedMessages(
                                          _savedMessages.map((e) => e.toJson()).toList());
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text('Close', style: TextStyle(color: theme.primary)),
            ),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // TAB 3: OTHER / HARDWARE TOOLS (Images 5 & 6)
  // ===========================================================================
  Widget _buildOtherToolsTab(StationeryTheme theme, bool isDark) {
    final tools = [
      (
        'copy_tag',
        Icons.copy_all_rounded,
        'Copy tag',
        'Read source tag then clone onto target tag',
        () {
          _isCopyToInfinityActive = false;
          _pendingCopyReadPhase = true;
          _armSessionWithModal(
            title: 'Step 1: Read Source Tag',
            mode: 'read',
            initialPrompt: 'Approach the source NFC tag to copy',
          );
        },
      ),
      (
        'copy_infinity',
        Icons.all_inclusive_rounded,
        'Copy to infinity!',
        'Batch clone identical NDEF data onto unlimited tags',
        () {
          _isCopyToInfinityActive = true;
          _pendingCopyReadPhase = true;
          _armSessionWithModal(
            title: 'Copy to Infinity — Step 1',
            mode: 'read',
            initialPrompt: 'Scan master tag, then tap target tags endlessly',
          );
        },
      ),
      (
        'erase_tag',
        Icons.delete_sweep_rounded,
        'Erase tag',
        'Wipe NDEF records safely to empty tag',
        () => _armSessionWithModal(title: 'Erase NFC Tag', mode: 'erase'),
      ),
      (
        'lock_tag',
        Icons.lock_rounded,
        'Lock tag (Permanent Read-Only)',
        'Irreversible hardware write-protection',
        _confirmLockTagDialog,
      ),
      (
        'read_memory',
        Icons.layers_rounded,
        'Read memory',
        'Inspect raw page-by-page HEX & ASCII dump',
        () => _armSessionWithModal(
            title: 'Read memory : HEX',
            mode: 'read_memory',
            initialPrompt: 'Hold tag steady to dump all memory pages'),
      ),
      (
        'format_memory',
        Icons.storage_rounded,
        'Format memory',
        'Format uninitialized NDEF partition',
        () => _armSessionWithModal(title: 'Format NFC Memory', mode: 'format'),
      ),
      (
        'set_password',
        Icons.vpn_key_rounded,
        'Set password (NTAG21x)',
        'Protect tag writes from Page 04 with 4-char/hex key',
        () => _showPasswordDialog(enable: true),
      ),
      (
        'remove_password',
        Icons.key_off_rounded,
        'Remove password (NTAG21x)',
        'Authenticate & unlock NTAG hardware write protection',
        () => _showPasswordDialog(enable: false),
      ),
      (
        'advanced_cmds',
        Icons.memory_rounded,
        'Advanced NFC commands',
        'Send raw ISO-DEP APDU or NfcA/NfcV hex frames',
        _showAdvancedCommandsDialog,
      ),
      (
        'write_dump',
        Icons.file_upload_rounded,
        'Write raw HEX dump',
        'Program 4-byte user pages from raw HEX bytes',
        _showWriteDumpDialog,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...tools.map((entry) {
          final (keyId, icon, title, sub, onTap) = entry;
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: BouncyTap(
              key: ValueKey('nfc_tool_$keyId'),
              onTap: onTap,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                decoration: BoxDecoration(
                  color: theme.cardBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: theme.border, width: 1.2),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: theme.lavenderBubble,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(icon, size: 19, color: theme.primary),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title,
                              style: GoogleFonts.plusJakartaSans(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: theme.text)),
                          Text(sub,
                              style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11, color: theme.textSecondary)),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded,
                        size: 18, color: theme.textSecondary),
                  ],
                ),
              ),
            ),
          );
        }),
        if (_advancedLastLog != null) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.cardBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: theme.border),
            ),
            child: Text(
              _advancedLastLog!,
              style: GoogleFonts.jetBrainsMono(fontSize: 11, color: theme.text),
            ),
          ),
        ],
      ],
    );
  }

  /// Image 6: Read memory : HEX sheet
  void _showMemoryHexSheet(NfcTagData tag) {
    final theme = widget.theme;
    final pages = tag.memoryPages;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Row(
          children: [
            Expanded(
              child: Text(
                'Read memory : HEX',
                style: GoogleFonts.plusJakartaSans(
                    fontSize: 16.5, fontWeight: FontWeight.w800, color: theme.text),
              ),
            ),
            IconButton(
              icon: Icon(Icons.copy_rounded, size: 18, color: theme.primary),
              onPressed: () {
                final dump = pages.map((p) => '${p.addr}: ${p.hex} (${p.ascii})').join('\n');
                Clipboard.setData(ClipboardData(text: dump));
                _showSnack('Copied HEX memory dump');
              },
            ),
          ],
        ),
        content: SizedBox(
          width: 380,
          height: 360,
          child: pages.isEmpty
              ? Center(
                  child: Text(
                    'This tag did not expose raw page reads (${tag.tagType}).',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(color: theme.textSecondary),
                  ),
                )
              : ListView.separated(
                  itemCount: pages.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (_, idx) {
                    final p = pages[idx];
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: theme.bg,
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: theme.border),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.layers_rounded, size: 16, color: theme.primary),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Addr. ${p.addr} : ${p.label}',
                                  style: GoogleFonts.plusJakartaSans(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: theme.text),
                                ),
                                Text(
                                  '${p.hex}   [${p.ascii}]',
                                  style: GoogleFonts.jetBrainsMono(
                                      fontSize: 11, color: theme.textSecondary),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('Close', style: TextStyle(color: theme.primary)),
          ),
        ],
      ),
    );
  }

  void _confirmLockTagDialog() {
    final theme = widget.theme;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text('Lock Tag Permanently?',
            style: GoogleFonts.plusJakartaSans(
                fontWeight: FontWeight.w800, color: const Color(0xFFEF4444))),
        content: Text(
          'Locking makes an NFC tag permanently Read-Only. It can NEVER be rewritten or erased again.',
          style: GoogleFonts.plusJakartaSans(fontSize: 13, color: theme.text),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('Cancel', style: TextStyle(color: theme.textSecondary)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEF4444),
                foregroundColor: Colors.white),
            onPressed: () {
              Navigator.of(ctx).pop();
              _armSessionWithModal(title: 'Lock NFC Tag', mode: 'lock');
            },
            child: const Text('Lock Permanently'),
          ),
        ],
      ),
    );
  }

  void _showPasswordDialog({required bool enable}) {
    final theme = widget.theme;
    final oldCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text(enable ? 'Set NTAG21x Password' : 'Remove NTAG21x Password',
            style: GoogleFonts.plusJakartaSans(
                fontWeight: FontWeight.w800, color: theme.text)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (enable)
              _editorField(theme, oldCtrl, label: 'Current Password (blank if none)'),
            if (enable) const SizedBox(height: 8),
            _editorField(
              theme,
              newCtrl,
              label: enable
                  ? 'New 4-char or 8-hex key (e.g. 1234 or A1B2C3D4)'
                  : 'Existing 4-char or 8-hex Password',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('Cancel', style: TextStyle(color: theme.textSecondary)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: theme.primary, foregroundColor: Colors.white),
            onPressed: () {
              final pwd = newCtrl.text.trim();
              if (pwd.isEmpty) return;
              Navigator.of(ctx).pop();
              _armSessionWithModal(
                title: enable ? 'Set Hardware Password' : 'Remove Password',
                mode: enable ? 'set_password' : 'remove_password',
                password: pwd,
                oldPassword: enable ? oldCtrl.text.trim() : pwd,
              );
            },
            child: Text(enable ? 'Program Key' : 'Unlock Tag'),
          ),
        ],
      ),
    );
  }

  void _showAdvancedCommandsDialog() {
    final theme = widget.theme;
    final cmdCtrl = TextEditingController(text: '60');
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text('Advanced NFC Commands',
            style: GoogleFonts.plusJakartaSans(
                fontWeight: FontWeight.w800, color: theme.text)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _editorField(theme, cmdCtrl, label: 'HEX Command (e.g. 60 or 30 00)'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                ('GET_VER', '60'),
                ('READ P0', '30 00'),
                ('READ P4', '30 04'),
                ('SELECT NDEF', '00 A4 04 00 07 D2 76 00 00 85 01 01 00'),
              ].map((e) => ActionChip(
                    label: Text(e.$1, style: const TextStyle(fontSize: 10.5)),
                    onPressed: () => cmdCtrl.text = e.$2,
                  )).toList(),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('Cancel', style: TextStyle(color: theme.textSecondary)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: theme.primary, foregroundColor: Colors.white),
            onPressed: () {
              final hex = cmdCtrl.text.trim();
              if (hex.isEmpty) return;
              Navigator.of(ctx).pop();
              _armSessionWithModal(
                title: 'Send Raw Command',
                mode: 'advanced_cmd',
                commandHex: hex,
              );
            },
            child: const Text('Send to Tag'),
          ),
        ],
      ),
    );
  }

  void _showWriteDumpDialog() {
    final theme = widget.theme;
    final dumpCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text('Write Raw HEX Dump',
            style: GoogleFonts.plusJakartaSans(
                fontWeight: FontWeight.w800, color: theme.text)),
        content: _editorField(
          theme,
          dumpCtrl,
          label: 'User Page HEX bytes (4-byte blocks starting Page 04)',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('Cancel', style: TextStyle(color: theme.textSecondary)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: theme.primary, foregroundColor: Colors.white),
            onPressed: () {
              final hex = dumpCtrl.text.trim();
              if (hex.isEmpty) return;
              Navigator.of(ctx).pop();
              _armSessionWithModal(
                title: 'Write HEX Dump',
                mode: 'write_dump',
                dumpHex: hex,
              );
            },
            child: const Text('Program Pages'),
          ),
        ],
      ),
    );
  }

  void _showAdvancedResultDialog(String summary) {
    final theme = widget.theme;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text('Tag Response',
            style: GoogleFonts.plusJakartaSans(
                fontWeight: FontWeight.w800, color: theme.text)),
        content: SelectableText(summary,
            style: GoogleFonts.jetBrainsMono(fontSize: 12, color: theme.text)),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: summary));
              Navigator.of(ctx).pop();
            },
            child: Text('Copy', style: TextStyle(color: theme.primary)),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // TAB 4: TASKS / NFC AUTOMATIONS (Image 7)
  // ===========================================================================
  Widget _buildTasksTab(StationeryTheme theme, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _writeActionTile(
          key: const ValueKey('nfc_add_task_btn'),
          theme: theme,
          icon: Icons.add_task_rounded,
          title: 'Create Task Automation',
          subtitle: 'Run conditional actions whenever a tag or UID is scanned',
          onTap: _showCreateTaskDialog,
        ),
        const SizedBox(height: 12),

        if (_taskProfiles.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 18),
            decoration: BoxDecoration(
              color: theme.cardBg,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: theme.border),
            ),
            child: Column(
              children: [
                Icon(Icons.bolt_rounded, size: 32, color: theme.primary),
                const SizedBox(height: 8),
                Text(
                  'No NFC Tasks Created',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: theme.text,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Create automated routines (Scan Counter condition, Open Link, Copy Text, Settings, Sound Alert) and bind them to any Tag UID or write a Tooler Task URI onto an NFC tag.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    color: theme.textSecondary,
                  ),
                ),
              ],
            ),
          )
        else
          ...List.generate(_taskProfiles.length, (i) {
            final prof = _taskProfiles[i];
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: theme.cardBg,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: theme.border, width: 1.2),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.bolt_rounded, size: 18, color: theme.primary),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            prof.name,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: theme.text,
                            ),
                          ),
                        ),
                        Text(
                          'Scans: ${prof.scanCount}',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: theme.primary,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline_rounded,
                              size: 17, color: Color(0xFFEF4444)),
                          onPressed: () async {
                            setState(() => _taskProfiles.removeAt(i));
                            await StorageService().saveNfcTasks(
                                _taskProfiles.map((e) => e.toJson()).toList());
                          },
                        ),
                      ],
                    ),
                    if (prof.boundUidHex != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(
                          'Bound UID: ${prof.boundUidHex}',
                          style: GoogleFonts.jetBrainsMono(
                              fontSize: 10.5, color: theme.textSecondary),
                        ),
                      ),
                    ...prof.actions.map((a) => Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(
                            children: [
                              Icon(Icons.subdirectory_arrow_right_rounded,
                                  size: 14, color: theme.primary),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  '${a.title}${a.subtitle.isNotEmpty ? " · ${a.subtitle}" : ""}',
                                  style: GoogleFonts.plusJakartaSans(
                                      fontSize: 11.5, color: theme.textSecondary),
                                ),
                              ),
                            ],
                          ),
                        )),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _miniQuickChip(theme, Icons.play_arrow_rounded, 'Test Run',
                              () => _executeTaskProfile(prof)),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _miniQuickChip(theme, Icons.nfc_rounded, 'Bind UID', () {
                            _pendingBindTaskId = prof.id;
                            _armSessionWithModal(
                              title: 'Bind Tag UID',
                              mode: 'read',
                              initialPrompt: 'Tap any NFC tag to trigger "${prof.name}"',
                            );
                          }),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _miniQuickChip(theme, Icons.download_rounded, 'Write Tag', () {
                            final uriRec = NfcRecordItem(
                              id: 'task_${prof.id}',
                              kind: 'tooler_task',
                              title: 'Tooler Task',
                              value: 'tooler://nfc/task?id=${prof.id}',
                            );
                            _armWriteDialog(
                              title: 'Write Task Tag',
                              mode: 'write',
                              records: [uriRec],
                            );
                          }),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  void _showCreateTaskDialog() {
    final theme = widget.theme;
    final nameCtrl = TextEditingController(text: 'Desk Routine');
    final actions = <NfcTaskAction>[];

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => AlertDialog(
          backgroundColor: theme.cardBg,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: Text('New NFC Task Flow',
              style: GoogleFonts.plusJakartaSans(
                  fontSize: 16.5, fontWeight: FontWeight.w800, color: theme.text)),
          content: SizedBox(
            width: 360,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _editorField(theme, nameCtrl, label: 'Routine Name'),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _taskPresetChip('Condition: Every 2 Scans', () {
                        setModal(() => actions.add(const NfcTaskAction(
                              id: 'c1',
                              kind: 'condition_scan_count',
                              title: 'Condition: Scan counter',
                              subtitle: 'Trigger every 2 scans',
                              params: {'every': '2'},
                            )));
                      }),
                      _taskPresetChip('+ Open Website', () async {
                        setModal(() => actions.add(const NfcTaskAction(
                              id: 'u1',
                              kind: 'open_url',
                              title: 'Open URL',
                              subtitle: 'https://google.com',
                              params: {'url': 'https://google.com'},
                            )));
                      }),
                      _taskPresetChip('+ Copy Clipboard', () {
                        setModal(() => actions.add(const NfcTaskAction(
                              id: 'cp1',
                              kind: 'copy_text',
                              title: 'Copy Text',
                              subtitle: 'Tooler NFC Scanned',
                              params: {'text': 'Tooler NFC Scanned'},
                            )));
                      }),
                      _taskPresetChip('+ Chime Feedback', () {
                        setModal(() => actions.add(const NfcTaskAction(
                              id: 's1',
                              kind: 'sound_alert',
                              title: 'Play Confirmation Chime',
                              subtitle: 'Hardware sound confirmation',
                            )));
                      }),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ...actions.map((a) => Padding(
                        padding: const EdgeInsets.only(bottom: 5),
                        child: Text(
                          '• ${a.title} (${a.subtitle})',
                          style: GoogleFonts.plusJakartaSans(
                              fontSize: 12, color: theme.text),
                        ),
                      )),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text('Cancel', style: TextStyle(color: theme.textSecondary)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                  backgroundColor: theme.primary, foregroundColor: Colors.white),
              onPressed: () async {
                final name = nameCtrl.text.trim();
                if (name.isEmpty || actions.isEmpty) return;
                final prof = NfcTaskProfile(
                  id: 'nt_${DateTime.now().millisecondsSinceEpoch}',
                  name: name,
                  actions: actions,
                );
                setState(() => _taskProfiles.insert(0, prof));
                await StorageService().saveNfcTasks(
                    _taskProfiles.map((e) => e.toJson()).toList());
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text('Save Task'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _taskPresetChip(String label, VoidCallback onTap) {
    return ActionChip(
      label: Text(label, style: const TextStyle(fontSize: 11)),
      onPressed: onTap,
    );
  }

  // ===========================================================================
  // HELPERS
  // ===========================================================================
  Widget _buildSectionTitle(StationeryTheme theme, String title, IconData icon) {
    return Row(
      children: [
        Icon(icon, size: 16, color: theme.primary),
        const SizedBox(width: 7),
        Flexible(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: theme.text,
            ),
          ),
        ),
      ],
    );
  }

  IconData _iconForRecordKind(String kind) {
    return switch (kind) {
      'url' || 'custom_uri' => Icons.language_rounded,
      'wifi' => Icons.wifi_rounded,
      'vcard' => Icons.badge_rounded,
      'tel' => Icons.call_rounded,
      'sms' => Icons.sms_outlined,
      'email' => Icons.alternate_email_rounded,
      'location' => Icons.location_on_outlined,
      'app' => Icons.apps_rounded,
      'tooler_task' => Icons.bolt_rounded,
      _ => Icons.description_outlined,
    };
  }

  String _labelForKind(String kind) {
    return switch (kind) {
      'url' => 'URL',
      'wifi' => 'Wi-Fi',
      'vcard' => 'Business Card',
      'tel' => 'Telephone',
      'sms' => 'SMS',
      'email' => 'Email',
      'location' => 'Location',
      'app' => 'Application',
      'custom_uri' => 'Custom URI',
      _ => 'Text',
    };
  }
}

/// Pulsing NFC Contactless Modal Card matching Image 4 & Image 9 cleanly!
class _NfcApproachCard extends StatefulWidget {
  final StationeryTheme theme;
  final String title;
  final String statusText;
  final String? errorText;
  final VoidCallback onCancel;

  const _NfcApproachCard({
    required this.theme,
    required this.title,
    required this.statusText,
    required this.errorText,
    required this.onCancel,
  });

  @override
  State<_NfcApproachCard> createState() => _NfcApproachCardState();
}

class _NfcApproachCardState extends State<_NfcApproachCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    return Container(
      width: 310,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: theme.border, width: 1.4),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.32),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            widget.title,
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 16.5,
              fontWeight: FontWeight.w800,
              color: theme.text,
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: 112,
            height: 112,
            child: AnimatedBuilder(
              animation: _pulseCtrl,
              builder: (_, __) => CustomPaint(
                painter: _NfcPulsePainter(
                  progress: _pulseCtrl.value,
                  color: widget.errorText != null
                      ? const Color(0xFFEF4444)
                      : theme.primary,
                ),
                child: const Center(
                  child: Icon(Icons.contactless_rounded,
                      size: 40, color: Colors.white),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            widget.statusText,
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: theme.text,
            ),
          ),
          if (widget.errorText != null) ...[
            const SizedBox(height: 6),
            Text(
              widget.errorText!,
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFFEF4444),
              ),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: widget.onCancel,
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: theme.border),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                padding: const EdgeInsets.symmetric(vertical: 11),
              ),
              child: Text(
                'Cancel',
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.w700,
                  color: theme.text,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NfcPulsePainter extends CustomPainter {
  final double progress;
  final Color color;

  const _NfcPulsePainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = math.min(size.width, size.height) / 2;

    for (int i = 0; i < 3; i++) {
      final p = (progress + i / 3.0) % 1.0;
      final r = 24.0 + (maxR - 24.0) * p;
      final alpha = (1.0 - p) * 0.35;
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..color = color.withValues(alpha: alpha)
          ..style = PaintingStyle.fill,
      );
    }
    canvas.drawCircle(
      center,
      28.0,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );
  }

  @override
  bool shouldRepaint(covariant _NfcPulsePainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
