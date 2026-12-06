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

/// ---------------------------------------------------------------------------
/// TOOLER IR REMOTE & UNIVERSAL HOME DEVICE CONTROLLER
/// ---------------------------------------------------------------------------
/// - First probes & syncs device hardware IR Blaster (ConsumerIrManager)
/// - Supports 7 home device categories & 55+ built-in Indian/global brands
/// - Multi-tier backend: Native IR Engine + Cloud IRDB API + Flipper-IRDB API +
///   Custom Wi-Fi IR Bridge / REST Webhook API + Universal Code Importer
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

  // 0: Remote Controller, 1: All Brands & Cloud API, 2: Pair & Sync Wizard
  int _activeTab = 0;

  IrHardwareStatus _hwStatus = const IrHardwareStatus();
  bool _isSyncingHw = true;
  String? _hwSelfTestBanner;

  IrBackendConfig _backendConfig = const IrBackendConfig();
  List<SavedIrRemote> _savedRemotes = [];

  // Active remote in controller tab
  late IrRemoteProfile _activeProfile;
  SavedIrRemote? _activeSavedRemote;
  IrAcState _acState = const IrAcState();
  bool _showNumpad = false;
  bool _showExtraKeys = false;

  // Last transmitted telemetry
  IrTransmitResult? _lastTxResult;
  bool _isBlasting = false;

  // Brands & Cloud explorer state
  IrDeviceCategory? _filterCategory;
  final TextEditingController _brandSearchCtrl = TextEditingController();
  String _brandSearch = '';
  bool _isSyncingCloud = false;
  String? _cloudStatusBanner;
  List<IrCloudEntry> _cloudMatches = [];
  bool _loadingCloudProfile = false;

  // Pair & Sync Wizard state
  IrDeviceCategory _wizardCategory = IrDeviceCategory.tv;
  String _wizardBrand = 'Samsung';
  int _wizardProfileIdx = 0;
  String _wizardRoom = 'Living Room';
  bool _wizardTested = false;

  StreamSubscription<Map<String, dynamic>>? _hwEventSub;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? IrRemoteService();
    WidgetsBinding.instance.addObserver(this);

    _ledPulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
    _scanCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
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
      if (ev['event'] == 'tx_complete') {
        _ledPulseCtrl.forward(from: 0.0);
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
    if (state == AppLifecycleState.resumed) {
      _syncHardware(runSelfTest: false);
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
    setState(() {
      _backendConfig = config;
      _savedRemotes = saved;
      _hwStatus = hw;
      _isSyncingHw = false;
      if (saved.isNotEmpty) {
        _activeSavedRemote = saved.first;
        _activeProfile = saved.first.profile;
        _acState = saved.first.acState;
      }
    });
  }

  Future<void> _syncHardware({bool runSelfTest = true}) async {
    SoundService().playClick();
    _scanCtrl.repeat();
    setState(() {
      _isSyncingHw = true;
      _hwSelfTestBanner = null;
    });

    final hw = await _service.syncHardware();
    String? testMsg;
    if (runSelfTest && hw.hasIrEmitter && hw.synced) {
      final test = await _service.runHardwareSelfTest();
      testMsg = test.detail;
      if (test.ok) {
        SoundService().playSuccess();
        _ledPulseCtrl.forward(from: 0.0);
      }
    }

    if (!mounted) return;
    _scanCtrl.stop();
    setState(() {
      _hwStatus = hw;
      _isSyncingHw = false;
      _hwSelfTestBanner = testMsg;
    });
  }

  void _refreshCloudMatchesLocal() {
    if (_service.cloudIndex.isEmpty) {
      _cloudMatches = const [];
      return;
    }
    _cloudMatches = _service.searchCloudIndex(
      _brandSearch,
      category: _filterCategory,
      limit: 40,
    );
  }

  Future<void> _syncCloudDatabases() async {
    SoundService().playClick();
    setState(() {
      _isSyncingCloud = true;
      _cloudStatusBanner = 'Connecting to Cloud IRDB & Flipper-IRDB APIs...';
    });

    final irdbRes = await _service.syncCloudIrdbIndex(forceRefresh: true);
    List<IrCloudEntry> flipperHits = const [];
    if (_backendConfig.flipperCloudEnabled && _brandSearch.isNotEmpty) {
      flipperHits = await _service.searchFlipperCloud(
        brandQuery: _brandSearch,
        category: _filterCategory ?? IrDeviceCategory.tv,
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
          ? '${irdbRes.message}${flipperHits.isNotEmpty ? " + ${flipperHits.length} Flipper .ir" : ""}'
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
      _showToast('Unable to download remote map for ${entry.brand}', isError: true);
      return;
    }
    SoundService().playSuccess();
    _selectProfile(profile, switchToRemoteTab: true);
    _showToast('Loaded ${profile.brand} (${profile.buttons.length} IR keys)');
  }

  void _selectProfile(
    IrRemoteProfile profile, {
    SavedIrRemote? savedRef,
    bool switchToRemoteTab = true,
  }) {
    setState(() {
      _activeProfile = profile;
      _activeSavedRemote = savedRef;
      _acState = savedRef?.acState ?? const IrAcState();
      _showNumpad = false;
      _showExtraKeys = profile.source != 'built_in';
      if (switchToRemoteTab) {
        _activeTab = 0;
      }
    });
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

  Future<void> _saveCurrentProfile({String room = 'Living Room', String customTitle = ''}) async {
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
    _showToast('Saved ${saved.displayTitle} to My Remotes');
  }

  Future<void> _deleteSavedRemote(SavedIrRemote item) async {
    SoundService().playClick();
    setState(() {
      _savedRemotes.removeWhere((r) => r.id == item.id);
      if (_activeSavedRemote?.id == item.id) {
        _activeSavedRemote = _savedRemotes.isNotEmpty ? _savedRemotes.first : null;
        if (_activeSavedRemote != null) {
          _activeProfile = _activeSavedRemote!.profile;
          _acState = _activeSavedRemote!.acState;
        }
      }
    });
    await _service.saveRemotes(_savedRemotes);
    _showToast('Removed ${item.displayTitle}');
  }

  void _cycleBrandProfile(int delta) {
    final siblingProfiles = IrRemoteCatalog.profilesForBrand(
      brand: _activeProfile.brand,
      category: _activeProfile.category,
    );
    if (siblingProfiles.length <= 1) return;
    SoundService().playClick();
    final curIdx = siblingProfiles.indexWhere((p) => p.id == _activeProfile.id);
    final nextIdx =
        ((curIdx < 0 ? 0 : curIdx) + delta) % siblingProfiles.length;
    final resolvedIdx = nextIdx < 0 ? siblingProfiles.length - 1 : nextIdx;
    _selectProfile(siblingProfiles[resolvedIdx], switchToRemoteTab: false);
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

    return Column(
      children: [
        // 1. Hardware IR Sensor Sync Banner + Backend Pill
        _buildHardwareSyncBanner(theme, isDark),
        const SizedBox(height: 12),

        // 2. Clean 3-Mode Tab Bar
        _buildTabBar(theme, isDark),
        const SizedBox(height: 12),

        // 3. Active Tab Content
        Expanded(
          child: IndexedStack(
            index: _activeTab,
            children: [
              _buildRemoteControllerTab(theme, isDark),
              _buildBrandsAndCloudTab(theme, isDark),
              _buildPairWizardTab(theme, isDark),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHardwareSyncBanner(StationeryTheme theme, bool isDark) {
    final bool hasIr = _hwStatus.hasIrEmitter && _hwStatus.synced;
    final Color statusColor = _isSyncingHw
        ? theme.primary
        : (hasIr ? const Color(0xFF10B981) : const Color(0xFFF59E0B));

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: statusColor.withValues(alpha: isDark ? 0.45 : 0.35),
          width: 1.3,
        ),
        boxShadow: [
          BoxShadow(
            color: statusColor.withValues(alpha: 0.08),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Animated IR LED Pulse Emitter Emblem
              AnimatedBuilder(
                animation: Listenable.merge([_ledPulseCtrl, _scanCtrl]),
                builder: (context, _) {
                  final pulse = _ledPulseCtrl.isAnimating
                      ? math.sin(_ledPulseCtrl.value * math.pi)
                      : (_isSyncingHw ? 0.5 + 0.5 * math.sin(_scanCtrl.value * math.pi * 2) : 0.0);
                  return Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.14 + pulse * 0.18),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: statusColor.withValues(alpha: 0.5 + pulse * 0.4),
                        width: 1.5,
                      ),
                    ),
                    child: Icon(
                      hasIr
                          ? Icons.settings_remote_rounded
                          : (_isSyncingHw
                              ? Icons.wifi_tethering_rounded
                              : Icons.sensors_off_rounded),
                      color: statusColor,
                      size: 21,
                    ),
                  );
                },
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            _isSyncingHw
                                ? 'SYNCING IR SENSOR...'
                                : (hasIr
                                    ? 'IR SENSOR SYNCED'
                                    : 'NO BUILT-IN IR SENSOR'),
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: statusColor,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        if (_hwStatus.carrierSummary.isNotEmpty && hasIr)
                          Flexible(
                            child: Text(
                              _hwStatus.carrierSummary,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.jetBrainsMono(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: theme.textSecondary,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      _hwSelfTestBanner ?? _hwStatus.statusMessage,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                        color: theme.text,
                      ),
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
                  key: const ValueKey('ir_sync_btn'),
                  onTap: _isSyncingHw ? null : () => _syncHardware(runSelfTest: true),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: theme.lavenderBubble,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: theme.border),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.sync_rounded,
                          size: 15,
                          color: theme.primary,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            hasIr ? 'Re-Sync & Test IR' : 'Sync IR Sensor',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11.5,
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
                  key: const ValueKey('ir_backend_btn'),
                  onTap: _openBackendSettingsSheet,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: theme.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: theme.primary.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.api_rounded,
                          size: 15,
                          color: theme.primary,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'API Backend (${_backendConfig.activeEngineCount})',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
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
    );
  }

  Widget _buildTabBar(StationeryTheme theme, bool isDark) {
    const tabs = [
      (idx: 0, label: 'Remote', icon: Icons.settings_remote_rounded, key: 'ir_tab_remote'),
      (idx: 1, label: 'Brands & Cloud', icon: Icons.cloud_sync_rounded, key: 'ir_tab_brands'),
      (idx: 2, label: 'Pair Wizard', icon: Icons.auto_fix_high_rounded, key: 'ir_tab_wizard'),
    ];

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.border),
      ),
      child: Row(
        children: tabs.map((t) {
          final active = _activeTab == t.idx;
          return Expanded(
            child: BouncyTap(
              key: ValueKey(t.key),
              onTap: () {
                SoundService().playClick();
                setState(() => _activeTab = t.idx);
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
                decoration: BoxDecoration(
                  color: active ? theme.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      t.icon,
                      size: 14,
                      color: active ? Colors.white : theme.textSecondary,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        t.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: active ? Colors.white : theme.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  // =========================================================================
  // TAB 1: ACTIVE REMOTE CONTROLLER PAD
  // =========================================================================

  Widget _buildRemoteControllerTab(StationeryTheme theme, bool isDark) {
    final siblingProfiles = IrRemoteCatalog.profilesForBrand(
      brand: _activeProfile.brand,
      category: _activeProfile.category,
    );

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        // Saved Remotes Horizontal Shelf
        if (_savedRemotes.isNotEmpty) ...[
          SizedBox(
            height: 38,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _savedRemotes.length + 1,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                if (index == _savedRemotes.length) {
                  return BouncyTap(
                    onTap: () {
                      SoundService().playClick();
                      setState(() => _activeTab = 2);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: theme.lavenderBubble,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: theme.border),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.add_rounded, size: 15, color: theme.primary),
                          const SizedBox(width: 4),
                          Text(
                            'Pair New',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: theme.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                final saved = _savedRemotes[index];
                final isSelected = _activeSavedRemote?.id == saved.id;
                return BouncyTap(
                  onTap: () {
                    SoundService().playClick();
                    _selectProfile(saved.profile, savedRef: saved);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? theme.primary.withValues(alpha: 0.14)
                          : theme.cardBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isSelected ? theme.primary : theme.border,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _iconForCategory(saved.profile.category),
                          size: 14,
                          color: isSelected ? theme.primary : theme.textSecondary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${saved.displayTitle} (${saved.roomLabel})',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: isSelected ? theme.primary : theme.text,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
        ],

        // Active Remote Profile Header Card
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: theme.cardBg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: theme.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: theme.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      _iconForCategory(_activeProfile.category),
                      color: theme.primary,
                      size: 20,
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
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: theme.text,
                          ),
                        ),
                        Text(
                          '${_activeProfile.modelName} • ${_activeProfile.primaryProtocol}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: theme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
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
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    )
                  else
                    IconButton(
                      onPressed: () => _deleteSavedRemote(_activeSavedRemote!),
                      icon: const Icon(Icons.delete_outline_rounded, size: 20),
                      color: theme.textSecondary,
                      tooltip: 'Remove Saved Remote',
                    ),
                ],
              ),
              if (siblingProfiles.length > 1) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Code Set:',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: theme.textSecondary,
                      ),
                    ),
                    BouncyTap(
                      onTap: () => _cycleBrandProfile(-1),
                      child: _miniPill(theme, 'Prev', Icons.chevron_left_rounded),
                    ),
                    Text(
                      '${_activeProfile.profileIndex} / ${siblingProfiles.length}',
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: theme.primary,
                      ),
                    ),
                    BouncyTap(
                      onTap: () => _cycleBrandProfile(1),
                      child: _miniPill(theme, 'Next Set', Icons.chevron_right_rounded),
                    ),
                    Text(
                      _sourceBadgeText(_activeProfile.source),
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: theme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Dynamic Remote Pad for Category
        _buildCategoryRemoteDeck(theme, isDark),

        const SizedBox(height: 12),

        // Live Signal Waveform & Telemetry Footer
        _buildSignalTelemetryCard(theme, isDark),
      ],
    );
  }

  Widget _buildCategoryRemoteDeck(StationeryTheme theme, bool isDark) {
    if (_activeProfile.category == IrDeviceCategory.ac) {
      return _buildAcRemoteDeck(theme, isDark);
    }
    if (_activeProfile.category == IrDeviceCategory.fan) {
      return _buildFanRemoteDeck(theme, isDark);
    }
    if (_activeProfile.category == IrDeviceCategory.cameraLight) {
      final hasColors = _activeProfile.buttonForRole('color_red') != null;
      return hasColors
          ? _buildLedRemoteDeck(theme, isDark)
          : _buildCameraRemoteDeck(theme, isDark);
    }
    return _buildUniversalMediaRemoteDeck(theme, isDark);
  }

  Widget _buildUniversalMediaRemoteDeck(StationeryTheme theme, bool isDark) {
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
          // Top Primary Row: Power, Input/Source, Mute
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

          // Middle Ergonomic Deck: Vol Rocker | Circular D-Pad | Ch Rocker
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

          // Navigation Utility Row: Back, Home, Menu, Exit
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

          // Media Playback Controls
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

          // Toggleable 0-9 Numpad & Extra Cloud Keys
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
                          Text(
                            _showNumpad ? 'Hide 123 Keypad' : 'Show 123 Keypad',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: _showNumpad ? theme.primary : theme.text,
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
                          Text(
                            'All Keys (${extraButtons.length})',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: _showExtraKeys ? theme.primary : theme.text,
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
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Extended Device Keys',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: theme.textSecondary,
                ),
              ),
            ),
            const SizedBox(height: 8),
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
          // Digital LCD Display Panel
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
                        isOn ? 'AC ACTIVE' : 'STANDBY',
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
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  children: [
                    if (_acState.swing) _statusTag(theme, 'SWING ON'),
                    if (_acState.eco) _statusTag(theme, 'ECO'),
                    if (_acState.sleep) _statusTag(theme, 'SLEEP'),
                    _statusTag(
                      theme,
                      _activeProfile.acFamily.isNotEmpty
                          ? _activeProfile.acFamily
                          : 'COOLIX',
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Power & Temp -/+ Steppers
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

          // Modes Row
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

          // Fan Speed Row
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

          // Swing / Eco / Sleep Toggles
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

  Widget _buildFanRemoteDeck(StationeryTheme theme, bool isDark) {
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
                'Speed Steps',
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

  Widget _buildLedRemoteDeck(StationeryTheme theme, bool isDark) {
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
                        button: b,
                        fallbackLabel: b.label,
                        accent: b.role == 'power'
                            ? const Color(0xFF10B981)
                            : (b.role == 'power_off' ? const Color(0xFFEF4444) : null),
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

  Widget _buildCameraRemoteDeck(StationeryTheme theme, bool isDark) {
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

  Widget _buildSignalTelemetryCard(StationeryTheme theme, bool isDark) {
    final tx = _lastTxResult;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.border),
      ),
      child: tx == null
          ? Row(
              children: [
                Icon(Icons.graphic_eq_rounded, size: 18, color: theme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Tap any remote button to encode & transmit real IR pulse waveforms.',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: theme.textSecondary,
                    ),
                  ),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      tx.transmitted
                          ? Icons.check_circle_rounded
                          : Icons.remove_red_eye_rounded,
                      size: 16,
                      color: tx.transmitted
                          ? const Color(0xFF10B981)
                          : const Color(0xFFF59E0B),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        tx.hardwareUsed && tx.transmitted
                            ? 'Blasted "${tx.buttonLabel}" via IR Sensor (${tx.txLatencyMs} ms)'
                            : (tx.apiDispatched
                                ? 'Sent "${tx.buttonLabel}" via API Bridge (HTTP ${tx.apiStatusCode ?? 200})'
                                : 'Encoded "${tx.buttonLabel}" (${tx.error ?? "Preview only"})'),
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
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
                const SizedBox(height: 6),
                Text(
                  'Protocol: ${tx.protocol}  ·  ${(tx.carrierHz / 1000).toStringAsFixed(0)} kHz  ·  Code: ${tx.hexCode}  ·  ${tx.pulseCount} pulses (${tx.totalDurationMs} ms)',
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: theme.textSecondary,
                  ),
                ),
                if (tx.patternPreview.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 18,
                    child: CustomPaint(
                      size: const Size(double.infinity, 18),
                      painter: _IrWaveformMiniPainter(
                        pulses: tx.patternPreview,
                        color: theme.primary,
                      ),
                    ),
                  ),
                ],
              ],
            ),
    );
  }

  // =========================================================================
  // TAB 2: ALL BRANDS & CLOUD IRDB / FLIPPER-IRDB EXPLORER
  // =========================================================================

  Widget _buildBrandsAndCloudTab(StationeryTheme theme, bool isDark) {
    final localMatches = IrRemoteCatalog.allProfiles.where((p) {
      if (_filterCategory != null && p.category != _filterCategory) return false;
      if (_brandSearch.isEmpty) return true;
      final q = _brandSearch.toLowerCase();
      return p.brand.toLowerCase().contains(q) ||
          p.modelName.toLowerCase().contains(q) ||
          p.category.label.toLowerCase().contains(q);
    }).toList();

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        // Search Input + Cloud Sync Trigger
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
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
                    hintText: 'Search brand (Samsung, Daikin, Tata Play, Atomberg...)',
                    hintStyle: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      color: theme.textSecondary,
                    ),
                  ),
                ),
              ),
              if (_brandSearch.isNotEmpty)
                IconButton(
                  onPressed: () => _brandSearchCtrl.clear(),
                  icon: const Icon(Icons.close_rounded, size: 18),
                  color: theme.textSecondary,
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Category Filter Chips
        SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _categoryChip(theme, null, 'All'),
              ...IrDeviceCategory.values
                  .map((c) => _categoryChip(theme, c, c.shortLabel)),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Cloud API Fetch Action Card
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.lavenderBubble,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: theme.border),
          ),
          child: Row(
            children: [
              Icon(Icons.cloud_download_rounded, color: theme.primary, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Cloud IRDB & Flipper-IRDB API',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: theme.text,
                      ),
                    ),
                    Text(
                      _cloudStatusBanner ??
                          (_service.cloudIndex.isEmpty
                              ? 'Fetch 2,500+ community device code files online'
                              : '${_service.cloudIndex.length} Cloud IRDB devices indexed & searchable'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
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
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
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
                          'Sync API',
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
          const SizedBox(height: 10),
          const LinearProgressIndicator(minHeight: 3),
        ],

        // Cloud Results Section
        if (_cloudMatches.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            'Cloud API Matches (${_cloudMatches.length})',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: theme.primary,
            ),
          ),
          const SizedBox(height: 8),
          ..._cloudMatches.map((entry) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: BouncyTap(
                onTap: () => _openCloudEntry(entry),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.cardBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: theme.primary.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _iconForCategory(entry.category),
                        color: theme.primary,
                        size: 19,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${entry.brand} · ${entry.deviceTypeLabel}',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: theme.text,
                              ),
                            ),
                            Text(
                              '${entry.title} · Source: ${entry.source.toUpperCase()}',
                              style: GoogleFonts.jetBrainsMono(
                                fontSize: 10,
                                color: theme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.download_for_offline_rounded,
                        color: theme.primary,
                        size: 20,
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        ],

        // Built-in Offline Profiles Section
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Built-in Instant Remotes (${localMatches.length})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: theme.text,
                ),
              ),
            ),
            const SizedBox(width: 8),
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
        ...localMatches.map((p) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: BouncyTap(
              onTap: () {
                SoundService().playClick();
                _selectProfile(p, switchToRemoteTab: true);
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
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: theme.text,
                            ),
                          ),
                          Text(
                            '${p.modelName} · ${p.primaryProtocol}',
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
      ],
    );
  }

  // =========================================================================
  // TAB 3: AUTO-SYNC & BRAND PAIRING WIZARD
  // =========================================================================

  Widget _buildPairWizardTab(StationeryTheme theme, bool isDark) {
    final brands = IrRemoteCatalog.brandsForCategory(_wizardCategory);
    if (!brands.contains(_wizardBrand) && brands.isNotEmpty) {
      _wizardBrand = brands.first;
      _wizardProfileIdx = 0;
    }
    final profiles = IrRemoteCatalog.profilesForBrand(
      brand: _wizardBrand,
      category: _wizardCategory,
    );
    final safeIdx = profiles.isEmpty
        ? 0
        : _wizardProfileIdx.clamp(0, profiles.length - 1);
    final candidate = profiles.isNotEmpty ? profiles[safeIdx] : null;

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: theme.cardBg,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: theme.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '1. Select Home Device Type',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: theme.text,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: IrDeviceCategory.values.map((cat) {
                  final sel = _wizardCategory == cat;
                  return BouncyTap(
                    onTap: () {
                      SoundService().playClick();
                      final bList = IrRemoteCatalog.brandsForCategory(cat);
                      setState(() {
                        _wizardCategory = cat;
                        _wizardBrand = bList.isNotEmpty ? bList.first : '';
                        _wizardProfileIdx = 0;
                        _wizardTested = false;
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: sel ? theme.primary : theme.lavenderBubble,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: sel ? theme.primary : theme.border,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _iconForCategory(cat),
                            size: 14,
                            color: sel ? Colors.white : theme.primary,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            cat.shortLabel,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11.5,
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
              Text(
                '2. Choose Brand',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: theme.text,
                ),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                key: ValueKey('wizard_brand_${_wizardCategory.name}'),
                initialValue: brands.contains(_wizardBrand) ? _wizardBrand : null,
                dropdownColor: theme.cardBg,
                decoration: InputDecoration(
                  filled: true,
                  fillColor: theme.lavenderBubble,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: theme.border),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                ),
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: theme.text,
                ),
                items: brands
                    .map((b) => DropdownMenuItem(value: b, child: Text(b)))
                    .toList(),
                onChanged: (val) {
                  if (val == null) return;
                  SoundService().playClick();
                  setState(() {
                    _wizardBrand = val;
                    _wizardProfileIdx = 0;
                    _wizardTested = false;
                  });
                },
              ),
              const SizedBox(height: 16),
              if (candidate != null) ...[
                Text(
                  '3. Point Phone IR Blaster & Test Power (${safeIdx + 1} of ${profiles.length})',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: theme.text,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  candidate.modelName,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: theme.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: BouncyTap(
                        key: const ValueKey('ir_wizard_test_power_btn'),
                        onTap: () async {
                          _selectProfile(candidate, switchToRemoteTab: false);
                          if (candidate.category == IrDeviceCategory.ac) {
                            await _blastAcUpdate(
                              const IrAcState(power: true, tempC: 24),
                              'Pair Power Test',
                            );
                          } else {
                            final pwr = candidate.buttonForRole('power') ??
                                candidate.buttons.first;
                            await _blastButton(pwr);
                          }
                          if (mounted) setState(() => _wizardTested = true);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEF4444),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.power_settings_new_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  'Test Power Signal',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (profiles.length > 1) ...[
                      const SizedBox(width: 10),
                      BouncyTap(
                        key: const ValueKey('ir_wizard_next_profile_btn'),
                        onTap: () {
                          SoundService().playClick();
                          setState(() {
                            _wizardProfileIdx =
                                (safeIdx + 1) % profiles.length;
                          });
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            color: theme.lavenderBubble,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: theme.border),
                          ),
                          child: Text(
                            'Try Next',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: theme.text,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  'Room Label',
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
                  children: [
                    'Living Room',
                    'Bedroom',
                    'Study',
                    'Office',
                    'Kitchen',
                  ].map((r) {
                    final sel = _wizardRoom == r;
                    return BouncyTap(
                      onTap: () => setState(() => _wizardRoom = r),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: sel
                              ? theme.primary.withValues(alpha: 0.16)
                              : theme.lavenderBubble,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: sel ? theme.primary : theme.border,
                          ),
                        ),
                        child: Text(
                          r,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: sel ? theme.primary : theme.text,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                BouncyTap(
                  key: const ValueKey('ir_wizard_save_btn'),
                  onTap: () async {
                    _selectProfile(candidate, switchToRemoteTab: true);
                    await _saveCurrentProfile(room: _wizardRoom);
                  },
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    decoration: BoxDecoration(
                      color: _wizardTested
                          ? const Color(0xFF10B981)
                          : theme.primary,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Center(
                      child: Text(
                        _wizardTested
                            ? 'It Responded! Save & Open Remote'
                            : 'Save & Use This Remote',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // =========================================================================
  // SHEETS & DIALOGS (API BACKEND SETTINGS, SAVE REMOTE, IMPORT CODE)
  // =========================================================================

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
                      'IR API & Backend Architecture',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: theme.text,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Configure native IR blaster relay, Cloud IRDB APIs & Wi-Fi IR Bridge endpoints.',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        color: theme.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 14),

                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        'Cloud IRDB CDN API (probonopd/irdb)',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: theme.text,
                        ),
                      ),
                      subtitle: Text(
                        'Thousands of TV, AC, STB, Projector & Audio CSV code sets',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11,
                          color: theme.textSecondary,
                        ),
                      ),
                      value: draft.cloudIrdbEnabled,
                      onChanged: (v) =>
                          setModalState(() => draft = draft.copyWith(cloudIrdbEnabled: v)),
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
                      subtitle: Text(
                        'Community .ir parsed & raw pulse waveforms by brand',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11,
                          color: theme.textSecondary,
                        ),
                      ),
                      value: draft.flipperCloudEnabled,
                      onChanged: (v) =>
                          setModalState(() => draft = draft.copyWith(flipperCloudEnabled: v)),
                    ),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        'Tactile Haptic Feedback on Blast',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: theme.text,
                        ),
                      ),
                      value: draft.hapticOnSend,
                      onChanged: (v) =>
                          setModalState(() => draft = draft.copyWith(hapticOnSend: v)),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Signal Relay Mode',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: theme.text,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: IrRelayMode.values.map((m) {
                        final sel = draft.relayMode == m;
                        return BouncyTap(
                          onTap: () =>
                              setModalState(() => draft = draft.copyWith(relayMode: m)),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: sel ? theme.primary : theme.lavenderBubble,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: sel ? theme.primary : theme.border,
                              ),
                            ),
                            child: Text(
                              m.label,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: sel ? Colors.white : theme.text,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Custom IR Bridge / Webhook API URL (HTTPS)',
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
                        hintText: 'https://your-ir-bridge.example/api/ir/send',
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
                          flex: 2,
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
                              _showToast('IR API & Backend settings saved');
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              decoration: BoxDecoration(
                                color: theme.primary,
                                borderRadius: BorderRadius.circular(13),
                              ),
                              child: Center(
                                child: Text(
                                  'Save Backend Setup',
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
                'Save to My Remotes',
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
                  onPressed: () async {
                    Navigator.of(ctx).pop();
                    await _saveCurrentProfile(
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
    IrDeviceCategory cat = IrDeviceCategory.tv;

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
                      decoration: const InputDecoration(labelText: 'Brand / Device Name'),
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
                      maxLines: 5,
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 11.5,
                        color: theme.text,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Paste Flipper .ir / Pronto Hex / IRDB CSV / JSON / Hex',
                        hintText: 'Power: 0x20DF10EF\nMute: 0x20DF906F',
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
                      modelName: 'Imported Custom Profile',
                      category: cat,
                      rawPayload: codeCtrl.text,
                    );
                    if (parsed == null) {
                      _showToast('Could not parse any IR buttons from input', isError: true);
                      return;
                    }
                    Navigator.of(ctx).pop();
                    _selectProfile(parsed, switchToRemoteTab: true);
                    _showToast('Imported ${parsed.buttons.length} IR keys!');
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
  // UI BUILDING BLOCKS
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

  Widget _statusTag(StationeryTheme theme, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: theme.border),
      ),
      child: Text(
        text,
        style: GoogleFonts.jetBrainsMono(
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: theme.text,
        ),
      ),
    );
  }

  Widget _miniPill(StationeryTheme theme, String text, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: theme.lavenderBubble,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: theme.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: theme.text),
          const SizedBox(width: 2),
          Text(
            text,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: theme.text,
            ),
          ),
        ],
      ),
    );
  }

  Widget _categoryChip(
    StationeryTheme theme,
    IrDeviceCategory? category,
    String label,
  ) {
    final sel = _filterCategory == category;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: BouncyTap(
        onTap: () {
          SoundService().playClick();
          setState(() {
            _filterCategory = category;
            _refreshCloudMatchesLocal();
          });
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: sel ? theme.primary : theme.cardBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: sel ? theme.primary : theme.border),
          ),
          child: Center(
            child: Text(
              label,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: sel ? Colors.white : theme.text,
              ),
            ),
          ),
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

  String _sourceBadgeText(String source) {
    switch (source) {
      case 'irdb_cloud':
        return 'CLOUD IRDB';
      case 'flipper_cloud':
        return 'FLIPPER IRDB';
      case 'custom_import':
        return 'IMPORTED';
      default:
        return 'OFFLINE DB';
    }
  }
}

class _IrWaveformMiniPainter extends CustomPainter {
  final List<int> pulses;
  final Color color;

  const _IrWaveformMiniPainter({
    required this.pulses,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (pulses.isEmpty) return;
    final totalUs = pulses.fold<int>(0, (a, b) => a + b).clamp(1, 10000000);
    final markPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final spacePaint = Paint()
      ..color = color.withValues(alpha: 0.18)
      ..style = PaintingStyle.fill;

    double x = 0.0;
    for (int i = 0; i < pulses.length; i++) {
      final w = ((pulses[i] / totalUs) * size.width).clamp(1.2, size.width);
      final isMark = i % 2 == 0;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            x,
            isMark ? 2.0 : size.height * 0.65,
            w,
            isMark ? size.height - 4.0 : size.height * 0.25,
          ),
          const Radius.circular(1.5),
        ),
        isMark ? markPaint : spacePaint,
      );
      x += w;
      if (x >= size.width) break;
    }
  }

  @override
  bool shouldRepaint(covariant _IrWaveformMiniPainter oldDelegate) =>
      oldDelegate.pulses != pulses || oldDelegate.color != color;
}
