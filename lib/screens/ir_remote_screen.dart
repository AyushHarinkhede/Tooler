import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../data/ir_remote_catalog.dart';
import '../models/ir_remote_models.dart';
import '../services/ir_remote_service.dart';
import '../services/sound_service.dart';
import '../theme/stationery_theme.dart';
import '../widgets_3d/bouncy_tap.dart';

enum _IrScreenPhase {
  scanning,
  noIrWarning,
  ready,
}

/// ---------------------------------------------------------------------------
/// TOOLER IR REMOTE & UNIVERSAL HOME DEVICE CONTROLLER
/// ---------------------------------------------------------------------------
/// 1. First scans & syncs device IR hardware (Built-in IR Blaster or USB OTG IR).
/// 2. If found -> opens the Device & Brand options directly.
/// 3. If not found -> shows a simple clean warning + OTG IR Dongle scan/connect
///    + a "Continue" button so users can still inspect or use API/OTG mode.
/// 4. Simple, ergonomic Remote UI supporting every major home device & brand.
/// ---------------------------------------------------------------------------
class IrRemoteScreen extends StatefulWidget {
  final StationeryTheme theme;
  final IrRemoteService? service;

  const IrRemoteScreen({
    super.key,
    required this.theme,
    this.service,
  });

  @override
  State<IrRemoteScreen> createState() => _IrRemoteScreenState();
}

