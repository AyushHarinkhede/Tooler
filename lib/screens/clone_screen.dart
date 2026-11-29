import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../models/clone_models.dart';
import '../services/clone_service.dart';
import '../services/native_alert_service.dart';
import '../services/sound_service.dart';
import '../theme/stationery_theme.dart';
import '../widgets_3d/bouncy_tap.dart';
import '../widgets_3d/clone_image_cropper.dart';

class CloneScreen extends StatefulWidget {
  final StationeryTheme theme;
  final CloneService? service;

  const CloneScreen({
    super.key,
    required this.theme,
    this.service,
  });

  @override
  State<CloneScreen> createState() => _CloneScreenState();
}

class _CloneScreenState extends State<CloneScreen> with WidgetsBindingObserver {
  late final CloneService _service;
  List<CloneProfile> _profiles = [];
  List<CloneScheduledCall> _calls = [];
  List<CloneScheduledMessage> _messages = [];
  AlertPermissionStatus? _permStatus;
  CloneReadinessStatus? _readiness;

  String _activityFilter = 'all'; // 'all' | 'calls' | 'messages'
  String? _selectedProfileId;
  bool _loading = true;
  Timer? _countdownTimer;
  DateTime _now = DateTime.now();

  static const List<String> _accentSwatches = [
    '#6366F1',
    '#EC4899',
    '#10B981',
    '#0EA5E9',
    '#F59E0B',
    '#8B5CF6',
    '#EF4444',
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _service = widget.service ?? CloneService();
    _loadAll();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final nextNow = DateTime.now();
      final hadOverdue = _calls.any(
            (c) => c.isPending && c.scheduledAtMs <= nextNow.millisecondsSinceEpoch,
          ) ||
          _messages.any(
            (m) => m.isPending && m.scheduledAtMs <= nextNow.millisecondsSinceEpoch,
          );
      setState(() {
        _now = nextNow;
      });
      if (hadOverdue) {
        _syncNativeUpdatesOnly();
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _countdownTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadAll();
    }
  }