class _IrRemoteScreenState extends State<IrRemoteScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final IrRemoteService _service;

  late final AnimationController _ledPulseCtrl;
  late final AnimationController _scanCtrl;

  _IrScreenPhase _phase = _IrScreenPhase.scanning;
  bool _showingRemotePad = false;

  IrHardwareStatus _hwStatus = const IrHardwareStatus();
  bool _isSyncingHw = true;
  bool _isConnectingOtg = false;

  IrBackendConfig _backendConfig = const IrBackendConfig();
  List<SavedIrRemote> _savedRemotes = [];

  // Active device browsing & remote controller state
  IrDeviceCategory _selectedCategory = IrDeviceCategory.tv;
  late IrRemoteProfile _activeProfile;
  SavedIrRemote? _activeSavedRemote;
  IrAcState _acState = const IrAcState();
  bool _showNumpad = false;
  bool _showExtraKeys = false;

  // Last transmitted telemetry
  IrTransmitResult? _lastTxResult;
  bool _isBlasting = false;

  // Brand search & Cloud IRDB / Flipper-IRDB state
  final TextEditingController _brandSearchCtrl = TextEditingController();
  String _brandSearch = '';
  bool _isSyncingCloud = false;
  String? _cloudStatusBanner;
  List<IrCloudEntry> _cloudMatches = [];
  bool _loadingCloudProfile = false;

  StreamSubscription<Map<String, dynamic>>? _hwEventSub;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? IrRemoteService();
    WidgetsBinding.instance.addObserver(this);

    _ledPulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 480),
    );
    _scanCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();

    _activeProfile = IrRemoteCatalog.allProfiles.first;
    _brandSearchCtrl.addListener(() {
      setState(() {
        _brandSearch = _brandSearchCtrl.text.trim();
        _refreshCloudMatchesLocal();
      });
    });

    _hwEventSub = _service.hardwareEvents.listen((ev) {
      if (!mounted) return;
      final kind = ev['event']?.toString() ?? '';
      if (kind == 'tx_complete') {
        _ledPulseCtrl.forward(from: 0.0);
      } else if (kind == 'otg_changed') {
        _syncHardware(openOnSuccess: true);
      }
    });

    _bootstrap();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hwEventSub?.cancel();
    _brandSearchCtrl.dispose();
    _ledPulseCtrl.dispose();
    _scanCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _phase != _IrScreenPhase.scanning) {
      _syncHardware(openOnSuccess: _phase == _IrScreenPhase.noIrWarning);
    }
  }

  Future<void> _bootstrap() async {
    final configFuture = _service.loadBackendConfig();
    final savedFuture = _service.loadSavedRemotes();
    final hwFuture = _service.syncHardware();

    final config = await configFuture;
    final saved = await savedFuture;
    final hw = await hwFuture;

    if (!mounted) return;
    _scanCtrl.stop();

    final bool hasHardware = hw.hasIrEmitter && hw.synced;
    setState(() {
      _backendConfig = config;
      _savedRemotes = saved;
      _hwStatus = hw;
      _isSyncingHw = false;
      _phase = hasHardware ? _IrScreenPhase.ready : _IrScreenPhase.noIrWarning;
      if (saved.isNotEmpty) {
        _activeSavedRemote = saved.first;
        _activeProfile = saved.first.profile;
        _acState = saved.first.acState;
        _selectedCategory = saved.first.profile.category;
      }
    });
  }

  Future<void> _syncHardware({bool openOnSuccess = false}) async {
    SoundService().playClick();
    _scanCtrl.repeat();
    setState(() => _isSyncingHw = true);

    final hw = await _service.syncHardware();
    if (!mounted) return;
    _scanCtrl.stop();

    final bool hasHardware = hw.hasIrEmitter && hw.synced;
    setState(() {
      _hwStatus = hw;
      _isSyncingHw = false;
      if (hasHardware && (openOnSuccess || _phase != _IrScreenPhase.ready)) {
        _phase = _IrScreenPhase.ready;
      }
    });
  }

  Future<void> _connectOtgDongle(IrOtgDevice device) async {
    SoundService().playClick();
    setState(() => _isConnectingOtg = true);

    final perm = await _service.requestOtgPermission(device.deviceName);
    final hw = await _service.selectOtgDevice(
      perm.granted ? perm.deviceName : null,
    );

    if (!mounted) return;
    setState(() {
      _isConnectingOtg = false;
      _hwStatus = hw;
      if (hw.hasIrEmitter && hw.synced) {
        SoundService().playSuccess();
        _phase = _IrScreenPhase.ready;
      }
    });

    if (perm.granted) {
      _showToast('OTG IR dongle connected (${perm.productName})');
    } else {
      _showToast(
        perm.error ?? 'USB OTG permission denied',
        isError: true,
      );
    }
  }

  void _continueWithoutIr() {
    SoundService().playClick();
    _scanCtrl.stop();
    setState(() {
      _phase = _IrScreenPhase.ready;
    });
  }

  void _refreshCloudMatchesLocal() {
    if (_service.cloudIndex.isEmpty) {
      _cloudMatches = const [];
      return;
    }
    _cloudMatches = _service.searchCloudIndex(
      _brandSearch,
      category: _brandSearch.isEmpty ? _selectedCategory : null,
      limit: 30,
    );
  }

  Future<void> _syncCloudDatabases() async {
    SoundService().playClick();
    setState(() {
      _isSyncingCloud = true;
      _cloudStatusBanner = 'Searching online IRDB & Flipper-IRDB...';
    });

    final irdbRes = await _service.syncCloudIrdbIndex(forceRefresh: true);
    List<IrCloudEntry> flipperHits = const [];
    if (_backendConfig.flipperCloudEnabled && _brandSearch.isNotEmpty) {
      flipperHits = await _service.searchFlipperCloud(
        brandQuery: _brandSearch,
        category: _selectedCategory,
      );
    }

    if (!mounted) return;
    setState(() {
      _isSyncingCloud = false;
      _refreshCloudMatchesLocal();
      if (flipperHits.isNotEmpty) {
        _cloudMatches = [...flipperHits, ..._cloudMatches];
      }
      _cloudStatusBanner = irdbRes.ok
          ? '${irdbRes.totalEntries} online remotes ready'
          : irdbRes.message;
    });
  }

  Future<void> _openCloudEntry(IrCloudEntry entry) async {
    SoundService().playClick();
    setState(() => _loadingCloudProfile = true);

    final IrRemoteProfile? profile = entry.source == 'flipper'
        ? await _service.fetchFlipperIrProfile(entry)
        : await _service.fetchCloudIrdbProfile(entry);

    if (!mounted) return;
    setState(() => _loadingCloudProfile = false);

    if (profile == null) {
      _showToast('Unable to load ${entry.brand} remote', isError: true);
      return;
    }
    SoundService().playSuccess();
    _openProfileInRemote(profile);
  }

  void _openProfileInRemote(
    IrRemoteProfile profile, {
    SavedIrRemote? savedRef,
  }) {
    setState(() {
      _activeProfile = profile;
      _activeSavedRemote = savedRef;
      _acState = savedRef?.acState ?? const IrAcState();
      _selectedCategory = profile.category;
      _showNumpad = false;
      _showExtraKeys = profile.source != 'built_in';
      _lastTxResult = null;
      _showingRemotePad = true;
    });
  }

  void _openBrand(String brand, IrDeviceCategory category) {
    SoundService().playClick();
    final profiles = IrRemoteCatalog.profilesForBrand(
      brand: brand,
      category: category,
    );
    if (profiles.isEmpty) return;
    _openProfileInRemote(profiles.first);
  }

  void _cycleCodeSet() {
    final siblings = IrRemoteCatalog.profilesForBrand(
      brand: _activeProfile.brand,
      category: _activeProfile.category,
    );
    if (siblings.length <= 1) return;
    SoundService().playClick();
    final curIdx = siblings.indexWhere((p) => p.id == _activeProfile.id);
    final nextIdx = ((curIdx < 0 ? 0 : curIdx) + 1) % siblings.length;
    setState(() {
      _activeProfile = siblings[nextIdx];
      _activeSavedRemote = null;
      _showNumpad = false;
    });
    _showToast('Switched to Code Set ${nextIdx + 1} of ${siblings.length}');
  }

  Future<void> _blastButton(IrSignalButton button) async {
    SoundService().playKey();
    if (_backendConfig.hapticOnSend) {
      HapticFeedback.lightImpact();
    }
    _ledPulseCtrl.forward(from: 0.0);
    setState(() => _isBlasting = true);

    final res = await _service.transmitButton(
      profile: _activeProfile,
      button: button,
      config: _backendConfig,
    );

    if (!mounted) return;
    setState(() {
      _isBlasting = false;
      _lastTxResult = res;
    });
    await _incrementSavedBlastStats();
  }

  Future<void> _blastAcUpdate(IrAcState nextState, String actionLabel) async {
    SoundService().playKey();
    if (_backendConfig.hapticOnSend) {
      HapticFeedback.lightImpact();
    }
    _ledPulseCtrl.forward(from: 0.0);
    setState(() {
      _acState = nextState;
      _isBlasting = true;
    });

    final res = await _service.transmitAcState(
      profile: _activeProfile,
      acState: nextState,
      actionLabel: actionLabel,
      config: _backendConfig,
    );

    if (!mounted) return;
    setState(() {
      _isBlasting = false;
      _lastTxResult = res;
    });
    await _incrementSavedBlastStats(updatedAcState: nextState);
  }

  Future<void> _incrementSavedBlastStats({IrAcState? updatedAcState}) async {
    if (_activeSavedRemote == null) return;
    final idx = _savedRemotes.indexWhere((r) => r.id == _activeSavedRemote!.id);
    if (idx == -1) return;
    final updated = _savedRemotes[idx].copyWith(
      lastUsedAt: DateTime.now(),
      blastCount: _savedRemotes[idx].blastCount + 1,
      acState: updatedAcState,
    );
    setState(() {
      _savedRemotes[idx] = updated;
      _activeSavedRemote = updated;
    });
    await _service.saveRemotes(_savedRemotes);
  }

  Future<void> _saveCurrentRemote({
    String room = 'Living Room',
    String customTitle = '',
  }) async {
    SoundService().playSuccess();
    final now = DateTime.now();
    final saved = SavedIrRemote(
      id: 'saved_${_activeProfile.id}_${now.millisecondsSinceEpoch}',
      roomLabel: room,
      customTitle: customTitle,
      profile: _activeProfile,
      acState: _acState,
      createdAt: now,
      lastUsedAt: now,
    );
    setState(() {
      _savedRemotes.insert(0, saved);
      _activeSavedRemote = saved;
    });
    await _service.saveRemotes(_savedRemotes);
    _showToast('Saved ${saved.displayTitle}');
  }

  Future<void> _deleteSavedRemote(SavedIrRemote item) async {
    SoundService().playClick();
    setState(() {
      _savedRemotes.removeWhere((r) => r.id == item.id);
      if (_activeSavedRemote?.id == item.id) {
        _activeSavedRemote = null;
      }
    });
    await _service.saveRemotes(_savedRemotes);
    _showToast('Removed ${item.displayTitle}');
  }

  void _showToast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          msg,
          style: GoogleFonts.plusJakartaSans(
            color: Colors.white,
            fontWeight: FontWeight.w700,
            fontSize: 12.5,
          ),
        ),
        backgroundColor: isError ? const Color(0xFFEF4444) : widget.theme.primary,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  // =========================================================================
  // BUILD
  // =========================================================================

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final isDark = theme.isDark;

    switch (_phase) {
      case _IrScreenPhase.scanning:
        return _buildScanningGate(theme);
      case _IrScreenPhase.noIrWarning:
        return _buildNoIrWarningView(theme, isDark);
      case _IrScreenPhase.ready:
        return Column(
          children: [
            _buildCompactStatusBar(theme, isDark),
            const SizedBox(height: 12),
            Expanded(
              child: _showingRemotePad
                  ? _buildRemotePadView(theme, isDark)
                  : _buildDeviceAndBrandHome(theme, isDark),
            ),
          ],
        );
    }
  }

  // -------------------------------------------------------------------------
  // 1. PRE-SYNC GATE: FINDING & SYNCING IR SENSOR
  // -------------------------------------------------------------------------
  Widget _buildScanningGate(StationeryTheme theme) {
    return Center(
      key: const ValueKey('ir_scanning_view'),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        decoration: BoxDecoration(
          color: theme.cardBg,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: theme.border),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedBuilder(
              animation: _scanCtrl,
              builder: (context, _) {
                final scale = 1.0 + 0.10 * math.sin(_scanCtrl.value * math.pi * 2);
                return Transform.scale(
                  scale: scale,
                  child: Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                      color: theme.primary.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: theme.primary.withValues(alpha: 0.45),
                        width: 1.6,
                      ),
                    ),
                    child: Icon(
                      Icons.settings_remote_rounded,
                      color: theme.primary,
                      size: 32,
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 18),
            Text(
              'Finding IR Sensor...',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: theme.text,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Syncing built-in IR blaster & USB OTG',
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: theme.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // 2. SIMPLE WARNING VIEW (WHEN NO IR SENSOR IS FOUND) + OTG + CONTINUE
  // -------------------------------------------------------------------------
  Widget _buildNoIrWarningView(StationeryTheme theme, bool isDark) {
    const warnColor = Color(0xFFF59E0B);
    final otgDevices = _hwStatus.otgDevices;

    return Center(
      key: const ValueKey('ir_warning_view'),
      child: SingleChildScrollView(
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: theme.cardBg,
            borderRadius: BorderRadius.circular(26),
            border: Border.all(
              color: warnColor.withValues(alpha: isDark ? 0.45 : 0.4),
              width: 1.4,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: warnColor.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.warning_amber_rounded,
                  color: warnColor,
                  size: 34,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'No IR Sensor Found',
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: theme.text,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Built-in IR blaster is not available on this device.',
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: theme.textSecondary,
                ),
              ),
              const SizedBox(height: 18),

              // USB OTG External IR Dongle Box
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: theme.lavenderBubble,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: theme.border),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.usb_rounded,
                          size: 20,
                          color: theme.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            otgDevices.isEmpty
                                ? 'Using an external USB OTG IR dongle?'
                                : 'USB OTG Device Found',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: theme.text,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (otgDevices.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      ...otgDevices.asMap().entries.map((entry) {
                        final idx = entry.key;
                        final dev = entry.value;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      dev.productName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: theme.text,
                                      ),
                                    ),
                                    Text(
                                      '${dev.manufacturerName} · ${dev.vidPidHex}',
                                      style: GoogleFonts.jetBrainsMono(
                                        fontSize: 10,
                                        color: theme.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              BouncyTap(
                                key: ValueKey('ir_otg_connect_btn_$idx'),
                                onTap: _isConnectingOtg
                                    ? null
                                    : () => _connectOtgDongle(dev),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: theme.primary,
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                  child: Text(
                                    dev.hasPermission ? 'Use OTG' : 'Connect OTG',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: BouncyTap(
                        key: const ValueKey('ir_warning_otg_btn'),
                        onTap: _isSyncingHw
                            ? null
                            : () => _syncHardware(openOnSuccess: true),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          decoration: BoxDecoration(
                            color: theme.cardBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: theme.border),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.sync_rounded,
                                size: 16,
                                color: theme.primary,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  _isSyncingHw
                                      ? 'Scanning...'
                                      : 'Scan Built-in / OTG Dongle',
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
              ),
              const SizedBox(height: 16),

              // Continue Button below warning
              SizedBox(
                width: double.infinity,
                child: BouncyTap(
                  key: const ValueKey('ir_warning_continue_btn'),
                  onTap: _continueWithoutIr,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    decoration: BoxDecoration(
                      color: theme.primary,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Center(
                      child: Text(
                        'Continue',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // 3. COMPACT SYNC STATUS BAR (ONCE INSIDE MAIN SECTION)
  // -------------------------------------------------------------------------
  Widget _buildCompactStatusBar(StationeryTheme theme, bool isDark) {
    final bool isBuiltIn = _hwStatus.hasBuiltInIr && _hwStatus.synced;
    final bool isOtg = !_hwStatus.hasBuiltInIr && _hwStatus.hasOtgDongle;
    final bool isSynced = isBuiltIn || isOtg;
    final Color badgeColor =
        isSynced ? const Color(0xFF10B981) : const Color(0xFFF59E0B);

    final String statusText = isBuiltIn
        ? 'IR Synced (${_hwStatus.carrierSummary})'
        : (isOtg
            ? 'OTG IR Synced'
            : (_hwStatus.hasOtgAttached
                ? 'OTG Detected • Tap Sync'
                : 'No IR Sensor (Preview / API)'));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.border),
      ),
      child: Row(
        children: [
          AnimatedBuilder(
            animation: _ledPulseCtrl,
            builder: (context, _) {
              final pulse = _ledPulseCtrl.isAnimating
                  ? math.sin(_ledPulseCtrl.value * math.pi)
                  : 0.0;
              return Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: badgeColor,
                  shape: BoxShape.circle,
                  boxShadow: pulse > 0
                      ? [
                          BoxShadow(
                            color: badgeColor.withValues(alpha: 0.7),
                            blurRadius: 8 * pulse,
                            spreadRadius: 2 * pulse,
                          ),
                        ]
                      : null,
                ),
              );
            },
          ),
          const SizedBox(width: 8),
          Expanded(
            child: GestureDetector(
              key: const ValueKey('ir_status_pill'),
              onTap: () => _openOtgAndHardwareSheet(),
              child: Text(
                statusText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: theme.text,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          BouncyTap(
            key: const ValueKey('ir_sync_btn'),
            onTap: _openOtgAndHardwareSheet,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: theme.lavenderBubble,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: theme.border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.usb_rounded, size: 13.5, color: theme.primary),
                  const SizedBox(width: 4),
                  Text(
                    'OTG / Sync',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: theme.text,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          BouncyTap(
            key: const ValueKey('ir_backend_btn'),
            onTap: _openBackendSettingsSheet,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: theme.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: theme.primary.withValues(alpha: 0.3)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.api_rounded, size: 13.5, color: theme.primary),
                  const SizedBox(width: 4),
                  Text(
                    'API',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 10.5,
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
    );
  }

  // -------------------------------------------------------------------------
  // 4A. SIMPLE HOME VIEW: SAVED REMOTES -> DEVICE TYPES -> BRANDS -> CLOUD
  // -------------------------------------------------------------------------
  Widget _buildDeviceAndBrandHome(StationeryTheme theme, bool isDark) {
    final bool isSearching = _brandSearch.isNotEmpty;
    final List<String> brandsForCat =
        IrRemoteCatalog.brandsForCategory(_selectedCategory);
    final List<IrRemoteProfile> searchProfiles = isSearching
        ? IrRemoteCatalog.searchLocal(_brandSearch)
        : const [];

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        // 1. Saved Remotes Shelf (if user saved any)
        if (_savedRemotes.isNotEmpty) ...[
          Text(
            'My Saved Remotes',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: theme.text,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 66,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _savedRemotes.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final saved = _savedRemotes[index];
                return BouncyTap(
                  onTap: () {
                    SoundService().playClick();
                    _openProfileInRemote(saved.profile, savedRef: saved);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: theme.cardBg,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: theme.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: theme.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            _iconForCategory(saved.profile.category),
                            color: theme.primary,
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              saved.displayTitle,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: theme.text,
                              ),
                            ),
                            Text(
                              saved.roomLabel,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 10.5,
                                color: theme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 16),
        ],

        // 2. Clean Brand Search Box
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          decoration: BoxDecoration(
            color: theme.cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: theme.border),
          ),
          child: Row(
            children: [
              Icon(Icons.search_rounded, size: 19, color: theme.textSecondary),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  key: const ValueKey('ir_brand_search_field'),
                  controller: _brandSearchCtrl,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: theme.text,
                  ),
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    hintText: 'Search any brand (Samsung, Daikin, Tata Play...)',
                    hintStyle: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      color: theme.textSecondary,
                    ),
                  ),
                ),
              ),
              if (isSearching)
                IconButton(
                  onPressed: () => _brandSearchCtrl.clear(),
                  icon: const Icon(Icons.close_rounded, size: 18),
                  color: theme.textSecondary,
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 3. Search Results View OR Simple Device Category + Brand Grid
        if (isSearching) ...[
          Text(
            'Matching Remotes (${searchProfiles.length})',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: theme.text,
            ),
          ),
          const SizedBox(height: 8),
          if (searchProfiles.isEmpty)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: theme.cardBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: theme.border),
              ),
              child: Text(
                'No offline match for "$_brandSearch". Tap Sync Online below to search Cloud IRDB.',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  color: theme.textSecondary,
                ),
              ),
            )
          else
            ...searchProfiles.map((p) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: BouncyTap(
                  onTap: () {
                    SoundService().playClick();
                    _openProfileInRemote(p);
                  },
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: theme.cardBg,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: theme.border),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: theme.lavenderBubble,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Icon(
                            _iconForCategory(p.category),
                            color: theme.primary,
                            size: 19,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${p.brand} (${p.category.shortLabel})',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: theme.text,
                                ),
                              ),
                              Text(
                                p.modelName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11,
                                  color: theme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: theme.textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
        ] else ...[
          // Device Category Grid
          Text(
            'Choose Home Device',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: theme.text,
            ),
          ),
          const SizedBox(height: 8),
          GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 0.96,
            children: IrDeviceCategory.values.map((cat) {
              final sel = _selectedCategory == cat;
              return BouncyTap(
                key: ValueKey('ir_cat_${cat.name}'),
                onTap: () {
                  SoundService().playClick();
                  setState(() {
                    _selectedCategory = cat;
                    _refreshCloudMatchesLocal();
                  });
                },
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: sel ? theme.primary : theme.cardBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: sel ? theme.primary : theme.border,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _iconForCategory(cat),
                        size: 22,
                        color: sel ? Colors.white : theme.primary,
                      ),
                      const SizedBox(height: 5),
                      Text(
                        cat.shortLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: sel ? Colors.white : theme.text,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),

          // Brands Grid for Selected Device Category
          Row(
            children: [
              Expanded(
                child: Text(
                  '${_selectedCategory.label} Brands',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: theme.text,
                  ),
                ),
              ),
              BouncyTap(
                key: const ValueKey('ir_import_open_btn'),
                onTap: _openImportCodeDialog,
                child: Text(
                  '+ Import Code',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: theme.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: brandsForCat.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 2.75,
            ),
            itemBuilder: (context, index) {
              final brand = brandsForCat[index];
              final count = IrRemoteCatalog.profilesForBrand(
                brand: brand,
                category: _selectedCategory,
              ).length;
              return BouncyTap(
                key: ValueKey('ir_brand_card_$index'),
                onTap: () => _openBrand(brand, _selectedCategory),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: theme.cardBg,
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(color: theme.border),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: theme.lavenderBubble,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Center(
                          child: Text(
                            brand.characters.first.toUpperCase(),
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: theme.primary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              brand,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: theme.text,
                              ),
                            ),
                            if (count > 1)
                              Text(
                                '$count code sets',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 10,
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
            },
          ),
        ],

        // Online Cloud IRDB / Flipper-IRDB Card
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: theme.lavenderBubble,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: theme.border),
          ),
          child: Row(
            children: [
              Icon(Icons.cloud_sync_rounded, color: theme.primary, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'More Brands Online (Cloud IRDB)',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: theme.text,
                      ),
                    ),
                    Text(
                      _cloudStatusBanner ??
                          (_service.cloudIndex.isEmpty
                              ? 'Download additional brand models if not listed above'
                              : '${_service.cloudIndex.length} online remotes cached'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 10.5,
                        color: theme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              BouncyTap(
                key: const ValueKey('ir_cloud_sync_btn'),
                onTap: _isSyncingCloud ? null : _syncCloudDatabases,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: theme.primary,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: _isSyncingCloud
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          'Sync Online',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),

        if (_loadingCloudProfile) ...[
          const SizedBox(height: 8),
          const LinearProgressIndicator(minHeight: 3),
        ],

        if (_cloudMatches.isNotEmpty) ...[
          const SizedBox(height: 12),
          ..._cloudMatches.map((entry) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: BouncyTap(
                onTap: () => _openCloudEntry(entry),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.cardBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: theme.primary.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _iconForCategory(entry.category),
                        color: theme.primary,
                        size: 18,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '${entry.brand} · ${entry.deviceTypeLabel} (${entry.title})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: theme.text,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.download_rounded,
                        color: theme.primary,
                        size: 18,
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        ],
      ],
    );
  }

  // -------------------------------------------------------------------------
  // 4B. SIMPLE, CLEAN ERGONOMIC REMOTE PAD VIEW
  // -------------------------------------------------------------------------
  Widget _buildRemotePadView(StationeryTheme theme, bool isDark) {
    final siblings = IrRemoteCatalog.profilesForBrand(
      brand: _activeProfile.brand,
      category: _activeProfile.category,
    );

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        // Clean Remote Navigation & Code Set Header
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: theme.cardBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: theme.border),
          ),
          child: Row(
            children: [
              BouncyTap(
                key: const ValueKey('ir_back_to_brands_btn'),
                onTap: () {
                  SoundService().playClick();
                  setState(() => _showingRemotePad = false);
                },
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: theme.lavenderBubble,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(
                    Icons.arrow_back_rounded,
                    size: 18,
                    color: theme.text,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _activeSavedRemote?.displayTitle ??
                          '${_activeProfile.brand} ${_activeProfile.category.shortLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: theme.text,
                      ),
                    ),
                    Text(
                      siblings.length > 1
                          ? 'Code Set ${_activeProfile.profileIndex} of ${siblings.length}'
                          : _activeProfile.modelName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        color: theme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (siblings.length > 1) ...[
                BouncyTap(
                  key: const ValueKey('ir_next_codeset_btn'),
                  onTap: _cycleCodeSet,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: theme.lavenderBubble,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: theme.border),
                    ),
                    child: Text(
                      'Try Next',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: theme.text,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              if (_activeSavedRemote == null)
                BouncyTap(
                  key: const ValueKey('ir_save_active_btn'),
                  onTap: _openSaveRemoteDialog,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: theme.primary,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Save',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                )
              else
                IconButton(
                  onPressed: () => _deleteSavedRemote(_activeSavedRemote!),
                  icon: const Icon(Icons.bookmark_remove_rounded, size: 20),
                  color: theme.textSecondary,
                  tooltip: 'Remove from Saved',
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Category-specific simple & clean Remote Body
        _buildCategoryRemoteDeck(theme, isDark),
        const SizedBox(height: 12),

        // Simple Signal Feedback Pill
        _buildSimpleFeedbackBar(theme),
      ],
    );
  }

  Widget _buildCategoryRemoteDeck(StationeryTheme theme, bool isDark) {
    if (_activeProfile.category == IrDeviceCategory.ac) {
      return _buildAcRemoteDeck(theme, isDark);
    }
    if (_activeProfile.category == IrDeviceCategory.fan) {
      return _buildFanRemoteDeck(theme);
    }
    if (_activeProfile.category == IrDeviceCategory.cameraLight) {
      final hasColors = _activeProfile.buttonForRole('color_red') != null;
      return hasColors
          ? _buildLedRemoteDeck(theme)
          : _buildCameraRemoteDeck(theme);
    }
    return _buildUniversalMediaRemoteDeck(theme);
  }

  Widget _buildUniversalMediaRemoteDeck(StationeryTheme theme) {
    final pwr = _activeProfile.buttonForRole('power') ??
        (_activeProfile.buttons.isNotEmpty ? _activeProfile.buttons.first : null);
    final input = _activeProfile.buttonForRole('input');
    final mute = _activeProfile.buttonForRole('mute');
    final volUp = _activeProfile.buttonForRole('vol_up');
    final volDown = _activeProfile.buttonForRole('vol_down');
    final chUp = _activeProfile.buttonForRole('ch_up');
    final chDown = _activeProfile.buttonForRole('ch_down');
    final up = _activeProfile.buttonForRole('up');
    final down = _activeProfile.buttonForRole('down');
    final left = _activeProfile.buttonForRole('left');
    final right = _activeProfile.buttonForRole('right');
    final ok = _activeProfile.buttonForRole('ok');
    final back = _activeProfile.buttonForRole('back');
    final home = _activeProfile.buttonForRole('home');
    final menu = _activeProfile.buttonForRole('menu');
    final exit = _activeProfile.buttonForRole('exit');
    final prev = _activeProfile.buttonForRole('prev');
    final play = _activeProfile.buttonForRole('play');
    final pause = _activeProfile.buttonForRole('pause');
    final next = _activeProfile.buttonForRole('next');

    final numButtons = <IrSignalButton>[];
    for (final d in ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0']) {
      final b = _activeProfile.buttonForRole('num_$d');
      if (b != null) numButtons.add(b);
    }
    final colorButtons = <IrSignalButton>[];
    for (final c in ['red', 'green', 'yellow', 'blue']) {
      final b = _activeProfile.buttonForRole(c);
      if (b != null) colorButtons.add(b);
    }

    const coreRoles = {
      'power', 'input', 'mute', 'vol_up', 'vol_down', 'ch_up', 'ch_down',
      'up', 'down', 'left', 'right', 'ok', 'back', 'home', 'menu', 'exit',
      'prev', 'play', 'pause', 'next',
      'num_0', 'num_1', 'num_2', 'num_3', 'num_4', 'num_5', 'num_6', 'num_7',
      'num_8', 'num_9', 'red', 'green', 'yellow', 'blue',
    };
    final extraButtons = _activeProfile.buttons
        .where((b) => !coreRoles.contains(b.role) || b.role == 'custom')
        .toList();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: theme.border, width: 1.2),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _remoteActionButton(
                  theme: theme,
                  buttonKey: const ValueKey('ir_btn_power'),
                  button: pwr,
                  fallbackLabel: 'Power',
                  icon: Icons.power_settings_new_rounded,
                  accent: const Color(0xFFEF4444),
                  fill: true,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _remoteActionButton(
                  theme: theme,
                  buttonKey: const ValueKey('ir_btn_input'),
                  button: input,
                  fallbackLabel: 'Source',
                  icon: Icons.input_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _remoteActionButton(
                  theme: theme,
                  buttonKey: const ValueKey('ir_btn_mute'),
                  button: mute,
                  fallbackLabel: 'Mute',
                  icon: Icons.volume_off_rounded,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Vol Rocker | D-Pad | Ch Rocker
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _rockerPill(
                theme: theme,
                title: 'VOL',
                upKey: const ValueKey('ir_btn_vol_up'),
                downKey: const ValueKey('ir_btn_vol_down'),
                upBtn: volUp,
                downBtn: volDown,
                upIcon: Icons.add_rounded,
                downIcon: Icons.remove_rounded,
              ),
              _dPadCluster(
                theme: theme,
                up: up,
                down: down,
                left: left,
                right: right,
                ok: ok,
              ),
              _rockerPill(
                theme: theme,
                title: 'CH',
                upKey: const ValueKey('ir_btn_ch_up'),
                downKey: const ValueKey('ir_btn_ch_down'),
                upBtn: chUp,
                downBtn: chDown,
                upIcon: Icons.keyboard_arrow_up_rounded,
                downIcon: Icons.keyboard_arrow_down_rounded,
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Navigation row: Back, Home, Menu, Exit
          Row(
            children: [
              Expanded(
                child: _remoteActionButton(
                  theme: theme,
                  button: back,
                  fallbackLabel: 'Back',
                  icon: Icons.arrow_back_rounded,
                  compact: true,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _remoteActionButton(
                  theme: theme,
                  button: home,
                  fallbackLabel: 'Home',
                  icon: Icons.home_rounded,
                  compact: true,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _remoteActionButton(
                  theme: theme,
                  button: menu,
                  fallbackLabel: 'Menu',
                  icon: Icons.menu_rounded,
                  compact: true,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _remoteActionButton(
                  theme: theme,
                  button: exit,
                  fallbackLabel: 'Exit',
                  icon: Icons.close_rounded,
                  compact: true,
                ),
              ),
            ],
          ),

          if (prev != null || play != null || pause != null || next != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                if (prev != null)
                  Expanded(
                    child: _remoteActionButton(
                      theme: theme,
                      button: prev,
                      fallbackLabel: 'Prev',
                      icon: Icons.skip_previous_rounded,
                      compact: true,
                    ),
                  ),
                if (prev != null) const SizedBox(width: 8),
                if (play != null)
                  Expanded(
                    child: _remoteActionButton(
                      theme: theme,
                      button: play,
                      fallbackLabel: 'Play',
                      icon: Icons.play_arrow_rounded,
                      compact: true,
                    ),
                  ),
                if (play != null && pause != null) const SizedBox(width: 8),
                if (pause != null)
                  Expanded(
                    child: _remoteActionButton(
                      theme: theme,
                      button: pause,
                      fallbackLabel: 'Pause',
                      icon: Icons.pause_rounded,
                      compact: true,
                    ),
                  ),
                if (next != null) const SizedBox(width: 8),
                if (next != null)
                  Expanded(
                    child: _remoteActionButton(
                      theme: theme,
                      button: next,
                      fallbackLabel: 'Next',
                      icon: Icons.skip_next_rounded,
                      compact: true,
                    ),
                  ),
              ],
            ),
          ],

          const SizedBox(height: 12),
          Row(
            children: [
              if (numButtons.isNotEmpty)
                Expanded(
                  child: BouncyTap(
                    onTap: () {
                      SoundService().playClick();
                      setState(() => _showNumpad = !_showNumpad);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: _showNumpad
                            ? theme.primary.withValues(alpha: 0.14)
                            : theme.lavenderBubble,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _showNumpad ? theme.primary : theme.border,
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.dialpad_rounded,
                            size: 15,
                            color: _showNumpad ? theme.primary : theme.text,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              _showNumpad ? 'Hide Keypad' : '123 Keypad',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: _showNumpad ? theme.primary : theme.text,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (numButtons.isNotEmpty && extraButtons.isNotEmpty)
                const SizedBox(width: 8),
              if (extraButtons.isNotEmpty)
                Expanded(
                  child: BouncyTap(
                    onTap: () {
                      SoundService().playClick();
                      setState(() => _showExtraKeys = !_showExtraKeys);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: _showExtraKeys
                            ? theme.primary.withValues(alpha: 0.14)
                            : theme.lavenderBubble,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _showExtraKeys ? theme.primary : theme.border,
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.apps_rounded,
                            size: 15,
                            color: _showExtraKeys ? theme.primary : theme.text,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'More Keys (${extraButtons.length})',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: _showExtraKeys ? theme.primary : theme.text,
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

          if (_showNumpad && numButtons.isNotEmpty) ...[
            const SizedBox(height: 12),
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 2.3,
              children: numButtons
                  .map(
                    (b) => _remoteActionButton(
                      theme: theme,
                      button: b,
                      fallbackLabel: b.label,
                      compact: true,
                    ),
                  )
                  .toList(),
            ),
            if (colorButtons.isNotEmpty) ...[
              const SizedBox(height: 8),
              Row(
                children: colorButtons.map((b) {
                  final dotColor = switch (b.role) {
                    'red' => const Color(0xFFEF4444),
                    'green' => const Color(0xFF10B981),
                    'yellow' => const Color(0xFFF59E0B),
                    _ => const Color(0xFF3B82F6),
                  };
                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: _remoteActionButton(
                        theme: theme,
                        button: b,
                        fallbackLabel: b.label,
                        accent: dotColor,
                        compact: true,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ],

          if (_showExtraKeys && extraButtons.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: extraButtons.map((b) {
                return BouncyTap(
                  onTap: () => _blastButton(b),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: theme.lavenderBubble,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: theme.border),
                    ),
                    child: Text(
                      b.label,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: theme.text,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAcRemoteDeck(StationeryTheme theme, bool isDark) {
    final bool isOn = _acState.power;
    const modes = ['cool', 'auto', 'dry', 'fan', 'heat'];
    const fans = ['auto', 'low', 'mid', 'high', 'turbo'];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: theme.border, width: 1.2),
      ),
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isOn
                  ? theme.primary.withValues(alpha: isDark ? 0.16 : 0.09)
                  : theme.lavenderBubble,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: isOn
                    ? theme.primary.withValues(alpha: 0.45)
                    : theme.border,
              ),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: isOn
                            ? const Color(0xFF10B981).withValues(alpha: 0.18)
                            : theme.border.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        isOn ? 'AC ON' : 'OFF',
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: isOn
                              ? const Color(0xFF10B981)
                              : theme.textSecondary,
                        ),
                      ),
                    ),
                    Text(
                      '${_acState.mode.toUpperCase()} · FAN ${_acState.fan.toUpperCase()}',
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: theme.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isOn ? '${_acState.tempC}' : '--',
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 52,
                        fontWeight: FontWeight.w800,
                        height: 1.0,
                        color: isOn ? theme.text : theme.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        '°C',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: theme.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: BouncyTap(
                  key: const ValueKey('ir_ac_temp_down'),
                  onTap: () => _blastAcUpdate(
                    _acState.copyWith(power: true, tempC: _acState.tempC - 1),
                    'Temp - (${(_acState.tempC - 1).clamp(16, 30)}°C)',
                  ),
                  child: _bigAcButton(theme, Icons.remove_rounded, 'Temp -'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: BouncyTap(
                  key: const ValueKey('ir_ac_power'),
                  onTap: () => _blastAcUpdate(
                    _acState.copyWith(power: !_acState.power),
                    !_acState.power ? 'AC Power ON' : 'AC Power OFF',
                  ),
                  child: Container(
                    height: 58,
                    decoration: BoxDecoration(
                      color: isOn ? const Color(0xFFEF4444) : const Color(0xFF10B981),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.power_settings_new_rounded,
                          color: Colors.white,
                          size: 22,
                        ),
                        Text(
                          isOn ? 'Turn OFF' : 'Turn ON',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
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
                  key: const ValueKey('ir_ac_temp_up'),
                  onTap: () => _blastAcUpdate(
                    _acState.copyWith(power: true, tempC: _acState.tempC + 1),
                    'Temp + (${(_acState.tempC + 1).clamp(16, 30)}°C)',
                  ),
                  child: _bigAcButton(theme, Icons.add_rounded, 'Temp +'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Mode',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: theme.textSecondary,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: modes.map((m) {
              final sel = _acState.mode == m;
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2.5),
                  child: BouncyTap(
                    onTap: () => _blastAcUpdate(
                      _acState.copyWith(power: true, mode: m),
                      'Mode ${m.toUpperCase()}',
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(
                        color: sel ? theme.primary : theme.lavenderBubble,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: sel ? theme.primary : theme.border,
                        ),
                      ),
                      child: Center(
                        child: Text(
                          m.toUpperCase(),
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: sel ? Colors.white : theme.text,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Fan Speed',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: theme.textSecondary,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: fans.map((f) {
              final sel = _acState.fan == f;
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2.5),
                  child: BouncyTap(
                    onTap: () => _blastAcUpdate(
                      _acState.copyWith(power: true, fan: f),
                      'Fan ${f.toUpperCase()}',
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(
                        color: sel ? theme.primary : theme.lavenderBubble,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: sel ? theme.primary : theme.border,
                        ),
                      ),
                      child: Center(
                        child: Text(
                          f.toUpperCase(),
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: sel ? Colors.white : theme.text,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _acTogglePill(
                  theme: theme,
                  label: 'Swing',
                  active: _acState.swing,
                  icon: Icons.air_rounded,
                  onTap: () => _blastAcUpdate(
                    _acState.copyWith(power: true, swing: !_acState.swing),
                    'Swing ${!_acState.swing ? "ON" : "OFF"}',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _acTogglePill(
                  theme: theme,
                  label: 'Eco',
                  active: _acState.eco,
                  icon: Icons.eco_rounded,
                  onTap: () => _blastAcUpdate(
                    _acState.copyWith(power: true, eco: !_acState.eco),
                    'Eco ${!_acState.eco ? "ON" : "OFF"}',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _acTogglePill(
                  theme: theme,
                  label: 'Sleep',
                  active: _acState.sleep,
                  icon: Icons.bedtime_rounded,
                  onTap: () => _blastAcUpdate(
                    _acState.copyWith(power: true, sleep: !_acState.sleep),
                    'Sleep ${!_acState.sleep ? "ON" : "OFF"}',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFanRemoteDeck(StationeryTheme theme) {
    final pwr = _activeProfile.buttonForRole('power');
    final speeds = [
      _activeProfile.buttonForRole('speed_1'),
      _activeProfile.buttonForRole('speed_2'),
      _activeProfile.buttonForRole('speed_3'),
      _activeProfile.buttonForRole('speed_4'),
      _activeProfile.buttonForRole('speed_5'),
    ].whereType<IrSignalButton>().toList();
    final boost = _activeProfile.buttonForRole('boost');
    final timer = _activeProfile.buttonForRole('timer');
    final sleep = _activeProfile.buttonForRole('sleep');
    final led = _activeProfile.buttonForRole('led');

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: theme.border, width: 1.2),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _remoteActionButton(
                  theme: theme,
                  buttonKey: const ValueKey('ir_btn_power'),
                  button: pwr,
                  fallbackLabel: 'Power',
                  icon: Icons.power_settings_new_rounded,
                  accent: const Color(0xFFEF4444),
                  fill: true,
                ),
              ),
              if (boost != null) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: _remoteActionButton(
                    theme: theme,
                    button: boost,
                    fallbackLabel: boost.label,
                    icon: Icons.bolt_rounded,
                    accent: theme.primary,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          if (speeds.isNotEmpty) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Speed',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: theme.textSecondary,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: speeds.map((b) {
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: _remoteActionButton(
                      theme: theme,
                      button: b,
                      fallbackLabel: b.label.replaceAll('Speed ', ''),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              if (timer != null)
                Expanded(
                  child: _remoteActionButton(
                    theme: theme,
                    button: timer,
                    fallbackLabel: timer.label,
                    icon: Icons.timer_rounded,
                  ),
                ),
              if (timer != null && sleep != null) const SizedBox(width: 8),
              if (sleep != null)
                Expanded(
                  child: _remoteActionButton(
                    theme: theme,
                    button: sleep,
                    fallbackLabel: sleep.label,
                    icon: Icons.bedtime_rounded,
                  ),
                ),
              if (led != null) const SizedBox(width: 8),
              if (led != null)
                Expanded(
                  child: _remoteActionButton(
                    theme: theme,
                    button: led,
                    fallbackLabel: led.label,
                    icon: Icons.lightbulb_outline_rounded,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLedRemoteDeck(StationeryTheme theme) {
    final topBtns = [
      _activeProfile.buttonForRole('power'),
      _activeProfile.buttonForRole('power_off'),
      _activeProfile.buttonForRole('bright_up'),
      _activeProfile.buttonForRole('bright_down'),
    ].whereType<IrSignalButton>().toList();

    final colorPairs = [
      (_activeProfile.buttonForRole('color_red'), const Color(0xFFEF4444)),
      (_activeProfile.buttonForRole('color_green'), const Color(0xFF10B981)),
      (_activeProfile.buttonForRole('color_blue'), const Color(0xFF3B82F6)),
      (_activeProfile.buttonForRole('color_white'), const Color(0xFFE5E7EB)),
      (_activeProfile.buttonForRole('color_orange'), const Color(0xFFF97316)),
      (_activeProfile.buttonForRole('color_cyan'), const Color(0xFF06B6D4)),
      (_activeProfile.buttonForRole('color_purple'), const Color(0xFFA855F7)),
      (_activeProfile.buttonForRole('color_yellow'), const Color(0xFFFACC15)),
    ].where((e) => e.$1 != null).toList();

    final fxBtns = [
      _activeProfile.buttonForRole('fx_flash'),
      _activeProfile.buttonForRole('fx_strobe'),
      _activeProfile.buttonForRole('fx_fade'),
      _activeProfile.buttonForRole('fx_smooth'),
    ].whereType<IrSignalButton>().toList();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: theme.border, width: 1.2),
      ),
      child: Column(
        children: [
          Row(
            children: topBtns
                .map(
                  (b) => Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: _remoteActionButton(
                        theme: theme,
                        buttonKey: b.role == 'power'
                            ? const ValueKey('ir_btn_power')
                            : null,
                        button: b,
                        fallbackLabel: b.label,
                        accent: b.role == 'power'
                            ? const Color(0xFF10B981)
                            : (b.role == 'power_off'
                                ? const Color(0xFFEF4444)
                                : null),
                        fill: b.role == 'power' || b.role == 'power_off',
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 14),
          GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.4,
            children: colorPairs.map((pair) {
              final btn = pair.$1!;
              final col = pair.$2;
              return BouncyTap(
                onTap: () => _blastButton(btn),
                child: Container(
                  decoration: BoxDecoration(
                    color: col,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Colors.black.withValues(alpha: 0.14),
                    ),
                  ),
                  child: Center(
                    child: Text(
                      btn.label,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: col.computeLuminance() > 0.65
                            ? const Color(0xFF111827)
                            : Colors.white,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          if (fxBtns.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(
              children: fxBtns
                  .map(
                    (b) => Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: _remoteActionButton(
                          theme: theme,
                          button: b,
                          fallbackLabel: b.label,
                          compact: true,
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCameraRemoteDeck(StationeryTheme theme) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: theme.border, width: 1.2),
      ),
      child: Column(
        children: _activeProfile.buttons.map((b) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _remoteActionButton(
              theme: theme,
              buttonKey: b.role == 'shutter'
                  ? const ValueKey('ir_btn_power')
                  : null,
              button: b,
              fallbackLabel: b.label,
              icon: b.role == 'shutter'
                  ? Icons.camera_alt_rounded
                  : (b.role == 'video_rec'
                      ? Icons.videocam_rounded
                      : Icons.timer_rounded),
              accent: b.role == 'shutter' ? theme.primary : null,
              fill: b.role == 'shutter',
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildSimpleFeedbackBar(StationeryTheme theme) {
    final tx = _lastTxResult;
    final String message;
    final Color iconColor;
    final IconData icon;

    if (tx == null) {
      message = 'Point phone top toward your ${_activeProfile.brand} device and tap any key';
      iconColor = theme.primary;
      icon = Icons.touch_app_rounded;
    } else if (tx.hardwareUsed && tx.transmitted) {
      final src = tx.hardwareType == 'otg_usb' ? 'OTG IR' : 'IR Sensor';
      message = 'Sent "${tx.buttonLabel}" via $src';
      iconColor = const Color(0xFF10B981);
      icon = Icons.check_circle_rounded;
    } else if (tx.apiDispatched) {
      message = 'Sent "${tx.buttonLabel}" via API Bridge (HTTP ${tx.apiStatusCode ?? 200})';
      iconColor = const Color(0xFF10B981);
      icon = Icons.cloud_done_rounded;
    } else {
      message = 'Key "${tx.buttonLabel}" previewed (No IR hardware synced)';
      iconColor = const Color(0xFFF59E0B);
      icon = Icons.info_outline_rounded;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.border),
      ),
      child: Row(
        children: [
          Icon(icon, size: 17, color: iconColor),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: theme.text,
              ),
            ),
          ),
          if (_isBlasting)
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
        ],
      ),
    );
  }

  // =========================================================================
  // SHEETS & DIALOGS (OTG / HARDWARE SYNC, API BACKEND, SAVE, IMPORT)
  // =========================================================================

  void _openOtgAndHardwareSheet() {
    SoundService().playClick();
    String? selfTestMsg;
    bool testing = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: widget.theme.cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) {
        final theme = widget.theme;
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final otgs = _hwStatus.otgDevices;
            return Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: theme.border,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'IR Hardware & USB OTG Dongle',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: theme.text,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _hwStatus.statusMessage,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      color: theme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (otgs.isNotEmpty) ...[
                    Text(
                      'Connected USB OTG Devices',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: theme.text,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...otgs.map((dev) {
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: theme.lavenderBubble,
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(color: theme.border),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.usb_rounded, color: theme.primary, size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    dev.productName,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: theme.text,
                                    ),
                                  ),
                                  Text(
                                    '${dev.manufacturerName} · ${dev.vidPidHex}',
                                    style: GoogleFonts.jetBrainsMono(
                                      fontSize: 10,
                                      color: theme.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            BouncyTap(
                              onTap: () async {
                                await _connectOtgDongle(dev);
                                if (ctx.mounted) setModalState(() {});
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: theme.primary,
                                  borderRadius: BorderRadius.circular(9),
                                ),
                                child: Text(
                                  dev.hasPermission ? 'Active' : 'Connect',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                  ] else
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: theme.lavenderBubble,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Text(
                        'No USB OTG IR dongle plugged in. Plug in a USB-C / OTG IR adapter and tap Re-Scan.',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          color: theme.textSecondary,
                        ),
                      ),
                    ),
                  if (selfTestMsg != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      selfTestMsg!,
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 11,
                        color: theme.primary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: BouncyTap(
                          onTap: () async {
                            await _syncHardware(openOnSuccess: true);
                            if (ctx.mounted) setModalState(() {});
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            decoration: BoxDecoration(
                              color: theme.lavenderBubble,
                              borderRadius: BorderRadius.circular(13),
                              border: Border.all(color: theme.border),
                            ),
                            child: Center(
                              child: Text(
                                'Re-Scan Hardware',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: theme.text,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: BouncyTap(
                          onTap: testing
                              ? null
                              : () async {
                                  setModalState(() {
                                    testing = true;
                                    selfTestMsg = 'Testing IR pulse...';
                                  });
                                  final res = await _service.runHardwareSelfTest();
                                  if (!ctx.mounted) return;
                                  setModalState(() {
                                    testing = false;
                                    selfTestMsg = res.detail;
                                  });
                                },
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            decoration: BoxDecoration(
                              color: theme.primary,
                              borderRadius: BorderRadius.circular(13),
                            ),
                            child: Center(
                              child: Text(
                                'Test IR Burst',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _openBackendSettingsSheet() {
    SoundService().playClick();
    final urlCtrl = TextEditingController(text: _backendConfig.customApiUrl);
    final keyCtrl = TextEditingController(text: _backendConfig.customApiKey);
    var draft = _backendConfig;
    String? pingStatus;
    bool isTestingPing = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: widget.theme.cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) {
        final theme = widget.theme;
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                18,
                14,
                18,
                MediaQuery.viewInsetsOf(ctx).bottom + 20,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: theme.border,
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'IR API & Backend Settings',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: theme.text,
                      ),
                    ),
                    const SizedBox(height: 10),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        'Cloud IRDB API (probonopd/irdb)',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: theme.text,
                        ),
                      ),
                      value: draft.cloudIrdbEnabled,
                      onChanged: (v) => setModalState(
                        () => draft = draft.copyWith(cloudIrdbEnabled: v),
                      ),
                    ),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        'Flipper-IRDB GitHub API',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: theme.text,
                        ),
                      ),
                      value: draft.flipperCloudEnabled,
                      onChanged: (v) => setModalState(
                        () => draft = draft.copyWith(flipperCloudEnabled: v),
                      ),
                    ),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        'Vibrate on Key Press',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: theme.text,
                        ),
                      ),
                      value: draft.hapticOnSend,
                      onChanged: (v) => setModalState(
                        () => draft = draft.copyWith(hapticOnSend: v),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Wi-Fi IR Bridge / Custom API URL (HTTPS)',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: theme.text,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      key: const ValueKey('ir_api_url_field'),
                      controller: urlCtrl,
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 12,
                        color: theme.text,
                      ),
                      decoration: InputDecoration(
                        hintText: 'https://your-ir-bridge.example/api/ir',
                        hintStyle: GoogleFonts.jetBrainsMono(
                          fontSize: 11,
                          color: theme.textSecondary,
                        ),
                        filled: true,
                        fillColor: theme.lavenderBubble,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: keyCtrl,
                            obscureText: true,
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 12,
                              color: theme.text,
                            ),
                            decoration: InputDecoration(
                              hintText: 'API Key / Bearer (optional)',
                              hintStyle: GoogleFonts.plusJakartaSans(
                                fontSize: 11,
                                color: theme.textSecondary,
                              ),
                              filled: true,
                              fillColor: theme.lavenderBubble,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 104,
                          child: DropdownButtonFormField<String>(
                            initialValue: draft.customApiMethod,
                            isExpanded: true,
                            isDense: true,
                            dropdownColor: theme.cardBg,
                            decoration: InputDecoration(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 12,
                              ),
                              filled: true,
                              fillColor: theme.lavenderBubble,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            items: const ['POST', 'GET']
                                .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) {
                                setModalState(() {
                                  draft = draft.copyWith(customApiMethod: v);
                                });
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    if (pingStatus != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        pingStatus!,
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 10.5,
                          color: theme.primary,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: BouncyTap(
                            key: const ValueKey('ir_api_test_btn'),
                            onTap: isTestingPing
                                ? null
                                : () async {
                                    setModalState(() {
                                      isTestingPing = true;
                                      pingStatus = 'Testing endpoint...';
                                    });
                                    final testCfg = draft.copyWith(
                                      customApiUrl: urlCtrl.text.trim(),
                                      customApiKey: keyCtrl.text.trim(),
                                    );
                                    final res = await _service
                                        .testCustomApiEndpoint(testCfg);
                                    if (!ctx.mounted) return;
                                    setModalState(() {
                                      isTestingPing = false;
                                      pingStatus = res.ok
                                          ? 'Connected (${res.statusCode}): ${res.preview}'
                                          : 'Failed (${res.statusCode ?? "ERR"}): ${res.preview}';
                                    });
                                  },
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              decoration: BoxDecoration(
                                color: theme.lavenderBubble,
                                borderRadius: BorderRadius.circular(13),
                                border: Border.all(color: theme.border),
                              ),
                              child: Center(
                                child: Text(
                                  'Test API',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: theme.text,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: BouncyTap(
                            key: const ValueKey('ir_api_save_btn'),
                            onTap: () async {
                              final navigator = Navigator.of(ctx);
                              final finalCfg = draft.copyWith(
                                customApiUrl: urlCtrl.text.trim(),
                                customApiKey: keyCtrl.text.trim(),
                              );
                              await _service.saveBackendConfig(finalCfg);
                              if (!mounted) return;
                              setState(() => _backendConfig = finalCfg);
                              if (ctx.mounted) {
                                navigator.pop();
                              }
                              _showToast('API settings saved');
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              decoration: BoxDecoration(
                                color: theme.primary,
                                borderRadius: BorderRadius.circular(13),
                              ),
                              child: Center(
                                child: Text(
                                  'Save Settings',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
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
            );
          },
        );
      },
    );
  }

  void _openSaveRemoteDialog() {
    final titleCtrl = TextEditingController(
      text: '${_activeProfile.brand} ${_activeProfile.category.shortLabel}',
    );
    String room = 'Living Room';
    showDialog(
      context: context,
      builder: (ctx) {
        final theme = widget.theme;
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            return AlertDialog(
              backgroundColor: theme.cardBg,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
              ),
              title: Text(
                'Save Remote',
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.w800,
                  color: theme.text,
                ),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: titleCtrl,
                    style: GoogleFonts.plusJakartaSans(color: theme.text),
                    decoration: const InputDecoration(labelText: 'Remote Name'),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: room,
                    dropdownColor: theme.cardBg,
                    decoration: const InputDecoration(labelText: 'Room'),
                    items: const [
                      'Living Room',
                      'Bedroom',
                      'Study',
                      'Office',
                      'Kitchen',
                    ].map((r) => DropdownMenuItem(value: r, child: Text(r))).toList(),
                    onChanged: (v) {
                      if (v != null) setDlgState(() => room = v);
                    },
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  key: const ValueKey('ir_confirm_save_btn'),
                  onPressed: () async {
                    final navigator = Navigator.of(ctx);
                    navigator.pop();
                    await _saveCurrentRemote(
                      room: room,
                      customTitle: titleCtrl.text.trim(),
                    );
                  },
                  child: const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _openImportCodeDialog() {
    final brandCtrl = TextEditingController(text: 'Custom Brand');
    final codeCtrl = TextEditingController();
    IrDeviceCategory cat = _selectedCategory;

    showDialog(
      context: context,
      builder: (ctx) {
        final theme = widget.theme;
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            return AlertDialog(
              backgroundColor: theme.cardBg,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
              ),
              title: Text(
                'Import IR Codes',
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.w800,
                  color: theme.text,
                ),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: brandCtrl,
                      style: GoogleFonts.plusJakartaSans(color: theme.text),
                      decoration: const InputDecoration(labelText: 'Brand Name'),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<IrDeviceCategory>(
                      initialValue: cat,
                      dropdownColor: theme.cardBg,
                      decoration: const InputDecoration(labelText: 'Device Type'),
                      items: IrDeviceCategory.values
                          .map((c) => DropdownMenuItem(value: c, child: Text(c.shortLabel)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setDlgState(() => cat = v);
                      },
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: codeCtrl,
                      maxLines: 4,
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 11.5,
                        color: theme.text,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Flipper .ir / Pronto Hex / CSV / JSON / Hex',
                        hintText: 'Power: 0x20DF10EF',
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () {
                    final parsed = IrRemoteService.parseCustomImport(
                      brand: brandCtrl.text.trim().isEmpty
                          ? 'Custom'
                          : brandCtrl.text.trim(),
                      modelName: 'Imported Remote',
                      category: cat,
                      rawPayload: codeCtrl.text,
                    );
                    if (parsed == null) {
                      _showToast('Could not parse IR codes', isError: true);
                      return;
                    }
                    Navigator.of(ctx).pop();
                    _openProfileInRemote(parsed);
                    _showToast('Imported ${parsed.buttons.length} keys');
                  },
                  child: const Text('Import'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // =========================================================================
  // UI HELPERS
  // =========================================================================

  Widget _remoteActionButton({
    required StationeryTheme theme,
    Key? buttonKey,
    required IrSignalButton? button,
    required String fallbackLabel,
    IconData? icon,
    Color? accent,
    bool fill = false,
    bool compact = false,
  }) {
    final enabled = button != null;
    final Color fg = fill
        ? Colors.white
        : (accent ?? (enabled ? theme.text : theme.textSecondary.withValues(alpha: 0.45)));
    final Color bg = fill && enabled
        ? (accent ?? theme.primary)
        : theme.lavenderBubble.withValues(alpha: enabled ? 1.0 : 0.45);

    return BouncyTap(
      key: buttonKey,
      onTap: enabled ? () => _blastButton(button) : null,
      child: Container(
        height: compact ? 42 : 48,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: fill && enabled
                ? (accent ?? theme.primary)
                : (accent?.withValues(alpha: 0.4) ?? theme.border),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: compact ? 15 : 18, color: fg),
              if (!compact) const SizedBox(width: 5),
            ],
            if (icon == null || !compact)
              Flexible(
                child: Text(
                  button?.label ?? fallbackLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: compact ? 11 : 12,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _rockerPill({
    required StationeryTheme theme,
    required String title,
    required Key upKey,
    required Key downKey,
    required IrSignalButton? upBtn,
    required IrSignalButton? downBtn,
    required IconData upIcon,
    required IconData downIcon,
  }) {
    return Container(
      width: 64,
      height: 152,
      decoration: BoxDecoration(
        color: theme.lavenderBubble,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: theme.border),
      ),
      child: Column(
        children: [
          Expanded(
            child: BouncyTap(
              key: upKey,
              onTap: upBtn != null ? () => _blastButton(upBtn) : null,
              child: Center(
                child: Icon(
                  upIcon,
                  size: 24,
                  color: upBtn != null
                      ? theme.text
                      : theme.textSecondary.withValues(alpha: 0.4),
                ),
              ),
            ),
          ),
          Text(
            title,
            style: GoogleFonts.jetBrainsMono(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              color: theme.textSecondary,
            ),
          ),
          Expanded(
            child: BouncyTap(
              key: downKey,
              onTap: downBtn != null ? () => _blastButton(downBtn) : null,
              child: Center(
                child: Icon(
                  downIcon,
                  size: 24,
                  color: downBtn != null
                      ? theme.text
                      : theme.textSecondary.withValues(alpha: 0.4),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _dPadCluster({
    required StationeryTheme theme,
    required IrSignalButton? up,
    required IrSignalButton? down,
    required IrSignalButton? left,
    required IrSignalButton? right,
    required IrSignalButton? ok,
  }) {
    return Container(
      width: 156,
      height: 156,
      decoration: BoxDecoration(
        color: theme.lavenderBubble,
        shape: BoxShape.circle,
        border: Border.all(color: theme.border, width: 1.3),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            top: 6,
            child: _dPadArrow(theme, up, Icons.keyboard_arrow_up_rounded),
          ),
          Positioned(
            bottom: 6,
            child: _dPadArrow(theme, down, Icons.keyboard_arrow_down_rounded),
          ),
          Positioned(
            left: 6,
            child: _dPadArrow(theme, left, Icons.keyboard_arrow_left_rounded),
          ),
          Positioned(
            right: 6,
            child: _dPadArrow(theme, right, Icons.keyboard_arrow_right_rounded),
          ),
          BouncyTap(
            key: const ValueKey('ir_btn_ok'),
            onTap: ok != null ? () => _blastButton(ok) : null,
            child: Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: ok != null ? theme.primary : theme.cardBg,
                shape: BoxShape.circle,
                border: Border.all(color: theme.border),
              ),
              child: Center(
                child: Text(
                  ok?.label ?? 'OK',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: ok != null ? Colors.white : theme.textSecondary,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _dPadArrow(StationeryTheme theme, IrSignalButton? btn, IconData icon) {
    return BouncyTap(
      onTap: btn != null ? () => _blastButton(btn) : null,
      child: SizedBox(
        width: 40,
        height: 40,
        child: Icon(
          icon,
          size: 26,
          color: btn != null
              ? theme.text
              : theme.textSecondary.withValues(alpha: 0.4),
        ),
      ),
    );
  }

  Widget _bigAcButton(StationeryTheme theme, IconData icon, String label) {
    return Container(
      height: 58,
      decoration: BoxDecoration(
        color: theme.lavenderBubble,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.border),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 22, color: theme.text),
          Text(
            label,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: theme.text,
            ),
          ),
        ],
      ),
    );
  }

  Widget _acTogglePill({
    required StationeryTheme theme,
    required String label,
    required bool active,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return BouncyTap(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: active ? theme.primary.withValues(alpha: 0.16) : theme.lavenderBubble,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: active ? theme.primary : theme.border),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 15,
              color: active ? theme.primary : theme.textSecondary,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: active ? theme.primary : theme.text,
              ),
            ),
          ],
        ),
      ),
    );
  }

  IconData _iconForCategory(IrDeviceCategory category) {
    switch (category) {
      case IrDeviceCategory.tv:
        return Icons.tv_rounded;
      case IrDeviceCategory.ac:
        return Icons.ac_unit_rounded;
      case IrDeviceCategory.stb:
        return Icons.router_rounded;
      case IrDeviceCategory.fan:
        return Icons.wind_power_rounded;
      case IrDeviceCategory.audio:
        return Icons.speaker_rounded;
      case IrDeviceCategory.projector:
        return Icons.videocam_rounded;
      case IrDeviceCategory.cameraLight:
        return Icons.lightbulb_rounded;
    }
  }
}