  Future<void> _loadAll() async {
    final snap = await _service.loadState();
    AlertPermissionStatus? perms;
    CloneReadinessStatus? readiness;
    try {
      perms = await NativeAlertService().getAlertPermissionsStatus();
    } catch (_) {}
    try {
      readiness = await _service.getReadinessStatus();
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _profiles = snap.profiles;
      _calls = snap.calls;
      _messages = snap.messages;
      _permStatus = perms;
      _readiness = readiness;
      if (_selectedProfileId != null &&
          !_profiles.any((p) => p.id == _selectedProfileId)) {
        _selectedProfileId = _profiles.isNotEmpty ? _profiles.first.id : null;
      } else if (_selectedProfileId == null && _profiles.isNotEmpty) {
        _selectedProfileId = _profiles.first.id;
      }
      _loading = false;
    });
  }

  Future<void> _syncNativeUpdatesOnly() async {
    final snap = await _service.loadState();
    if (!mounted) return;
    setState(() {
      _calls = snap.calls;
      _messages = snap.messages;
    });
  }

  Color _parseHexColor(String hex, {Color fallback = const Color(0xFF6366F1)}) {
    try {
      final clean = hex.replaceFirst('#', '');
      if (clean.length == 6) {
        return Color(int.parse('FF$clean', radix: 16));
      }
      if (clean.length == 8) {
        return Color(int.parse(clean, radix: 16));
      }
    } catch (_) {}
    return fallback;
  }

  String _initialsFor(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts[0].substring(0, parts[0].length >= 2 ? 2 : 1).toUpperCase();
    return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
  }

  Widget _buildAvatar({
    required String name,
    required String dpPath,
    required String accentHex,
    required double size,
    Color? borderColor,
  }) {
    final hasFile = dpPath.isNotEmpty && File(dpPath).existsSync();
    final bgColor = _parseHexColor(accentHex, fallback: widget.theme.primary);

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: bgColor,
        border: Border.all(
          color: borderColor ?? widget.theme.border,
          width: 1.5,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: hasFile
          ? Image.file(
              File(dpPath),
              fit: BoxFit.cover,
              width: size,
              height: size,
            )
          : Center(
              child: Text(
                _initialsFor(name),
                style: GoogleFonts.plusJakartaSans(
                  fontSize: size * 0.36,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
    );
  }

  // ===========================================================================
  // ASSIGN FAKE CALL SHEET
  // ===========================================================================

  Future<void> _openFakeCallAssignSheet({CloneScheduledCall? editing}) async {
    SoundService().playClick();
    final initialProfile = _profiles.isNotEmpty
        ? _profiles.firstWhere(
            (p) => p.id == (editing?.profileId ?? _selectedProfileId),
            orElse: () => _profiles.first,
          )
        : null;

    final res = await showModalBottomSheet<_AssignCallOutcome>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _FakeCallAssignSheet(
        theme: widget.theme,
        service: _service,
        profiles: _profiles,
        initialProfile: initialProfile,
        editing: editing,
        accentSwatches: _accentSwatches,
        onNewProfileCreated: (newProf) async {
          final next = [newProf, ..._profiles];
          if (mounted) {
            setState(() {
              _profiles = next;
              _selectedProfileId = newProf.id;
            });
          }
          await _service.saveProfiles(next);
        },
      ),
    );

    if (res == null || !mounted) return;

    final updatedCalls = List<CloneScheduledCall>.from(_calls);
    final idx = updatedCalls.indexWhere((c) => c.id == res.call.id);
    if (idx >= 0) {
      updatedCalls[idx] = res.call;
    } else {
      updatedCalls.insert(0, res.call);
    }
    updatedCalls.sort((a, b) => b.scheduledAtMs.compareTo(a.scheduledAtMs));

    setState(() {
      _calls = updatedCalls;
    });

    if (res.triggerImmediately) {
      await _service.saveAndSyncCalls(
        updatedCalls,
        appIsDark: widget.theme.isDark,
      );
      await _service.triggerCallNow(
        res.call,
        appIsDark: widget.theme.isDark,
      );
      if (mounted) {
        _showSnack('Calling ${res.call.callerName}');
      }
    } else {
      await _service.saveAndSyncCalls(
        updatedCalls,
        appIsDark: widget.theme.isDark,
      );
      if (mounted) {
        final whenStr = DateFormat('dd MMM, hh:mm:ss a').format(
          DateTime.fromMillisecondsSinceEpoch(res.call.scheduledAtMs),
        );
        _showSnack('Scheduled · $whenStr');
      }
    }
  }

  // ===========================================================================
  // ASSIGN FAKE MESSAGE SHEET
  // ===========================================================================

  Future<void> _openFakeMessageAssignSheet({CloneScheduledMessage? editing}) async {
    SoundService().playClick();
    final initialProfile = _profiles.isNotEmpty
        ? _profiles.firstWhere(
            (p) => p.id == (editing?.profileId ?? _selectedProfileId),
            orElse: () => _profiles.first,
          )
        : null;

    final res = await showModalBottomSheet<_AssignMessageOutcome>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _FakeMessageAssignSheet(
        theme: widget.theme,
        service: _service,
        profiles: _profiles,
        initialProfile: initialProfile,
        editing: editing,
        accentSwatches: _accentSwatches,
        onNewProfileCreated: (newProf) async {
          final next = [newProf, ..._profiles];
          if (mounted) {
            setState(() {
              _profiles = next;
              _selectedProfileId = newProf.id;
            });
          }
          await _service.saveProfiles(next);
        },
      ),
    );

    if (res == null || !mounted) return;

    final updatedMsgs = List<CloneScheduledMessage>.from(_messages);
    final idx = updatedMsgs.indexWhere((m) => m.id == res.message.id);
    if (idx >= 0) {
      updatedMsgs[idx] = res.message;
    } else {
      updatedMsgs.insert(0, res.message);
    }
    updatedMsgs.sort((a, b) => b.scheduledAtMs.compareTo(a.scheduledAtMs));

    setState(() {
      _messages = updatedMsgs;
    });

    if (res.triggerImmediately) {
      final delivered = res.message.copyWith(status: 'delivered');
      final i2 = updatedMsgs.indexWhere((m) => m.id == delivered.id);
      if (i2 >= 0) updatedMsgs[i2] = delivered;
      setState(() => _messages = List.from(updatedMsgs));
      await _service.saveAndSyncMessages(
        updatedMsgs,
        appIsDark: widget.theme.isDark,
      );
      await _service.triggerMessageNow(
        delivered,
        appIsDark: widget.theme.isDark,
      );
      if (mounted) {
        _showSnack('Message sent');
      }
    } else {
      await _service.saveAndSyncMessages(
        updatedMsgs,
        appIsDark: widget.theme.isDark,
      );
      if (mounted) {
        final whenStr = DateFormat('dd MMM, hh:mm:ss a').format(
          DateTime.fromMillisecondsSinceEpoch(res.message.scheduledAtMs),
        );
        _showSnack('Scheduled · $whenStr');
      }
    }
  }

  Future<void> _deleteCall(CloneScheduledCall call) async {
    SoundService().playClick();
    final next = _calls.where((c) => c.id != call.id).toList();
    setState(() => _calls = next);
    await _service.saveAndSyncCalls(next, appIsDark: widget.theme.isDark);
  }

  Future<void> _deleteMessage(CloneScheduledMessage msg) async {
    SoundService().playClick();
    final next = _messages.where((m) => m.id != msg.id).toList();
    setState(() => _messages = next);
    await _service.saveAndSyncMessages(next, appIsDark: widget.theme.isDark);
  }

  Future<void> _clearCompletedHistory() async {
    SoundService().playClick();
    final nextCalls = _calls.where((c) => c.isPending).toList();
    final nextMsgs = _messages.where((m) => m.isPending).toList();
    setState(() {
      _calls = nextCalls;
      _messages = nextMsgs;
    });
    await _service.saveAndSyncCalls(nextCalls, appIsDark: widget.theme.isDark);
    await _service.saveAndSyncMessages(nextMsgs, appIsDark: widget.theme.isDark);
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: GoogleFonts.plusJakartaSans(
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
          backgroundColor: widget.theme.primary,
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 84),
          duration: const Duration(milliseconds: 2200),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
  }

  // ===========================================================================
  // MAIN BUILD
  // ===========================================================================

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;

    return Column(
      children: [
        Expanded(
          child: _loading
              ? Center(child: CircularProgressIndicator(color: theme.primary))
              : RefreshIndicator(
                  color: theme.primary,
                  onRefresh: _loadAll,
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(
                      parent: BouncingScrollPhysics(),
                    ),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_readiness != null && !_readiness!.isFullyOptimized)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _CloneBackendReadinessCard(
                              status: _readiness!,
                              legacyPerms: _permStatus,
                              service: _service,
                              theme: theme,
                              onRefresh: _loadAll,
                            ),
                          )
                        else if (_permStatus != null && _permStatus!.needsAction)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: AlertLockHomeReadinessCard(
                              status: _permStatus,
                              theme: theme,
                              onRefresh: _loadAll,
                            ),
                          ),
                        _buildScheduledFeedSection(theme),
                      ],
                    ),
                  ),
                ),
        ),
        _buildBottomDualOptionsBar(theme),
      ],
    );
  }

  Widget _buildScheduledFeedSection(StationeryTheme theme) {
    final items = <_TimelineItem>[
      if (_activityFilter != 'messages')
        ..._calls.map((c) => _TimelineItem.call(c)),
      if (_activityFilter != 'calls')
        ..._messages.map((m) => _TimelineItem.message(m)),
    ];
    items.sort((a, b) {
      // Pending upcoming items first (soonest first), then completed newest first
      if (a.isPending != b.isPending) {
        return a.isPending ? -1 : 1;
      }
      if (a.isPending) {
        return a.timestampMs.compareTo(b.timestampMs);
      }
      return b.timestampMs.compareTo(a.timestampMs);
    });

    final hasCompleted = _calls.any((c) => !c.isPending) || _messages.any((m) => !m.isPending);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Assigned Calls & Messages',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: theme.text,
                ),
              ),
            ),
            if (hasCompleted)
              TextButton(
                onPressed: _clearCompletedHistory,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  'Clear History',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: theme.primary,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _filterChip(theme, 'all', 'All (${_calls.length + _messages.length})'),
            _filterChip(theme, 'calls', 'Calls (${_calls.length})'),
            _filterChip(theme, 'messages', 'Messages (${_messages.length})'),
          ],
        ),
        const SizedBox(height: 12),
        if (items.isEmpty)
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: theme.cardBg,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: theme.border, width: 1.2),
            ),
            child: Center(
              child: Column(
                children: [
                  Icon(
                    Icons.schedule_send_rounded,
                    size: 32,
                    color: theme.primary.withValues(alpha: 0.7),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Nothing assigned',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: theme.text,
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          ...items.map((item) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: item.call != null
                    ? _buildCallAssignmentCard(theme, item.call!)
                    : _buildMessageAssignmentCard(theme, item.message!),
              )),
      ],
    );
  }

  Widget _filterChip(StationeryTheme theme, String key, String label) {
    final selected = _activityFilter == key;
    return BouncyTap(
      onTap: () {
        SoundService().playTap();
        setState(() => _activityFilter = key);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? theme.primary : theme.cardBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: selected ? theme.primary : theme.border),
        ),
        child: Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : theme.text,
          ),
        ),
      ),
    );
  }

  String _formatCountdown(int targetMs) {
    final diffSec = ((targetMs - _now.millisecondsSinceEpoch) / 1000).ceil();
    if (diffSec <= 0) return 'Landing now...';
    if (diffSec < 60) return 'Lands in ${diffSec}s';
    final mins = diffSec ~/ 60;
    final secs = diffSec % 60;
    if (mins < 60) return 'Lands in ${mins}m ${secs}s';
    final hrs = mins ~/ 60;
    final remMins = mins % 60;
    return 'Lands in ${hrs}h ${remMins}m';
  }

  Color _statusBadgeColor(String status) {
    switch (status) {
      case 'pending':
        return const Color(0xFF0EA5E9);
      case 'answered':
      case 'delivered':
      case 'read':
      case 'replied':
        return const Color(0xFF10B981);
      case 'declined':
      case 'missed':
        return const Color(0xFFF59E0B);
      default:
        return const Color(0xFF64748B);
    }
  }

  String _statusLabel(String status, String extraNote) {
    switch (status) {
      case 'pending':
        return 'Scheduled';
      case 'triggered':
        return 'Ringing';
      case 'answered':
        return 'Answered';
      case 'ended':
        return extraNote.isNotEmpty ? 'Ended · $extraNote' : 'Ended';
      case 'declined':
        return extraNote.isNotEmpty ? 'Declined ($extraNote)' : 'Declined';
      case 'missed':
        return 'Missed';
      case 'delivered':
        return 'Delivered';
      case 'read':
        return 'Marked Read';
      case 'replied':
        return extraNote.isNotEmpty ? 'Replied: "$extraNote"' : 'Replied';
      default:
        return status;
    }
  }

  Widget _buildCallAssignmentCard(StationeryTheme theme, CloneScheduledCall call) {
    final dt = DateTime.fromMillisecondsSinceEpoch(call.scheduledAtMs);
    final timeStr = DateFormat('dd MMM · hh:mm:ss a').format(dt);
    final statusCol = _statusBadgeColor(call.status);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: call.isPending ? theme.primary.withValues(alpha: 0.45) : theme.border,
          width: 1.3,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _buildAvatar(
                name: call.callerName,
                dpPath: call.dpPath,
                accentHex: call.accentHex,
                size: 44,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.call_received_rounded, size: 14, color: theme.primary),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            call.callerName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: theme.text,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${call.callerNumber} · ${call.uiStyle.displayName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: theme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: statusCol.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _statusLabel(call.status, call.extraNote),
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: statusCol,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(Icons.access_time_rounded, size: 14, color: theme.textSecondary),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  call.isPending ? '${_formatCountdown(call.scheduledAtMs)} ($timeStr)' : timeStr,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: call.isPending ? theme.primary : theme.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _miniCardButton(
                  theme: theme,
                  icon: Icons.play_arrow_rounded,
                  label: call.isPending ? 'Trigger Now' : 'Call Again',
                  highlight: true,
                  onTap: () => _service.triggerCallNow(
                    call,
                    appIsDark: theme.isDark,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _miniCardButton(
                  theme: theme,
                  icon: Icons.edit_calendar_rounded,
                  label: 'Reschedule',
                  onTap: () => _openFakeCallAssignSheet(editing: call),
                ),
              ),
              const SizedBox(width: 8),
              _miniDeleteButton(theme, () => _deleteCall(call)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMessageAssignmentCard(StationeryTheme theme, CloneScheduledMessage msg) {
    final dt = DateTime.fromMillisecondsSinceEpoch(msg.scheduledAtMs);
    final timeStr = DateFormat('dd MMM · hh:mm:ss a').format(dt);
    final statusCol = _statusBadgeColor(msg.status);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: msg.isPending ? theme.primary.withValues(alpha: 0.45) : theme.border,
          width: 1.3,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _buildAvatar(
                name: msg.senderName,
                dpPath: msg.dpPath,
                accentHex: msg.accentHex,
                size: 44,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.notifications_active_outlined, size: 14, color: theme.primary),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            msg.senderName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: theme.text,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${msg.appLabel} · ${msg.senderNumber}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: theme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: statusCol.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _statusLabel(msg.status, msg.replyText),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: statusCol,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: theme.bg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: theme.border),
            ),
            child: Text(
              msg.messageBody,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: theme.text,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(Icons.access_time_rounded, size: 14, color: theme.textSecondary),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  msg.isPending ? '${_formatCountdown(msg.scheduledAtMs)} ($timeStr)' : timeStr,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: msg.isPending ? theme.primary : theme.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _miniCardButton(
                  theme: theme,
                  icon: Icons.send_rounded,
                  label: msg.isPending ? 'Notify Now' : 'Send Again',
                  highlight: true,
                  onTap: () => _service.triggerMessageNow(
                    msg,
                    appIsDark: theme.isDark,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _miniCardButton(
                  theme: theme,
                  icon: Icons.edit_rounded,
                  label: 'Edit',
                  onTap: () => _openFakeMessageAssignSheet(editing: msg),
                ),
              ),
              const SizedBox(width: 8),
              _miniDeleteButton(theme, () => _deleteMessage(msg)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _miniCardButton({
    required StationeryTheme theme,
    required IconData icon,
    required String label,
    bool highlight = false,
    required VoidCallback onTap,
  }) {
    return BouncyTap(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
        decoration: BoxDecoration(
          color: highlight ? theme.primary.withValues(alpha: 0.14) : theme.bg,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: highlight ? theme.primary.withValues(alpha: 0.4) : theme.border,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 15, color: highlight ? theme.primary : theme.text),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: highlight ? theme.primary : theme.text,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniDeleteButton(StationeryTheme theme, VoidCallback onTap) {
    return BouncyTap(
      onTap: onTap,
      child: Container(
        width: 36,
        height: 34,
        decoration: BoxDecoration(
          color: const Color(0xFFEF4444).withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.3)),
        ),
        child: const Icon(Icons.delete_outline_rounded, size: 17, color: Color(0xFFEF4444)),
      ),
    );
  }

  /// Anchored Bottom Bar with the 2 exact requested options:
  /// 1) Fake Call Assign
  /// 2) Fake Message Assign
  Widget _buildBottomDualOptionsBar(StationeryTheme theme) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Container(
      padding: EdgeInsets.fromLTRB(16, 10, 16, bottomInset > 0 ? bottomInset + 8 : 14),
      decoration: BoxDecoration(
        color: theme.cardBg,
        border: Border(top: BorderSide(color: theme.border, width: 1.2)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: theme.isDark ? 0.35 : 0.06),
            blurRadius: 14,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Tooltip(
              message: 'Fake Call',
              child: BouncyTap(
                key: const ValueKey('clone_fake_call_assign_btn'),
                onTap: () => _openFakeCallAssignSheet(),
                child: Semantics(
                  button: true,
                  label: 'Fake Call',
                  child: Container(
                    height: 54,
                    decoration: BoxDecoration(
                      color: theme.primary,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: const Center(
                      child: Icon(
                        Icons.call_rounded,
                        size: 24,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Tooltip(
              message: 'Fake Message',
              child: BouncyTap(
                key: const ValueKey('clone_fake_message_assign_btn'),
                onTap: () => _openFakeMessageAssignSheet(),
                child: Semantics(
                  button: true,
                  label: 'Fake Message',
                  child: Container(
                    height: 54,
                    decoration: BoxDecoration(
                      color: theme.lavenderCard,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: theme.primary, width: 1.5),
                    ),
                    child: Center(
                      child: Icon(
                        Icons.chat_bubble_rounded,
                        size: 22,
                        color: theme.primary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TimelineItem {
  final CloneScheduledCall? call;
  final CloneScheduledMessage? message;
  const _TimelineItem._({this.call, this.message});
  factory _TimelineItem.call(CloneScheduledCall c) => _TimelineItem._(call: c);
  factory _TimelineItem.message(CloneScheduledMessage m) => _TimelineItem._(message: m);
  bool get isPending => call?.isPending ?? message?.isPending ?? false;
  int get timestampMs => call?.scheduledAtMs ?? message?.scheduledAtMs ?? 0;
}

class _AssignCallOutcome {
  final CloneScheduledCall call;
  final bool triggerImmediately;
  const _AssignCallOutcome(this.call, {this.triggerImmediately = false});
}

class _AssignMessageOutcome {
  final CloneScheduledMessage message;
  final bool triggerImmediately;
  const _AssignMessageOutcome(this.message, {this.triggerImmediately = false});
}

// =============================================================================
// FAKE CALL ASSIGN SHEET
// =============================================================================

class _FakeCallAssignSheet extends StatefulWidget {
  final StationeryTheme theme;
  final CloneService service;
  final List<CloneProfile> profiles;
  final CloneProfile? initialProfile;
  final CloneScheduledCall? editing;
  final List<String> accentSwatches;
  final Future<void> Function(CloneProfile) onNewProfileCreated;

  const _FakeCallAssignSheet({
    required this.theme,
    required this.service,
    required this.profiles,
    required this.initialProfile,
    required this.editing,
    required this.accentSwatches,
    required this.onNewProfileCreated,
  });

  @override
  State<_FakeCallAssignSheet> createState() => _FakeCallAssignSheetState();
}

class _FakeCallAssignSheetState extends State<_FakeCallAssignSheet> {
  late List<CloneProfile> _localProfiles;
  String? _selectedProfileId;

  late final TextEditingController _nameCtrl;
  late final TextEditingController _numberCtrl;
  late final TextEditingController _subtitleCtrl;

  late String _dpPath;
  late String _bgPath;
  late CloneCallUiStyle _uiStyle;
  late CloneCallDeliveryMode _deliveryMode;
  late String _themeMode;
  late String _ringtoneKey;
  late String _ringtoneTitle;
  late String _customRingtonePath;
  late String _accentHex;
  bool _sound = true;
  bool _vibrate = true;

  // Schedule timing
  late DateTime _targetDateTime;
  int? _selectedPresetSeconds; // 0 = Now

  @override
  void initState() {
    super.initState();
    _localProfiles = List<CloneProfile>.from(widget.profiles);
    final ed = widget.editing;
    final prof = widget.initialProfile;

    _selectedProfileId = ed?.profileId ?? prof?.id;
    _nameCtrl = TextEditingController(text: ed?.callerName ?? prof?.name ?? 'Unknown Caller');
    _numberCtrl = TextEditingController(text: ed?.callerNumber ?? prof?.phoneNumber ?? '+91 98765 43210');
    _subtitleCtrl = TextEditingController(text: ed?.callerSubtitle ?? prof?.subtitle ?? 'Mobile');

    _dpPath = ed?.dpPath ?? prof?.dpPath ?? '';
    _bgPath = ed?.bgPath ?? prof?.bgPath ?? '';
    _uiStyle = ed?.uiStyle ?? prof?.preferredUi ?? CloneCallUiStyle.google;
    _deliveryMode = ed?.deliveryMode ?? CloneCallDeliveryMode.smart;
    _themeMode = normalizeCloneThemeMode(ed?.themeMode ?? prof?.themeMode);
    _ringtoneKey = ed?.ringtoneKey ?? prof?.ringtoneKey ?? 'system_ringtone';
    _ringtoneTitle = ed?.ringtoneTitle ?? prof?.ringtoneTitle ?? 'Phone Ringtone';
    _customRingtonePath = ed?.customRingtonePath ?? prof?.customRingtonePath ?? '';
    _accentHex = ed?.accentHex ?? prof?.accentHex ?? widget.accentSwatches.first;
    _sound = ed?.sound ?? true;
    _vibrate = ed?.vibrate ?? true;

    if (ed != null && ed.scheduledAtMs > DateTime.now().millisecondsSinceEpoch) {
      _targetDateTime = DateTime.fromMillisecondsSinceEpoch(ed.scheduledAtMs);
      _selectedPresetSeconds = null;
    } else {
      _selectedPresetSeconds = 10;
      _targetDateTime = DateTime.now().add(const Duration(seconds: 10));
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _numberCtrl.dispose();
    _subtitleCtrl.dispose();
    super.dispose();
  }

  void _applyProfile(CloneProfile p) {
    setState(() {
      _selectedProfileId = p.id;
      _nameCtrl.text = p.name;
      _numberCtrl.text = p.phoneNumber;
      _subtitleCtrl.text = p.subtitle;
      _dpPath = p.dpPath;
      _bgPath = p.bgPath;
      _uiStyle = p.preferredUi;
      _themeMode = normalizeCloneThemeMode(p.themeMode);
      _ringtoneKey = p.ringtoneKey;
      _ringtoneTitle = p.ringtoneTitle;
      _customRingtonePath = p.customRingtonePath;
      _accentHex = p.accentHex;
    });
  }

  Future<void> _pickAndCropDp() async {
    final path = await widget.service.pickImage(kind: 'dp');
    if (path == null || !mounted) return;
    final cropped = await CloneImageCropperSheet.show(
      context,
      imagePath: path,
      theme: widget.theme,
      isCircular: true,
      initialRatioKey: '1:1',
    );
    if (cropped != null && mounted) {
      setState(() => _dpPath = cropped);
    }
  }

  Future<void> _recropExistingDp() async {
    if (_dpPath.isEmpty) return;
    final cropped = await CloneImageCropperSheet.show(
      context,
      imagePath: _dpPath,
      theme: widget.theme,
      isCircular: true,
      initialRatioKey: '1:1',
    );
    if (cropped != null && mounted) {
      setState(() => _dpPath = cropped);
    }
  }

  Future<void> _pickAndCropBg() async {
    final path = await widget.service.pickImage(kind: 'bg');
    if (path == null || !mounted) return;
    final cropped = await CloneImageCropperSheet.show(
      context,
      imagePath: path,
      theme: widget.theme,
      isCircular: false,
      initialRatioKey: '9:16',
    );
    if (cropped != null && mounted) {
      setState(() => _bgPath = cropped);
    }
  }

  Future<void> _recropExistingBg() async {
    if (_bgPath.isEmpty) return;
    final cropped = await CloneImageCropperSheet.show(
      context,
      imagePath: _bgPath,
      theme: widget.theme,
      isCircular: false,
      initialRatioKey: '9:16',
    );
    if (cropped != null && mounted) {
      setState(() => _bgPath = cropped);
    }
  }

  Future<void> _saveCurrentAsNewProfile() async {
    final p = CloneProfile(
      id: 'prof_${DateTime.now().millisecondsSinceEpoch}',
      name: _nameCtrl.text.trim().isEmpty ? 'Fake Caller' : _nameCtrl.text.trim(),
      phoneNumber: _numberCtrl.text.trim().isEmpty ? '+91 98765 43210' : _numberCtrl.text.trim(),
      subtitle: _subtitleCtrl.text.trim().isEmpty ? 'Mobile' : _subtitleCtrl.text.trim(),
      dpPath: _dpPath,
      bgPath: _bgPath,
      preferredUi: _uiStyle,
      themeMode: _themeMode,
      ringtoneKey: _ringtoneKey,
      ringtoneTitle: _ringtoneTitle,
      customRingtonePath: _customRingtonePath,
      accentHex: _accentHex,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    await widget.onNewProfileCreated(p);
    if (mounted) {
      setState(() {
        _localProfiles.insert(0, p);
        _selectedProfileId = p.id;
      });
    }
  }

  Future<void> _pickExactDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _targetDateTime.isBefore(now) ? now : _targetDateTime,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _selectedPresetSeconds = null;
      _targetDateTime = DateTime(
        picked.year,
        picked.month,
        picked.day,
        _targetDateTime.hour,
        _targetDateTime.minute,
        0,
      );
    });
  }

  Future<void> _pickExactTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_targetDateTime),
    );
    if (picked == null || !mounted) return;
    var candidate = DateTime(
      _targetDateTime.year,
      _targetDateTime.month,
      _targetDateTime.day,
      picked.hour,
      picked.minute,
      0,
    );
    final now = DateTime.now();
    if (!candidate.isAfter(now)) {
      candidate = candidate.add(const Duration(days: 1));
    }
    setState(() {
      _selectedPresetSeconds = null;
      _targetDateTime = candidate;
    });
  }

  CloneScheduledCall _buildCall({bool forceNow = false}) {
    final now = DateTime.now();
    final targetMs = forceNow
        ? now.millisecondsSinceEpoch
        : (_selectedPresetSeconds != null
            ? now.add(Duration(seconds: _selectedPresetSeconds!)).millisecondsSinceEpoch
            : _targetDateTime.millisecondsSinceEpoch);

    return CloneScheduledCall(
      id: widget.editing?.id ?? 'call_${now.millisecondsSinceEpoch}',
      profileId: _selectedProfileId ?? '',
      callerName: _nameCtrl.text.trim().isEmpty ? 'Unknown Caller' : _nameCtrl.text.trim(),
      callerNumber: _numberCtrl.text.trim().isEmpty ? '+91 98765 43210' : _numberCtrl.text.trim(),
      callerSubtitle: _subtitleCtrl.text.trim().isEmpty ? 'Mobile' : _subtitleCtrl.text.trim(),
      dpPath: _dpPath,
      bgPath: _bgPath,
      uiStyle: _uiStyle,
      deliveryMode: _deliveryMode,
      themeMode: _themeMode,
      ringtoneKey: _ringtoneKey,
      ringtoneTitle: _ringtoneTitle,
      customRingtonePath: _customRingtonePath,
      sound: _sound,
      vibrate: _vibrate,
      accentHex: _accentHex,
      scheduledAtMs: targetMs,
      status: forceNow ? 'triggered' : 'pending',
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final hasDp = _dpPath.isNotEmpty && File(_dpPath).existsSync();
    final hasBg = _bgPath.isNotEmpty && File(_bgPath).existsSync();

    final presets = <MapEntry<String, int>>[
      const MapEntry('Now', 0),
      const MapEntry('5s', 5),
      const MapEntry('10s', 10),
      const MapEntry('30s', 30),
      const MapEntry('1m', 60),
      const MapEntry('5m', 300),
      const MapEntry('15m', 900),
      const MapEntry('30m', 1800),
    ];

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height - MediaQuery.paddingOf(context).top - 24,
      ),
      padding: EdgeInsets.only(bottom: bottomInset + MediaQuery.paddingOf(context).bottom),
      decoration: BoxDecoration(
        color: theme.bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(color: theme.border, width: 1.3),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 4.5,
                    decoration: BoxDecoration(color: theme.border, borderRadius: BorderRadius.circular(4)),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(Icons.call_rounded, color: theme.primary, size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Fake Call',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: theme.text,
                        ),
                      ),
                    ),
                    BouncyTap(
                      key: const ValueKey('clone_live_call_btn'),
                      onTap: () {
                        SoundService().playClick();
                        widget.service.triggerCallNow(
                          _buildCall(forceNow: true),
                          isPreview: true,
                          appIsDark: theme.isDark,
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: theme.primary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: theme.primary.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.play_circle_fill_rounded,
                              size: 16,
                              color: theme.primary,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              'Live Call',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12,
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
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [

            if (_localProfiles.isNotEmpty) ...[
              const SizedBox(height: 8),
              _fieldLabel(theme, 'Contacts'),
              SizedBox(
                height: 44,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _localProfiles.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, idx) {
                    final p = _localProfiles[idx];
                    final active = p.id == _selectedProfileId;
                    return GestureDetector(
                      onTap: () => _applyProfile(p),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: active ? theme.primary : theme.cardBg,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: active ? theme.primary : theme.border),
                        ),
                        child: Center(
                          child: Text(
                            p.name,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: active ? Colors.white : theme.text,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
            const SizedBox(height: 12),

            Row(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    GestureDetector(
                      key: const ValueKey('clone_call_dp_pick_btn'),
                      onTap: _pickAndCropDp,
                      child: Container(
                        width: 62,
                        height: 62,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: theme.primary.withValues(alpha: 0.14),
                          border: Border.all(color: theme.primary, width: 1.6),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: hasDp
                            ? Image.file(File(_dpPath), fit: BoxFit.cover)
                            : Icon(Icons.add_a_photo_rounded, color: theme.primary, size: 22),
                      ),
                    ),
                    if (hasDp)
                      Positioned(
                        right: -2,
                        bottom: -2,
                        child: GestureDetector(
                          key: const ValueKey('clone_call_dp_crop_btn'),
                          onTap: _recropExistingDp,
                          child: Container(
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              color: theme.primary,
                              shape: BoxShape.circle,
                              border: Border.all(color: theme.bg, width: 1.5),
                            ),
                            child: const Icon(
                              Icons.crop_rounded,
                              size: 13,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    children: [
                      TextField(
                        controller: _nameCtrl,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: theme.text,
                        ),
                        decoration: _inputDec(theme, 'Caller Name'),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _numberCtrl,
                        keyboardType: TextInputType.phone,
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: theme.text,
                        ),
                        decoration: _inputDec(theme, 'Phone Number'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            Row(
              children: [
                Expanded(
                  child: BouncyTap(
                    key: const ValueKey('clone_call_bg_pick_btn'),
                    onTap: _pickAndCropBg,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: theme.cardBg,
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(color: hasBg ? const Color(0xFF10B981) : theme.border),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.wallpaper_rounded,
                            size: 17,
                            color: hasBg ? const Color(0xFF10B981) : theme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              hasBg ? 'Wallpaper' : 'Add Wallpaper',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: theme.text,
                              ),
                            ),
                          ),
                          if (hasBg) ...[
                            GestureDetector(
                              key: const ValueKey('clone_call_bg_crop_btn'),
                              onTap: _recropExistingBg,
                              child: Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: Icon(
                                  Icons.crop_rounded,
                                  size: 17,
                                  color: theme.primary,
                                ),
                              ),
                            ),
                            GestureDetector(
                              onTap: () => setState(() => _bgPath = ''),
                              child: const Icon(
                                Icons.close_rounded,
                                size: 17,
                                color: Color(0xFFEF4444),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: _saveCurrentAsNewProfile,
                  child: Text(
                    '+ Save',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: theme.primary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            _fieldLabel(theme, 'Dialer Style'),
            _CallUiSelectorGrid(
              theme: theme,
              selected: _uiStyle,
              onSelect: (style) => setState(() => _uiStyle = style),
            ),
            const SizedBox(height: 14),

            _fieldLabel(theme, 'Theme'),
            _CloneThemeSelector(
              theme: theme,
              selected: _themeMode,
              onSelect: (mode) => setState(() => _themeMode = mode),
            ),
            const SizedBox(height: 14),

            _fieldLabel(theme, 'Delivery'),
            Row(
              children: CloneCallDeliveryMode.values.map((m) {
                final active = _deliveryMode == m;
                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      right: m == CloneCallDeliveryMode.values.last ? 0 : 6,
                    ),
                    child: GestureDetector(
                      onTap: () => setState(() => _deliveryMode = m),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
                        decoration: BoxDecoration(
                          color: active ? theme.primary : theme.cardBg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: active ? theme.primary : theme.border),
                        ),
                        child: Text(
                          m.label,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: active ? Colors.white : theme.text,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),

            _fieldLabel(theme, 'Schedule'),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: presets.map((entry) {
                final active = _selectedPresetSeconds == entry.value;
                return GestureDetector(
                  onTap: () {
                    setState(() {
                      _selectedPresetSeconds = entry.value;
                      _targetDateTime = DateTime.now().add(Duration(seconds: entry.value));
                    });
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                    decoration: BoxDecoration(
                      color: active ? theme.primary : theme.cardBg,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: active ? theme.primary : theme.border),
                    ),
                    child: Text(
                      entry.key,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: active ? Colors.white : theme.text,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: BouncyTap(
                    onTap: _pickExactDate,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                      decoration: BoxDecoration(
                        color: theme.cardBg,
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(color: theme.border),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.calendar_today_rounded, size: 16, color: theme.primary),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              DateFormat('dd MMM yyyy').format(_targetDateTime),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: theme.text,
                              ),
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
                    onTap: _pickExactTime,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                      decoration: BoxDecoration(
                        color: theme.cardBg,
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(color: theme.border),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.schedule_rounded, size: 16, color: theme.primary),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              DateFormat('hh:mm a').format(_targetDateTime),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: theme.text,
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
            const SizedBox(height: 10),

            Row(
              children: [
                Expanded(
                  child: _inlineSwitchRow(
                    theme: theme,
                    label: 'Ringtone',
                    value: _sound,
                    onChanged: (v) => setState(() => _sound = v),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _inlineSwitchRow(
                    theme: theme,
                    label: 'Vibrate',
                    value: _vibrate,
                    onChanged: (v) => setState(() => _vibrate = v),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
            child: BouncyTap(
              key: const ValueKey('clone_confirm_call_schedule_btn'),
              onTap: () {
                final isNow = _selectedPresetSeconds == 0;
                Navigator.pop(
                  context,
                  _AssignCallOutcome(
                    _buildCall(forceNow: isNow),
                    triggerImmediately: isNow,
                  ),
                );
              },
              child: Container(
                height: 52,
                decoration: BoxDecoration(
                  color: theme.primary,
                  borderRadius: BorderRadius.circular(16),
                ),
                alignment: Alignment.center,
                child: Text(
                  _selectedPresetSeconds == 0 ? 'Call Now' : 'Save & Schedule',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// FAKE MESSAGE ASSIGN SHEET (NOTIFICATION ONLY — NO APP OPEN)
// =============================================================================

class _FakeMessageAssignSheet extends StatefulWidget {
  final StationeryTheme theme;
  final CloneService service;
  final List<CloneProfile> profiles;
  final CloneProfile? initialProfile;
  final CloneScheduledMessage? editing;
  final List<String> accentSwatches;
  final Future<void> Function(CloneProfile) onNewProfileCreated;

  const _FakeMessageAssignSheet({
    required this.theme,
    required this.service,
    required this.profiles,
    required this.initialProfile,
    required this.editing,
    required this.accentSwatches,
    required this.onNewProfileCreated,
  });

  @override
  State<_FakeMessageAssignSheet> createState() => _FakeMessageAssignSheetState();
}

class _FakeMessageAssignSheetState extends State<_FakeMessageAssignSheet> {
  late List<CloneProfile> _localProfiles;
  String? _selectedProfileId;

  late final TextEditingController _nameCtrl;
  late final TextEditingController _numberCtrl;
  late final TextEditingController _msgCtrl;
  late final TextEditingController _appLabelCtrl;

  late String _dpPath;
  late String _accentHex;
  late CloneCallUiStyle _uiStyle;
  late CloneMessageDeliveryMode _deliveryMode;
  late String _themeMode;
  bool _sound = true;
  bool _vibrate = true;

  late DateTime _targetDateTime;
  int? _selectedPresetSeconds;

  static const List<String> _quickMessages = [
    'Hey! Call me back when free.',
    'Where are you? Waiting outside.',
    'Urgent: check this right now.',
    'Outside your building now.',
  ];

  @override
  void initState() {
    super.initState();
    _localProfiles = List<CloneProfile>.from(widget.profiles);
    final ed = widget.editing;
    final prof = widget.initialProfile;

    _selectedProfileId = ed?.profileId ?? prof?.id;
    _nameCtrl = TextEditingController(text: ed?.senderName ?? prof?.name ?? 'Aarav');
    _numberCtrl = TextEditingController(text: ed?.senderNumber ?? prof?.phoneNumber ?? '+91 98765 43210');
    _msgCtrl = TextEditingController(text: ed?.messageBody ?? '');
    _appLabelCtrl = TextEditingController(text: ed?.appLabel ?? 'Messages');

    _dpPath = ed?.dpPath ?? prof?.dpPath ?? '';
    _accentHex = ed?.accentHex ?? prof?.accentHex ?? '#3B82F6';
    _uiStyle = ed?.uiStyle ?? prof?.preferredUi ?? CloneCallUiStyle.google;
    _deliveryMode = ed?.deliveryMode ?? CloneMessageDeliveryMode.smart;
    _themeMode = normalizeCloneThemeMode(ed?.themeMode ?? prof?.themeMode);
    _sound = ed?.sound ?? true;
    _vibrate = ed?.vibrate ?? true;

    if (ed != null && ed.scheduledAtMs > DateTime.now().millisecondsSinceEpoch) {
      _targetDateTime = DateTime.fromMillisecondsSinceEpoch(ed.scheduledAtMs);
      _selectedPresetSeconds = null;
    } else {
      _selectedPresetSeconds = 5;
      _targetDateTime = DateTime.now().add(const Duration(seconds: 5));
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _numberCtrl.dispose();
    _msgCtrl.dispose();
    _appLabelCtrl.dispose();
    super.dispose();
  }

  void _applyProfile(CloneProfile p) {
    setState(() {
      _selectedProfileId = p.id;
      _nameCtrl.text = p.name;
      _numberCtrl.text = p.phoneNumber;
      _dpPath = p.dpPath;
      _accentHex = p.accentHex;
      _uiStyle = p.preferredUi;
      _themeMode = normalizeCloneThemeMode(p.themeMode);
    });
  }

  Future<void> _pickAndCropDp() async {
    final path = await widget.service.pickImage(kind: 'dp');
    if (path == null || !mounted) return;
    final cropped = await CloneImageCropperSheet.show(
      context,
      imagePath: path,
      theme: widget.theme,
      isCircular: true,
      initialRatioKey: '1:1',
    );
    if (cropped != null && mounted) {
      setState(() => _dpPath = cropped);
    }
  }

  Future<void> _recropExistingDp() async {
    if (_dpPath.isEmpty) return;
    final cropped = await CloneImageCropperSheet.show(
      context,
      imagePath: _dpPath,
      theme: widget.theme,
      isCircular: true,
      initialRatioKey: '1:1',
    );
    if (cropped != null && mounted) {
      setState(() => _dpPath = cropped);
    }
  }

  Future<void> _saveCurrentAsNewProfile() async {
    final p = CloneProfile(
      id: 'prof_${DateTime.now().millisecondsSinceEpoch}',
      name: _nameCtrl.text.trim().isEmpty ? 'Fake Contact' : _nameCtrl.text.trim(),
      phoneNumber: _numberCtrl.text.trim().isEmpty ? '+91 98765 43210' : _numberCtrl.text.trim(),
      dpPath: _dpPath,
      preferredUi: _uiStyle,
      themeMode: _themeMode,
      accentHex: _accentHex,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    await widget.onNewProfileCreated(p);
    if (mounted) {
      setState(() {
        _localProfiles.insert(0, p);
        _selectedProfileId = p.id;
      });
    }
  }

  Future<void> _pickExactDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _targetDateTime.isBefore(now) ? now : _targetDateTime,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _selectedPresetSeconds = null;
      _targetDateTime = DateTime(
        picked.year,
        picked.month,
        picked.day,
        _targetDateTime.hour,
        _targetDateTime.minute,
        0,
      );
    });
  }

  Future<void> _pickExactTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_targetDateTime),
    );
    if (picked == null || !mounted) return;
    var candidate = DateTime(
      _targetDateTime.year,
      _targetDateTime.month,
      _targetDateTime.day,
      picked.hour,
      picked.minute,
      0,
    );
    if (!candidate.isAfter(DateTime.now())) {
      candidate = candidate.add(const Duration(days: 1));
    }
    setState(() {
      _selectedPresetSeconds = null;
      _targetDateTime = candidate;
    });
  }

  CloneScheduledMessage _buildMessage({required bool forceNow}) {
    final now = DateTime.now();
    final targetMs = forceNow
        ? now.millisecondsSinceEpoch
        : (_selectedPresetSeconds != null
            ? now.add(Duration(seconds: _selectedPresetSeconds!)).millisecondsSinceEpoch
            : _targetDateTime.millisecondsSinceEpoch);

    return CloneScheduledMessage(
      id: widget.editing?.id ?? 'msg_${now.millisecondsSinceEpoch}',
      profileId: _selectedProfileId ?? '',
      senderName: _nameCtrl.text.trim().isEmpty ? 'Unknown' : _nameCtrl.text.trim(),
      senderNumber: _numberCtrl.text.trim().isEmpty ? '+91 98765 43210' : _numberCtrl.text.trim(),
      dpPath: _dpPath,
      messageBody: _msgCtrl.text.trim().isEmpty
          ? 'Hey, call me back when free!'
          : _msgCtrl.text.trim(),
      appLabel: _appLabelCtrl.text.trim().isEmpty ? 'Messages' : _appLabelCtrl.text.trim(),
      uiStyle: _uiStyle,
      deliveryMode: _deliveryMode,
      themeMode: _themeMode,
      sound: _sound,
      vibrate: _vibrate,
      accentHex: _accentHex,
      scheduledAtMs: targetMs,
      status: forceNow ? 'delivered' : 'pending',
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final hasDp = _dpPath.isNotEmpty && File(_dpPath).existsSync();

    final presets = <MapEntry<String, int>>[
      const MapEntry('Now', 0),
      const MapEntry('5s', 5),
      const MapEntry('10s', 10),
      const MapEntry('30s', 30),
      const MapEntry('1m', 60),
      const MapEntry('5m', 300),
      const MapEntry('15m', 900),
    ];

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height - MediaQuery.paddingOf(context).top - 24,
      ),
      padding: EdgeInsets.only(bottom: bottomInset + MediaQuery.paddingOf(context).bottom),
      decoration: BoxDecoration(
        color: theme.bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(color: theme.border, width: 1.3),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 4.5,
                    decoration: BoxDecoration(color: theme.border, borderRadius: BorderRadius.circular(4)),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(Icons.chat_bubble_rounded, color: theme.primary, size: 21),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Fake Message',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: theme.text,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _saveCurrentAsNewProfile,
                      child: Text(
                        '+ Save',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: theme.primary,
                        ),
                      ),
                    ),
                    BouncyTap(
                      key: const ValueKey('clone_live_message_btn'),
                      onTap: () {
                        SoundService().playClick();
                        widget.service.triggerMessageNow(
                          _buildMessage(forceNow: true),
                          isPreview: true,
                          appIsDark: theme.isDark,
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: theme.primary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: theme.primary.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.play_circle_fill_rounded,
                              size: 16,
                              color: theme.primary,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              'Live Message',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12,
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
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [

            if (_localProfiles.isNotEmpty) ...[
              const SizedBox(height: 6),
              _fieldLabel(theme, 'Contacts'),
              SizedBox(
                height: 42,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _localProfiles.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, idx) {
                    final p = _localProfiles[idx];
                    final active = p.id == _selectedProfileId;
                    return GestureDetector(
                      onTap: () => _applyProfile(p),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: active ? theme.primary : theme.cardBg,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: active ? theme.primary : theme.border),
                        ),
                        child: Center(
                          child: Text(
                            p.name,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: active ? Colors.white : theme.text,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
            const SizedBox(height: 12),

            Row(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    GestureDetector(
                      key: const ValueKey('clone_msg_dp_pick_btn'),
                      onTap: _pickAndCropDp,
                      child: Container(
                        width: 60,
                        height: 60,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: theme.primary.withValues(alpha: 0.14),
                          border: Border.all(color: theme.primary, width: 1.6),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: hasDp
                            ? Image.file(File(_dpPath), fit: BoxFit.cover)
                            : Icon(Icons.add_a_photo_rounded, color: theme.primary, size: 22),
                      ),
                    ),
                    if (hasDp)
                      Positioned(
                        right: -2,
                        bottom: -2,
                        child: GestureDetector(
                          key: const ValueKey('clone_msg_dp_crop_btn'),
                          onTap: _recropExistingDp,
                          child: Container(
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              color: theme.primary,
                              shape: BoxShape.circle,
                              border: Border.all(color: theme.bg, width: 1.5),
                            ),
                            child: const Icon(
                              Icons.crop_rounded,
                              size: 13,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    children: [
                      TextField(
                        controller: _nameCtrl,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: theme.text,
                        ),
                        decoration: _inputDec(theme, 'Sender Name'),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _numberCtrl,
                        keyboardType: TextInputType.phone,
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: theme.text,
                        ),
                        decoration: _inputDec(theme, 'Phone Number'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            _fieldLabel(theme, 'Message'),
            TextField(
              controller: _msgCtrl,
              maxLines: 3,
              minLines: 2,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: theme.text,
              ),
              decoration: _inputDec(theme, 'Message text...'),
            ),
            const SizedBox(height: 8),

            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _quickMessages.map((q) {
                return GestureDetector(
                  onTap: () => setState(() => _msgCtrl.text = q),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: theme.cardBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: theme.border),
                    ),
                    child: Text(
                      q,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: theme.textSecondary,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),

            _fieldLabel(theme, 'App Label'),
            TextField(
              controller: _appLabelCtrl,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: theme.text,
              ),
              decoration: _inputDec(theme, 'Messages'),
            ),
            const SizedBox(height: 14),

            _fieldLabel(theme, 'Message UI'),
            _CallUiSelectorGrid(
              theme: theme,
              selected: _uiStyle,
              onSelect: (style) => setState(() => _uiStyle = style),
            ),
            const SizedBox(height: 14),

            _fieldLabel(theme, 'Theme'),
            _CloneThemeSelector(
              theme: theme,
              selected: _themeMode,
              onSelect: (mode) => setState(() => _themeMode = mode),
            ),
            const SizedBox(height: 14),

            _fieldLabel(theme, 'Delivery'),
            Row(
              children: CloneMessageDeliveryMode.values.map((m) {
                final active = _deliveryMode == m;
                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      right: m == CloneMessageDeliveryMode.values.last ? 0 : 6,
                    ),
                    child: GestureDetector(
                      onTap: () => setState(() => _deliveryMode = m),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
                        decoration: BoxDecoration(
                          color: active ? theme.primary : theme.cardBg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: active ? theme.primary : theme.border,
                          ),
                        ),
                        child: Text(
                          m.label,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: active ? Colors.white : theme.text,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),

            _fieldLabel(theme, 'Schedule'),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: presets.map((entry) {
                final active = _selectedPresetSeconds == entry.value;
                return GestureDetector(
                  onTap: () {
                    setState(() {
                      _selectedPresetSeconds = entry.value;
                      _targetDateTime = DateTime.now().add(Duration(seconds: entry.value));
                    });
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                    decoration: BoxDecoration(
                      color: active ? theme.primary : theme.cardBg,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: active ? theme.primary : theme.border),
                    ),
                    child: Text(
                      entry.key,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: active ? Colors.white : theme.text,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: BouncyTap(
                    onTap: _pickExactDate,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: theme.cardBg,
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(color: theme.border),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.calendar_today_rounded, size: 15, color: theme.primary),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              DateFormat('dd MMM yyyy').format(_targetDateTime),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: theme.text,
                              ),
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
                    onTap: _pickExactTime,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: theme.cardBg,
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(color: theme.border),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.schedule_rounded, size: 15, color: theme.primary),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              DateFormat('hh:mm a').format(_targetDateTime),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: theme.text,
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
            const SizedBox(height: 10),

            Row(
              children: [
                Expanded(
                  child: _inlineSwitchRow(
                    theme: theme,
                    label: 'Sound',
                    value: _sound,
                    onChanged: (v) => setState(() => _sound = v),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _inlineSwitchRow(
                    theme: theme,
                    label: 'Vibrate',
                    value: _vibrate,
                    onChanged: (v) => setState(() => _vibrate = v),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
            child: BouncyTap(
              key: const ValueKey('clone_confirm_msg_schedule_btn'),
              onTap: () {
                final isNow = _selectedPresetSeconds == 0;
                Navigator.pop(
                  context,
                  _AssignMessageOutcome(
                    _buildMessage(forceNow: isNow),
                    triggerImmediately: isNow,
                  ),
                );
              },
              child: Container(
                height: 52,
                decoration: BoxDecoration(
                  color: theme.primary,
                  borderRadius: BorderRadius.circular(16),
                ),
                alignment: Alignment.center,
                child: Text(
                  _selectedPresetSeconds == 0 ? 'Send Now' : 'Save & Schedule',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// SHARED WIDGETS
// =============================================================================

class _CallUiSelectorGrid extends StatelessWidget {
  final StationeryTheme theme;
  final CloneCallUiStyle selected;
  final ValueChanged<CloneCallUiStyle> onSelect;

  const _CallUiSelectorGrid({
    required this.theme,
    required this.selected,
    required this.onSelect,
  });

  IconData _iconFor(CloneCallUiStyle style) {
    switch (style) {
      case CloneCallUiStyle.google:
        return Icons.dialpad_rounded;
      case CloneCallUiStyle.apple:
        return Icons.phone_iphone_rounded;
      case CloneCallUiStyle.samsung:
        return Icons.smartphone_rounded;
      case CloneCallUiStyle.tooler:
        return Icons.edit_note_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: 3.1,
      children: CloneCallUiStyle.values.map((style) {
        final active = selected == style;
        return GestureDetector(
          key: ValueKey('clone_ui_style_${style.key}'),
          onTap: () => onSelect(style),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: active ? theme.primary.withValues(alpha: 0.14) : theme.cardBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: active ? theme.primary : theme.border,
                width: active ? 1.7 : 1.1,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  _iconFor(style),
                  size: 16,
                  color: active ? theme.primary : theme.textSecondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    style.shortLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: active ? theme.primary : theme.text,
                    ),
                  ),
                ),
                if (active)
                  Icon(Icons.check_circle_rounded, size: 15, color: theme.primary),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}

class _CloneThemeSelector extends StatelessWidget {
  final StationeryTheme theme;
  final String selected;
  final ValueChanged<String> onSelect;

  const _CloneThemeSelector({
    required this.theme,
    required this.selected,
    required this.onSelect,
  });

  IconData _iconFor(CloneThemePreference pref) {
    switch (pref) {
      case CloneThemePreference.auto:
        return Icons.brightness_auto_rounded;
      case CloneThemePreference.light:
        return Icons.light_mode_rounded;
      case CloneThemePreference.dark:
        return Icons.dark_mode_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final normalized = normalizeCloneThemeMode(selected);
    return Row(
      children: CloneThemePreference.values.map((pref) {
        final active = normalized == pref.key;
        return Expanded(
          child: Padding(
            padding: EdgeInsets.only(
              right: pref == CloneThemePreference.values.last ? 0 : 6,
            ),
            child: GestureDetector(
              key: ValueKey('clone_theme_${pref.key}'),
              onTap: () {
                SoundService().playClick();
                onSelect(pref.key);
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
                decoration: BoxDecoration(
                  color: active ? theme.primary : theme.cardBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: active ? theme.primary : theme.border,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      _iconFor(pref),
                      size: 14,
                      color: active ? Colors.white : theme.textSecondary,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        pref.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: active ? Colors.white : theme.text,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

class _CloneBackendReadinessCard extends StatefulWidget {
  final CloneReadinessStatus status;
  final AlertPermissionStatus? legacyPerms;
  final CloneService service;
  final StationeryTheme theme;
  final VoidCallback onRefresh;

  const _CloneBackendReadinessCard({
    required this.status,
    required this.legacyPerms,
    required this.service,
    required this.theme,
    required this.onRefresh,
  });

  @override
  State<_CloneBackendReadinessCard> createState() =>
      _CloneBackendReadinessCardState();
}

class _CloneBackendReadinessCardState
    extends State<_CloneBackendReadinessCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.status;
    final theme = widget.theme;
    final missingCount = [
      s.canDrawOverlays,
      s.hasUsageAccess,
      s.canScheduleExactAlarms,
      s.canUseFullScreenIntent,
      s.notificationsEnabled,
      s.batteryOptimizationIgnored,
    ].where((ok) => !ok).length;

    const warnCol = Color(0xFFF59E0B);
    const okCol = Color(0xFF10B981);

    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: warnCol.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: warnCol.withValues(alpha: 0.45), width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: warnCol.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.shield_outlined, size: 19, color: warnCol),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Permissions ($missingCount missing)',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: theme.text,
                    ),
                  ),
                ),
                Icon(
                  _expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                  color: theme.text,
                ),
              ],
            ),
          ),
          if (_expanded) ...[
            const SizedBox(height: 10),
            _readinessRow(
              theme: theme,
              ok: s.canDrawOverlays,
              title: 'Display Over Other Apps',
              actionLabel: 'Enable',
              okColor: okCol,
              warnColor: warnCol,
              onTap: () async {
                await NativeAlertService().requestOverlayPermission();
                widget.onRefresh();
              },
            ),
            const SizedBox(height: 6),
            _readinessRow(
              theme: theme,
              ok: s.hasUsageAccess,
              title: 'Usage Access',
              actionLabel: 'Grant',
              okColor: okCol,
              warnColor: warnCol,
              onTap: () async {
                await widget.service.requestUsageAccess();
                widget.onRefresh();
              },
            ),
            const SizedBox(height: 6),
            _readinessRow(
              theme: theme,
              ok: s.batteryOptimizationIgnored,
              title: 'Unrestricted Battery',
              actionLabel: 'Allow',
              okColor: okCol,
              warnColor: warnCol,
              onTap: () async {
                await widget.service.requestBatteryOptimization();
                widget.onRefresh();
              },
            ),
            if (!s.canScheduleExactAlarms) ...[
              const SizedBox(height: 6),
              _readinessRow(
                theme: theme,
                ok: false,
                title: 'Exact Alarms',
                actionLabel: 'Enable',
                okColor: okCol,
                warnColor: warnCol,
                onTap: () async {
                  await NativeAlertService().requestExactAlarmPermission();
                  widget.onRefresh();
                },
              ),
            ],
            if (!s.canUseFullScreenIntent) ...[
              const SizedBox(height: 6),
              _readinessRow(
                theme: theme,
                ok: false,
                title: 'Full Screen Intent',
                actionLabel: 'Enable',
                okColor: okCol,
                warnColor: warnCol,
                onTap: () async {
                  await NativeAlertService().requestFullScreenIntentPermission();
                  widget.onRefresh();
                },
              ),
            ],
            if (widget.legacyPerms != null && !s.notificationsEnabled) ...[
              const SizedBox(height: 6),
              _readinessRow(
                theme: theme,
                ok: false,
                title: 'Notifications',
                actionLabel: 'Allow',
                okColor: okCol,
                warnColor: warnCol,
                onTap: () async {
                  await NativeAlertService().openAppInfoSettings();
                  widget.onRefresh();
                },
              ),
            ],
            if (s.isRestrictedOverlayLikely &&
                (!s.canDrawOverlays ||
                    !s.hasUsageAccess ||
                    !s.canUseFullScreenIntent)) ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  key: const ValueKey('clone_restricted_settings_btn'),
                  onPressed: () async {
                    await NativeAlertService().openAppInfoSettings();
                    widget.onRefresh();
                  },
                  child: Text(
                    'App Info -> Allow Restricted Settings',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: warnCol,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _readinessRow({
    required StationeryTheme theme,
    required bool ok,
    required String title,
    required String actionLabel,
    required Color okColor,
    required Color warnColor,
    required VoidCallback onTap,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.border),
      ),
      child: Row(
        children: [
          Icon(
            ok ? Icons.check_circle_rounded : Icons.error_outline_rounded,
            size: 17,
            color: ok ? okColor : warnColor,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: theme.text,
              ),
            ),
          ),
          if (!ok)
            TextButton(
              onPressed: onTap,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                actionLabel,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: warnColor,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

Widget _inlineSwitchRow({
  required StationeryTheme theme,
  required String label,
  required bool value,
  required ValueChanged<bool> onChanged,
}) {
  return GestureDetector(
    onTap: () => onChanged(!value),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: theme.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: theme.text,
              ),
            ),
          ),
          Switch.adaptive(
            value: value,
            activeTrackColor: theme.primary,
            onChanged: onChanged,
          ),
        ],
      ),
    ),
  );
}

Widget _fieldLabel(StationeryTheme theme, String text) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      text,
      style: GoogleFonts.plusJakartaSans(
        fontSize: 12,
        fontWeight: FontWeight.w800,
        color: theme.textSecondary,
      ),
    ),
  );
}

InputDecoration _inputDec(StationeryTheme theme, String hint) {
  return InputDecoration(
    hintText: hint,
    hintStyle: GoogleFonts.plusJakartaSans(
      fontSize: 13,
      color: theme.textSecondary.withValues(alpha: 0.65),
    ),
    filled: true,
    fillColor: theme.cardBg,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(13),
      borderSide: BorderSide(color: theme.border),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(13),
      borderSide: BorderSide(color: theme.border),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(13),
      borderSide: BorderSide(color: theme.primary, width: 1.6),
    ),
  );
}
