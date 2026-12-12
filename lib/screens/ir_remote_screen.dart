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
import '../widgets_3d/ir_brand_badge.dart';

enum _IrScreenPhase {
  scanning,
  noIrWarning,
  ready,
}

/// ---------------------------------------------------------------------------
/// TOOLER UNIVERSAL REMOTE CONTROLLER (IR + USB OTG + WI-FI + BLUETOOTH + API)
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
  IrWifiStatus _wifiStatus = const IrWifiStatus();
  IrBluetoothStatus _btStatus = const IrBluetoothStatus();
  bool _isSyncingHw = true;
  bool _isConnectingOtg = false;

  IrBackendConfig _backendConfig = const IrBackendConfig();
  List<SavedIrRemote> _savedRemotes = [];

  // Active remote state
  IrDeviceCategory _selectedCategory = IrDeviceCategory.tv;
  late IrRemoteProfile _activeProfile;
  SavedIrRemote? _activeSavedRemote;
  IrAcState _acState = const IrAcState();
  bool _showNumpad = false;
  bool _showExtraKeys = false;
  int? _activeFanSpeed;
  String? _activeLedColorRole;

  // Tactile press feedback tracking (shows which button/icon was clicked)
  String? _lastPressedKeyId;
  Timer? _pressFlashTimer;
  Timer? _repeatHoldTimer;
  bool _muteVisualActive = false;
  bool _playVisualPaused = false;

  // Last transmitted result
  IrTransmitResult? _lastTxResult;
  bool _isBlasting = false;

  // Brand search & Cloud IRDB / Flipper-IRDB state
  final TextEditingController _brandSearchCtrl = TextEditingController();
  String _brandSearch = '';
  bool _isSyncingCloud = false;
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
      duration: const Duration(milliseconds: 520),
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
    _pressFlashTimer?.cancel();
    _repeatHoldTimer?.cancel();
    _brandSearchCtrl.dispose();
    _ledPulseCtrl.dispose();
    _scanCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _phase != _IrScreenPhase.scanning) {
      _syncHardware(openOnSuccess: _phase == _IrScreenPhase.noIrWarning);
      _refreshWirelessStatuses();
    }
  }

  Future<void> _bootstrap() async {
    final configFuture = _service.loadBackendConfig();
    final savedFuture = _service.loadSavedRemotes();
    final hwFuture = _service.syncHardware();
    final wifiFuture = _service.getWifiStatus();
    final btFuture = _service.getBluetoothStatus();

    final config = await configFuture;
    final saved = await savedFuture;
    final hw = await hwFuture;
    final wifi = await wifiFuture;
    final bt = await btFuture;

    if (!mounted) return;
    _scanCtrl.stop();

    final bool hasHardware = hw.hasIrEmitter && hw.synced;
    final bool hasWirelessReady =
        (config.controlTransport == IrControlTransport.wifi &&
            config.hasActiveWifiDevice) ||
        (config.controlTransport == IrControlTransport.bluetooth &&
            (bt.isConnected || config.hasActiveBluetoothDevice));

    setState(() {
      _backendConfig = config;
      _savedRemotes = saved;
      _hwStatus = hw;
      _wifiStatus = wifi;
      _btStatus = bt;
      _isSyncingHw = false;
      _phase = (hasHardware || hasWirelessReady)
          ? _IrScreenPhase.ready
          : _IrScreenPhase.noIrWarning;
      if (saved.isNotEmpty) {
        _activeSavedRemote = saved.first;
        _activeProfile = saved.first.profile;
        _acState = saved.first.acState;
        _selectedCategory = saved.first.profile.category;
      }
    });
  }

  Future<void> _refreshWirelessStatuses() async {
    final wifi = await _service.getWifiStatus();
    final bt = await _service.getBluetoothStatus();
    if (!mounted) return;
    setState(() {
      _wifiStatus = wifi;
      _btStatus = bt;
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
      _showToast('OTG IR connected (${perm.productName})');
    } else {
      _showToast(perm.error ?? 'USB OTG permission denied', isError: true);
    }
  }

  void _continueWithoutIr([IrControlTransport? transport]) {
    SoundService().playClick();
    _scanCtrl.stop();
    if (transport != null) {
      final nextCfg = _backendConfig.copyWith(controlTransport: transport);
      unawaited(_service.saveBackendConfig(nextCfg));
      setState(() {
        _backendConfig = nextCfg;
        _phase = _IrScreenPhase.ready;
      });
      if (transport == IrControlTransport.wifi) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _openWifiControlSheet();
        });
      } else if (transport == IrControlTransport.bluetooth) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _openBluetoothControlSheet();
        });
      } else if (transport == IrControlTransport.api) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _openBackendSettingsSheet();
        });
      }
    } else {
      setState(() => _phase = _IrScreenPhase.ready);
    }
  }

  Future<void> _setTransportMode(IrControlTransport mode) async {
    SoundService().playClick();
    final nextCfg = _backendConfig.copyWith(controlTransport: mode);
    setState(() => _backendConfig = nextCfg);
    await _service.saveBackendConfig(nextCfg);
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
    setState(() => _isSyncingCloud = true);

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
    });
    if (irdbRes.ok) {
      _showToast('${irdbRes.totalEntries} online remotes synced');
    } else {
      _showToast(irdbRes.message, isError: true);
    }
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
      _showToast('Unable to load ${entry.brand}', isError: true);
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
      _lastPressedKeyId = null;
      _activeFanSpeed = null;
      _activeLedColorRole = null;
      _muteVisualActive = false;
      _playVisualPaused = false;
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
    _showToast('Set ${nextIdx + 1}/${siblings.length}');
  }

  void _markButtonPressed(String keyId, {String? role}) {
    _pressFlashTimer?.cancel();
    setState(() {
      _lastPressedKeyId = keyId;
      if (role == 'mute') {
        _muteVisualActive = !_muteVisualActive;
      } else if (role == 'play' || role == 'pause') {
        _playVisualPaused = !_playVisualPaused;
      } else if (role != null && role.startsWith('speed_')) {
        _activeFanSpeed = int.tryParse(role.split('_').last);
      } else if (role != null && role.startsWith('color_')) {
        _activeLedColorRole = role;
      }
    });
    _pressFlashTimer = Timer(const Duration(milliseconds: 680), () {
      if (mounted && _lastPressedKeyId == keyId) {
        setState(() => _lastPressedKeyId = null);
      }
    });
  }

  Future<void> _blastButton(IrSignalButton button, {String? keyId}) async {
    SoundService().playKey();
    if (_backendConfig.hapticOnSend) {
      HapticFeedback.lightImpact();
    }
    _markButtonPressed(keyId ?? button.id, role: button.role);
    _ledPulseCtrl.forward(from: 0.0);
    setState(() => _isBlasting = true);

    final res = await _service.transmitButton(
      profile: _activeProfile,
      button: button,
      config: _backendConfig,
    );

    if (!mounted) return;
    final latestCfg = await _service.loadBackendConfig();
    if (!mounted) return;
    setState(() {
      _isBlasting = false;
      _lastTxResult = res;
      _backendConfig = latestCfg;
    });
    await _incrementSavedBlastStats();
  }

  Future<void> _blastAcUpdate(
    IrAcState nextState,
    String actionLabel, {
    required String keyId,
  }) async {
    SoundService().playKey();
    if (_backendConfig.hapticOnSend) {
      HapticFeedback.lightImpact();
    }
    _markButtonPressed(keyId);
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

  void _startRepeatableHold(IrSignalButton button, String keyId) {
    _repeatHoldTimer?.cancel();
    _repeatHoldTimer = Timer.periodic(const Duration(milliseconds: 280), (_) {
      if (!mounted) {
        _repeatHoldTimer?.cancel();
        return;
      }
      _blastButton(button, keyId: keyId);
    });
  }

  void _stopRepeatableHold() {
    _repeatHoldTimer?.cancel();
    _repeatHoldTimer = null;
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
        return _showingRemotePad
            ? _buildRemotePadView(theme, isDark)
            : _buildDeviceAndBrandHome(theme, isDark);
    }
  }

  // -------------------------------------------------------------------------
  // 1. SCANNING GATE (Zero caption)
  // -------------------------------------------------------------------------
  Widget _buildScanningGate(StationeryTheme theme) {
    return Center(
      key: const ValueKey('ir_scanning_view'),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 34),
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
                final scale =
                    1.0 + 0.10 * math.sin(_scanCtrl.value * math.pi * 2);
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
            const SizedBox(height: 16),
            Text(
              'Finding IR Sensor...',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: theme.text,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // 2. UPGRADED SMART HARDWARE WARNING GATE (OTG + Wi-Fi + Bluetooth + Continue)
  // -------------------------------------------------------------------------
  Widget _buildNoIrWarningView(StationeryTheme theme, bool isDark) {
    const warnColor = Color(0xFFF59E0B);
    final otgDevices = _hwStatus.otgDevices;

    return Center(
      key: const ValueKey('ir_warning_view'),
      child: SingleChildScrollView(
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: theme.cardBg,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(
              color: warnColor.withValues(alpha: isDark ? 0.45 : 0.40),
              width: 1.4,
            ),
            boxShadow: [
              BoxShadow(
                color: warnColor.withValues(alpha: isDark ? 0.08 : 0.06),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Clean dual-halo sensor warning badge
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: warnColor.withValues(alpha: 0.10),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: warnColor.withValues(alpha: 0.28),
                    width: 1.5,
                  ),
                ),
                child: Center(
                  child: Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: warnColor.withValues(alpha: 0.18),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.sensors_off_rounded,
                      color: warnColor,
                      size: 28,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'No IR Sensor Found',
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 18.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                  color: theme.text,
                ),
              ),
              const SizedBox(height: 18),

              // USB OTG Dongle Card (Clean, Zero Captions)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.lavenderBubble,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: theme.border),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: theme.primary.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Icons.usb_rounded,
                            size: 18,
                            color: theme.primary,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            otgDevices.isEmpty ? 'USB OTG IR' : 'USB OTG Ready',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: theme.text,
                            ),
                          ),
                        ),
                        BouncyTap(
                          key: const ValueKey('ir_warning_otg_btn'),
                          onTap: _isSyncingHw
                              ? null
                              : () => _syncHardware(openOnSuccess: true),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: theme.cardBg,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: theme.border),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.sync_rounded,
                                  size: 14,
                                  color: theme.primary,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  _isSyncingHw ? 'Scanning' : 'Scan OTG',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: theme.text,
                                  ),
                                ),
                              ],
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
                          padding: const EdgeInsets.only(top: 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  dev.productName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: theme.text,
                                  ),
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
                                      fontWeight: FontWeight.w800,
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
                  ],
                ),
              ),
              const SizedBox(height: 10),

              // Quick Wi-Fi, Bluetooth & API Alternatives (Live Status Dots, Zero Captions)
              Row(
                children: [
                  Expanded(
                    child: _warningTransportTile(
                      theme: theme,
                      tileKey: const ValueKey('ir_warning_wifi_btn'),
                      icon: Icons.wifi_rounded,
                      label: 'Wi-Fi',
                      ready: _wifiStatus.connected ||
                          _backendConfig.hasActiveWifiDevice,
                      onTap: () =>
                          _continueWithoutIr(IrControlTransport.wifi),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _warningTransportTile(
                      theme: theme,
                      tileKey: const ValueKey('ir_warning_bt_btn'),
                      icon: Icons.bluetooth_rounded,
                      label: 'Bluetooth',
                      ready: _btStatus.isConnected ||
                          _backendConfig.hasActiveBluetoothDevice,
                      onTap: () =>
                          _continueWithoutIr(IrControlTransport.bluetooth),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _warningTransportTile(
                      theme: theme,
                      tileKey: const ValueKey('ir_warning_api_btn'),
                      icon: Icons.api_rounded,
                      label: 'API',
                      ready: _backendConfig.hasCustomApi,
                      onTap: () =>
                          _continueWithoutIr(IrControlTransport.api),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Continue Button
              SizedBox(
                width: double.infinity,
                child: BouncyTap(
                  key: const ValueKey('ir_warning_continue_btn'),
                  onTap: () => _continueWithoutIr(),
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
                          fontSize: 14.5,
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

  Widget _warningTransportTile({
    required StationeryTheme theme,
    required Key tileKey,
    required IconData icon,
    required String label,
    required bool ready,
    required VoidCallback onTap,
  }) {
    const readyGreen = Color(0xFF10B981);
    return BouncyTap(
      key: tileKey,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
        decoration: BoxDecoration(
          color: theme.lavenderBubble,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(
            color: ready ? readyGreen.withValues(alpha: 0.48) : theme.border,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(
                  icon,
                  size: 16.5,
                  color: ready ? readyGreen : theme.primary,
                ),
                if (ready)
                  Positioned(
                    right: -3,
                    top: -2,
                    child: Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: readyGreen,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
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

  // -------------------------------------------------------------------------
  // 3A. DEVICE & BRAND HOME (Top OTG/API Bar Removed, Zero Captions)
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
        // 1. Saved Remotes Shelf (Zero Captions)
        if (_savedRemotes.isNotEmpty) ...[
          Text(
            'Saved Remotes',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: theme.text,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 54,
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
                      horizontal: 11,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: theme.cardBg,
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: theme.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IrBrandBadge(
                          brand: saved.profile.brand,
                          size: 30,
                          borderRadius: 9,
                        ),
                        const SizedBox(width: 9),
                        Text(
                          saved.displayTitle,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: theme.text,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 14),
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
                    hintText: 'Search brand...',
                    hintStyle: GoogleFonts.plusJakartaSans(
                      fontSize: 12.5,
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
        const SizedBox(height: 14),

        // 3. Search Results OR Device Categories + Control Hub + Brand Grid
        if (isSearching) ...[
          Text(
            'Results (${searchProfiles.length})',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: theme.text,
            ),
          ),
          const SizedBox(height: 8),
          if (searchProfiles.isEmpty)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: theme.cardBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: theme.border),
              ),
              child: Row(
                children: [
                  Icon(Icons.search_off_rounded,
                      size: 18, color: theme.textSecondary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'No offline match',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: theme.textSecondary,
                      ),
                    ),
                  ),
                ],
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
                      children: [
                        IrBrandBadge(
                          brand: p.brand,
                          size: 36,
                          borderRadius: 10,
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Text(
                            p.brand,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: theme.text,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: theme.lavenderBubble,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            p.category.shortLabel,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: theme.primary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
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
            childAspectRatio: 0.98,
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
          const SizedBox(height: 14),

          // Unified Control Transports Row: IR/OTG | Wi-Fi | Bluetooth | API
          _buildControlModesGrid(theme),
          const SizedBox(height: 16),

          // Brands Header
          Row(
            children: [
              Expanded(
                child: Text(
                  '${_selectedCategory.shortLabel} Brands',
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
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: theme.lavenderBubble,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: theme.border),
                  ),
                  child: Text(
                    '+ Import',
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
          const SizedBox(height: 8),

          // Brand Grid with Authentic Badges, Brand Tint & Zero Extra Captions
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: brandsForCat.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 9,
              crossAxisSpacing: 9,
              childAspectRatio: 2.75,
            ),
            itemBuilder: (context, index) {
              final brand = brandsForCat[index];
              final style = IrBrandBadge.styleForBrand(brand);
              return BouncyTap(
                key: ValueKey('ir_brand_card_$index'),
                onTap: () => _openBrand(brand, _selectedCategory),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [
                        style.bg.withValues(alpha: isDark ? 0.14 : 0.08),
                        theme.cardBg,
                      ],
                    ),
                    borderRadius: BorderRadius.circular(17),
                    border: Border.all(
                      color: style.bg.withValues(alpha: isDark ? 0.42 : 0.24),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(11),
                          boxShadow: [
                            BoxShadow(
                              color: style.bg.withValues(
                                alpha: isDark ? 0.28 : 0.16,
                              ),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: IrBrandBadge(
                          brand: brand,
                          size: 36,
                          borderRadius: 11,
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          brand,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12.2,
                            fontWeight: FontWeight.w800,
                            height: 1.15,
                            color: theme.text,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: theme.textSecondary.withValues(alpha: 0.65),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],

        // Cloud IRDB Sync Bar (Clean, Zero Captions)
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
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
                child: Text(
                  _service.cloudIndex.isEmpty
                      ? 'Cloud IRDB'
                      : 'Cloud IRDB (${_service.cloudIndex.length})',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: theme.text,
                  ),
                ),
              ),
              BouncyTap(
                key: const ValueKey('ir_cloud_sync_btn'),
                onTap: _isSyncingCloud ? null : _syncCloudDatabases,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: theme.primary,
                    borderRadius: BorderRadius.circular(10),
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
          const SizedBox(height: 10),
          ..._cloudMatches.map((entry) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: BouncyTap(
                onTap: () => _openCloudEntry(entry),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: theme.cardBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: theme.primary.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    children: [
                      IrBrandBadge(
                        brand: entry.brand,
                        size: 30,
                        borderRadius: 9,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '${entry.brand} · ${entry.title}',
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

  Widget _buildControlModesGrid(StationeryTheme theme) {
    final bool irReady = _hwStatus.hasIrEmitter && _hwStatus.synced;
    final bool wifiReady = _backendConfig.hasActiveWifiDevice;
    final bool btReady =
        _btStatus.isConnected || _backendConfig.hasActiveBluetoothDevice;
    final bool apiReady = _backendConfig.hasCustomApi;
    final mode = _backendConfig.controlTransport;

    return Row(
      children: [
        Expanded(
          child: _controlChipTile(
            theme: theme,
            chipKey: const ValueKey('ir_sync_btn'),
            icon: _hwStatus.hasOtgDongle
                ? Icons.usb_rounded
                : Icons.settings_remote_rounded,
            label: _hwStatus.hasOtgDongle ? 'OTG' : 'IR',
            connected: irReady,
            selected: mode == IrControlTransport.irBlaster,
            onTap: _openOtgAndHardwareSheet,
          ),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: _controlChipTile(
            theme: theme,
            chipKey: const ValueKey('ir_wifi_btn'),
            icon: Icons.wifi_rounded,
            label: 'Wi-Fi',
            connected: wifiReady,
            selected: mode == IrControlTransport.wifi,
            onTap: _openWifiControlSheet,
          ),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: _controlChipTile(
            theme: theme,
            chipKey: const ValueKey('ir_bt_btn'),
            icon: Icons.bluetooth_rounded,
            label: 'Bluetooth',
            connected: btReady,
            selected: mode == IrControlTransport.bluetooth,
            onTap: _openBluetoothControlSheet,
          ),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: _controlChipTile(
            theme: theme,
            chipKey: const ValueKey('ir_backend_btn'),
            icon: Icons.api_rounded,
            label: 'API',
            connected: apiReady,
            selected: mode == IrControlTransport.api,
            onTap: _openBackendSettingsSheet,
          ),
        ),
      ],
    );
  }

  Widget _controlChipTile({
    required StationeryTheme theme,
    required Key chipKey,
    required IconData icon,
    required String label,
    required bool connected,
    required bool selected,
    required VoidCallback onTap,
  }) {
    const activeGreen = Color(0xFF10B981);
    return BouncyTap(
      key: chipKey,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? theme.primary.withValues(alpha: 0.14)
              : theme.cardBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? theme.primary
                : (connected ? activeGreen.withValues(alpha: 0.5) : theme.border),
            width: selected ? 1.4 : 1.1,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(
                  icon,
                  size: 19,
                  color: selected
                      ? theme.primary
                      : (connected ? activeGreen : theme.text),
                ),
                if (connected)
                  Positioned(
                    right: -4,
                    top: -3,
                    child: Container(
                      width: 7,
                      height: 7,
                      decoration: const BoxDecoration(
                        color: activeGreen,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: selected ? theme.primary : theme.text,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // 3B. SCULPTED REMOTE PAD VIEW (Zero Captions, Tactile Press Icon Feedback)
  // -------------------------------------------------------------------------
  Widget _buildRemotePadView(StationeryTheme theme, bool isDark) {
    final siblings = IrRemoteCatalog.profilesForBrand(
      brand: _activeProfile.brand,
      category: _activeProfile.category,
    );

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        // Clean Remote Navigation Header (Zero Subtitle Caption)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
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
              IrBrandBadge(
                brand: _activeProfile.brand,
                size: 32,
                borderRadius: 9,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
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
                      'Set ${_activeProfile.profileIndex}/${siblings.length}',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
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
                        fontWeight: FontWeight.w800,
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
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Inline Transport Switcher Bar (Auto / IR / Wi-Fi / BT / API)
        _buildRemoteTransportBar(theme),
        const SizedBox(height: 10),

        // Sculpted Category Remote Chassis with Top IR Emitter LED
        _buildCategoryRemoteDeck(theme, isDark),

        // Compact Signal Confirmation Pill (shown ONLY after user sends a key)
        if (_lastTxResult != null) ...[
          const SizedBox(height: 10),
          _buildSignalConfirmationPill(theme, _lastTxResult!),
        ],
      ],
    );
  }

  Widget _buildRemoteTransportBar(StationeryTheme theme) {
    final activeMode = _backendConfig.controlTransport;
    return Row(
      children: IrControlTransport.values.map((m) {
        final sel = activeMode == m;
        final IconData icon = switch (m) {
          IrControlTransport.auto => Icons.auto_awesome_rounded,
          IrControlTransport.irBlaster => Icons.settings_remote_rounded,
          IrControlTransport.wifi => Icons.wifi_rounded,
          IrControlTransport.bluetooth => Icons.bluetooth_rounded,
          IrControlTransport.api => Icons.api_rounded,
        };
        return Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2.5),
            child: BouncyTap(
              key: ValueKey('ir_mode_${m.name}'),
              onTap: () {
                if (m == IrControlTransport.wifi &&
                    !_backendConfig.hasActiveWifiDevice) {
                  _setTransportMode(m);
                  _openWifiControlSheet();
                } else if (m == IrControlTransport.bluetooth &&
                    !_btStatus.isConnected &&
                    !_backendConfig.hasActiveBluetoothDevice) {
                  _setTransportMode(m);
                  _openBluetoothControlSheet();
                } else if (m == IrControlTransport.api &&
                    !_backendConfig.hasCustomApi) {
                  _setTransportMode(m);
                  _openBackendSettingsSheet();
                } else {
                  _setTransportMode(m);
                }
              },
              onLongPress: () {
                if (m == IrControlTransport.wifi) _openWifiControlSheet();
                if (m == IrControlTransport.bluetooth) _openBluetoothControlSheet();
                if (m == IrControlTransport.api) _openBackendSettingsSheet();
                if (m == IrControlTransport.irBlaster) _openOtgAndHardwareSheet();
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(vertical: 7),
                decoration: BoxDecoration(
                  color: sel ? theme.primary : theme.cardBg,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(
                    color: sel ? theme.primary : theme.border,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      icon,
                      size: 13.5,
                      color: sel ? Colors.white : theme.textSecondary,
                    ),
                    const SizedBox(width: 3),
                    Flexible(
                      child: Text(
                        m.shortLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: sel ? Colors.white : theme.text,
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

  Widget _buildRemoteChassisHeader(StationeryTheme theme) {
    final bool isDark = theme.isDark;
    final activeMode = _backendConfig.controlTransport;
    final IconData transportIcon = switch (activeMode) {
      IrControlTransport.auto => Icons.auto_awesome_rounded,
      IrControlTransport.irBlaster => _hwStatus.hasOtgDongle
          ? Icons.usb_rounded
          : Icons.settings_remote_rounded,
      IrControlTransport.wifi => Icons.wifi_rounded,
      IrControlTransport.bluetooth => Icons.bluetooth_rounded,
      IrControlTransport.api => Icons.api_rounded,
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          const SizedBox(width: 28),
          Expanded(
            child: Center(
              child: AnimatedBuilder(
                animation: _ledPulseCtrl,
                builder: (context, _) {
                  final double pulse = _ledPulseCtrl.isAnimating
                      ? math.sin(_ledPulseCtrl.value * math.pi)
                      : 0.0;
                  final Color ledColor = _lastTxResult?.ok == true
                      ? const Color(0xFF10B981)
                      : theme.primary;
                  return Container(
                    width: 48,
                    height: 7,
                    decoration: BoxDecoration(
                      color: pulse > 0.05
                          ? ledColor
                          : (isDark
                              ? Colors.white.withValues(alpha: 0.14)
                              : theme.border),
                      borderRadius: BorderRadius.circular(99),
                      boxShadow: pulse > 0.05
                          ? [
                              BoxShadow(
                                color: ledColor.withValues(alpha: 0.85 * pulse),
                                blurRadius: 12 * pulse,
                                spreadRadius: 2 * pulse,
                              ),
                            ]
                          : null,
                    ),
                  );
                },
              ),
            ),
          ),
          Container(
            width: 28,
            height: 24,
            decoration: BoxDecoration(
              color: theme.lavenderBubble,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: theme.border),
            ),
            child: Icon(
              transportIcon,
              size: 13.5,
              color: theme.primary,
            ),
          ),
        ],
      ),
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
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: theme.border, width: 1.3),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: theme.isDark ? 0.35 : 0.06),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        children: [
          _buildRemoteChassisHeader(theme),

          // Top Action Row: Power, Source, Mute
          Row(
            children: [
              Expanded(
                child: _remoteActionButton(
                  theme: theme,
                  buttonKey: const ValueKey('ir_btn_power'),
                  keyId: 'key_power',
                  button: pwr,
                  fallbackLabel: 'Power',
                  icon: Icons.power_settings_new_rounded,
                  pressedIcon: Icons.bolt_rounded,
                  accent: const Color(0xFFEF4444),
                  fill: true,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _remoteActionButton(
                  theme: theme,
                  buttonKey: const ValueKey('ir_btn_input'),
                  keyId: 'key_input',
                  button: input,
                  fallbackLabel: 'Source',
                  icon: Icons.input_rounded,
                  pressedIcon: Icons.settings_input_hdmi_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _remoteActionButton(
                  theme: theme,
                  buttonKey: const ValueKey('ir_btn_mute'),
                  keyId: 'key_mute',
                  button: mute,
                  fallbackLabel: 'Mute',
                  icon: _muteVisualActive
                      ? Icons.volume_off_rounded
                      : Icons.volume_mute_rounded,
                  pressedIcon: Icons.volume_off_rounded,
                  accent: _muteVisualActive ? const Color(0xFFF59E0B) : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Hero Cluster: VOL Rocker | Sculpted D-Pad | CH Rocker
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _rockerPill(
                theme: theme,
                title: 'VOL',
                upKey: const ValueKey('ir_btn_vol_up'),
                downKey: const ValueKey('ir_btn_vol_down'),
                upId: 'key_vol_up',
                downId: 'key_vol_down',
                upBtn: volUp,
                downBtn: volDown,
                upIcon: Icons.add_rounded,
                upPressedIcon: Icons.volume_up_rounded,
                downIcon: Icons.remove_rounded,
                downPressedIcon: Icons.volume_down_rounded,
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
                upId: 'key_ch_up',
                downId: 'key_ch_down',
                upBtn: chUp,
                downBtn: chDown,
                upIcon: Icons.keyboard_arrow_up_rounded,
                upPressedIcon: Icons.keyboard_double_arrow_up_rounded,
                downIcon: Icons.keyboard_arrow_down_rounded,
                downPressedIcon: Icons.keyboard_double_arrow_down_rounded,
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Navigation row: Back, Home, Menu, Exit
          Row(
            children: [
              Expanded(
                child: _remoteActionButton(
                  theme: theme,
                  keyId: 'key_back',
                  button: back,
                  fallbackLabel: 'Back',
                  icon: Icons.arrow_back_rounded,
                  pressedIcon: Icons.reply_rounded,
                  compact: true,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _remoteActionButton(
                  theme: theme,
                  keyId: 'key_home',
                  button: home,
                  fallbackLabel: 'Home',
                  icon: Icons.home_outlined,
                  pressedIcon: Icons.home_rounded,
                  compact: true,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _remoteActionButton(
                  theme: theme,
                  keyId: 'key_menu',
                  button: menu,
                  fallbackLabel: 'Menu',
                  icon: Icons.menu_rounded,
                  pressedIcon: Icons.menu_open_rounded,
                  compact: true,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _remoteActionButton(
                  theme: theme,
                  keyId: 'key_exit',
                  button: exit,
                  fallbackLabel: 'Exit',
                  icon: Icons.close_rounded,
                  pressedIcon: Icons.cancel_rounded,
                  compact: true,
                ),
              ),
            ],
          ),

          if (prev != null || play != null || pause != null || next != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                if (prev != null)
                  Expanded(
                    child: _remoteActionButton(
                      theme: theme,
                      keyId: 'key_prev',
                      button: prev,
                      fallbackLabel: 'Prev',
                      icon: Icons.skip_previous_rounded,
                      pressedIcon: Icons.fast_rewind_rounded,
                      compact: true,
                    ),
                  ),
                if (prev != null) const SizedBox(width: 8),
                if (play != null)
                  Expanded(
                    child: _remoteActionButton(
                      theme: theme,
                      keyId: 'key_play',
                      button: play,
                      fallbackLabel: 'Play',
                      icon: _playVisualPaused
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      pressedIcon: Icons.play_circle_filled_rounded,
                      compact: true,
                    ),
                  ),
                if (play != null && pause != null) const SizedBox(width: 8),
                if (pause != null)
                  Expanded(
                    child: _remoteActionButton(
                      theme: theme,
                      keyId: 'key_pause',
                      button: pause,
                      fallbackLabel: 'Pause',
                      icon: Icons.pause_rounded,
                      pressedIcon: Icons.pause_circle_filled_rounded,
                      compact: true,
                    ),
                  ),
                if (next != null) const SizedBox(width: 8),
                if (next != null)
                  Expanded(
                    child: _remoteActionButton(
                      theme: theme,
                      keyId: 'key_next',
                      button: next,
                      fallbackLabel: 'Next',
                      icon: Icons.skip_next_rounded,
                      pressedIcon: Icons.fast_forward_rounded,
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
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(
                        color: _showNumpad
                            ? theme.primary.withValues(alpha: 0.14)
                            : theme.lavenderBubble,
                        borderRadius: BorderRadius.circular(13),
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
                              _showNumpad ? 'Hide 123' : '123',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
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
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(
                        color: _showExtraKeys
                            ? theme.primary.withValues(alpha: 0.14)
                            : theme.lavenderBubble,
                        borderRadius: BorderRadius.circular(13),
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
                              'More (${extraButtons.length})',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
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
              childAspectRatio: 2.35,
              children: numButtons
                  .map(
                    (b) => _remoteActionButton(
                      theme: theme,
                      keyId: 'key_${b.id}',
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
                        keyId: 'key_${b.id}',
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
                return SizedBox(
                  width: 96,
                  child: _remoteActionButton(
                    theme: theme,
                    keyId: 'extra_${b.id}',
                    button: b,
                    fallbackLabel: b.label,
                    compact: true,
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

    IconData modeIcon(String m) => switch (m) {
          'cool' => Icons.ac_unit_rounded,
          'heat' => Icons.wb_sunny_rounded,
          'dry' => Icons.water_drop_rounded,
          'fan' => Icons.toys_rounded,
          _ => Icons.hdr_auto_rounded,
        };

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: theme.border, width: 1.3),
      ),
      child: Column(
        children: [
          _buildRemoteChassisHeader(theme),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isOn
                  ? theme.primary.withValues(alpha: isDark ? 0.16 : 0.09)
                  : theme.lavenderBubble,
              borderRadius: BorderRadius.circular(22),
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
                        isOn ? 'ON' : 'OFF',
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: isOn
                              ? const Color(0xFF10B981)
                              : theme.textSecondary,
                        ),
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(modeIcon(_acState.mode),
                            size: 14, color: theme.primary),
                        const SizedBox(width: 4),
                        Text(
                          '${_acState.mode.toUpperCase()} · ${_acState.fan.toUpperCase()}',
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: theme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedTextPop(
                      text: isOn ? '${_acState.tempC}' : '--',
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 52,
                        fontWeight: FontWeight.w800,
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
                child: _IrTactileKey(
                  key: const ValueKey('ir_ac_temp_down'),
                  isHighlighted: _lastPressedKeyId == 'ac_temp_down',
                  accent: theme.primary,
                  theme: theme,
                  borderRadius: 18,
                  height: 58,
                  onTap: () => _blastAcUpdate(
                    _acState.copyWith(power: true, tempC: _acState.tempC - 1),
                    'Temp -',
                    keyId: 'ac_temp_down',
                  ),
                  builder: (active) => Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 130),
                        child: Icon(
                          active
                              ? Icons.expand_more_rounded
                              : Icons.remove_rounded,
                          key: ValueKey<bool>(active),
                          size: active ? 25 : 23,
                          color: active ? theme.primary : theme.text,
                        ),
                      ),
                      Text(
                        'Temp -',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: active ? theme.primary : theme.text,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _IrTactileKey(
                  key: const ValueKey('ir_ac_power'),
                  isHighlighted: _lastPressedKeyId == 'ac_power',
                  accent: isOn ? const Color(0xFFEF4444) : const Color(0xFF10B981),
                  fillColor:
                      isOn ? const Color(0xFFEF4444) : const Color(0xFF10B981),
                  theme: theme,
                  borderRadius: 18,
                  height: 58,
                  onTap: () => _blastAcUpdate(
                    _acState.copyWith(power: !_acState.power),
                    !_acState.power ? 'AC Power ON' : 'AC Power OFF',
                    keyId: 'ac_power',
                  ),
                  builder: (active) => Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        active
                            ? Icons.bolt_rounded
                            : Icons.power_settings_new_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                      Text(
                        isOn ? 'OFF' : 'ON',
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
              const SizedBox(width: 10),
              Expanded(
                child: _IrTactileKey(
                  key: const ValueKey('ir_ac_temp_up'),
                  isHighlighted: _lastPressedKeyId == 'ac_temp_up',
                  accent: theme.primary,
                  theme: theme,
                  borderRadius: 18,
                  height: 58,
                  onTap: () => _blastAcUpdate(
                    _acState.copyWith(power: true, tempC: _acState.tempC + 1),
                    'Temp +',
                    keyId: 'ac_temp_up',
                  ),
                  builder: (active) => Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 130),
                        child: Icon(
                          active
                              ? Icons.expand_less_rounded
                              : Icons.add_rounded,
                          key: ValueKey<bool>(active),
                          size: active ? 25 : 23,
                          color: active ? theme.primary : theme.text,
                        ),
                      ),
                      Text(
                        'Temp +',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: active ? theme.primary : theme.text,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: modes.map((m) {
              final sel = _acState.mode == m;
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2.5),
                  child: _IrTactileKey(
                    isHighlighted: _lastPressedKeyId == 'ac_mode_$m',
                    accent: theme.primary,
                    fillColor: sel ? theme.primary : null,
                    theme: theme,
                    borderRadius: 12,
                    height: 44,
                    onTap: () => _blastAcUpdate(
                      _acState.copyWith(power: true, mode: m),
                      'Mode ${m.toUpperCase()}',
                      keyId: 'ac_mode_$m',
                    ),
                    builder: (active) => Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        AnimatedScale(
                          scale: active ? 1.2 : 1.0,
                          duration: const Duration(milliseconds: 110),
                          child: Icon(
                            (active && !sel)
                                ? Icons.bolt_rounded
                                : modeIcon(m),
                            size: 14.5,
                            color: sel
                                ? Colors.white
                                : (active ? theme.primary : theme.primary),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          m.toUpperCase(),
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            color: sel ? Colors.white : theme.text,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
          Row(
            children: fans.map((f) {
              final sel = _acState.fan == f;
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2.5),
                  child: _IrTactileKey(
                    isHighlighted: _lastPressedKeyId == 'ac_fan_$f',
                    accent: theme.primary,
                    fillColor: sel ? theme.primary : null,
                    theme: theme,
                    borderRadius: 12,
                    height: 36,
                    onTap: () => _blastAcUpdate(
                      _acState.copyWith(power: true, fan: f),
                      'Fan ${f.toUpperCase()}',
                      keyId: 'ac_fan_$f',
                    ),
                    builder: (active) => FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (active) ...[
                            Icon(
                              Icons.air_rounded,
                              size: 11,
                              color: sel ? Colors.white : theme.primary,
                            ),
                            const SizedBox(width: 2),
                          ],
                          Text(
                            f.toUpperCase(),
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: sel ? Colors.white : theme.text,
                            ),
                          ),
                        ],
                      ),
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
                child: _acTogglePill(
                  theme: theme,
                  label: 'Swing',
                  active: _acState.swing,
                  icon: Icons.air_rounded,
                  onTap: () => _blastAcUpdate(
                    _acState.copyWith(power: true, swing: !_acState.swing),
                    'Swing ${!_acState.swing ? "ON" : "OFF"}',
                    keyId: 'ac_swing',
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
                    keyId: 'ac_eco',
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
                    keyId: 'ac_sleep',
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
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: theme.border, width: 1.3),
      ),
      child: Column(
        children: [
          _buildRemoteChassisHeader(theme),
          Row(
            children: [
              Expanded(
                child: _remoteActionButton(
                  theme: theme,
                  buttonKey: const ValueKey('ir_btn_power'),
                  keyId: 'fan_power',
                  button: pwr,
                  fallbackLabel: 'Power',
                  icon: Icons.power_settings_new_rounded,
                  pressedIcon: Icons.bolt_rounded,
                  accent: const Color(0xFFEF4444),
                  fill: true,
                ),
              ),
              if (boost != null) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: _remoteActionButton(
                    theme: theme,
                    keyId: 'fan_boost',
                    button: boost,
                    fallbackLabel: boost.label,
                    icon: Icons.bolt_rounded,
                    pressedIcon: Icons.flash_on_rounded,
                    accent: theme.primary,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          if (speeds.isNotEmpty) ...[
            Row(
              children: speeds.asMap().entries.map((entry) {
                final idx = entry.key + 1;
                final b = entry.value;
                final isSel = _activeFanSpeed == idx;
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: _remoteActionButton(
                      theme: theme,
                      keyId: 'fan_speed_$idx',
                      button: b,
                      fallbackLabel: b.label.replaceAll('Speed ', ''),
                      accent: isSel ? theme.primary : null,
                      fill: isSel,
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
                    keyId: 'fan_timer',
                    button: timer,
                    fallbackLabel: timer.label,
                    icon: Icons.timer_outlined,
                    pressedIcon: Icons.timer_rounded,
                  ),
                ),
              if (timer != null && sleep != null) const SizedBox(width: 8),
              if (sleep != null)
                Expanded(
                  child: _remoteActionButton(
                    theme: theme,
                    keyId: 'fan_sleep',
                    button: sleep,
                    fallbackLabel: sleep.label,
                    icon: Icons.bedtime_outlined,
                    pressedIcon: Icons.bedtime_rounded,
                  ),
                ),
              if (led != null) const SizedBox(width: 8),
              if (led != null)
                Expanded(
                  child: _remoteActionButton(
                    theme: theme,
                    keyId: 'fan_led',
                    button: led,
                    fallbackLabel: led.label,
                    icon: Icons.lightbulb_outline_rounded,
                    pressedIcon: Icons.lightbulb_rounded,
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
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: theme.border, width: 1.3),
      ),
      child: Column(
        children: [
          _buildRemoteChassisHeader(theme),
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
                        keyId: 'led_${b.role}',
                        button: b,
                        fallbackLabel: b.label,
                        icon: b.role == 'power'
                            ? Icons.light_mode_rounded
                            : (b.role == 'power_off'
                                ? Icons.power_settings_new_rounded
                                : (b.role == 'bright_up'
                                    ? Icons.brightness_high_rounded
                                    : Icons.brightness_low_rounded)),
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
            childAspectRatio: 1.38,
            children: colorPairs.map((pair) {
              final btn = pair.$1!;
              final col = pair.$2;
              final String colorKeyId = 'led_${btn.role}';
              final bool isSel = _activeLedColorRole == btn.role;
              final fg = col.computeLuminance() > 0.65
                  ? const Color(0xFF111827)
                  : Colors.white;
              return _IrTactileKey(
                theme: theme,
                accent: fg,
                fillColor: col,
                isHighlighted: isSel || _lastPressedKeyId == colorKeyId,
                borderRadius: 14,
                height: 44,
                onTap: () => _blastButton(btn, keyId: colorKeyId),
                builder: (active) => AnimatedSwitcher(
                  duration: const Duration(milliseconds: 130),
                  child: (active || isSel)
                      ? Icon(
                          Icons.check_rounded,
                          key: const ValueKey('led_check'),
                          size: 20,
                          color: fg,
                        )
                      : Text(
                          btn.label,
                          key: ValueKey('led_${btn.label}'),
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: fg,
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
                          keyId: 'led_${b.role}',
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
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: theme.border, width: 1.3),
      ),
      child: Column(
        children: [
          _buildRemoteChassisHeader(theme),
          ..._activeProfile.buttons.map((b) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _remoteActionButton(
                theme: theme,
                buttonKey: b.role == 'shutter'
                    ? const ValueKey('ir_btn_power')
                    : null,
                keyId: 'cam_${b.id}',
                button: b,
                fallbackLabel: b.label,
                icon: b.role == 'shutter'
                    ? Icons.camera_alt_outlined
                    : (b.role == 'video_rec'
                        ? Icons.videocam_outlined
                        : Icons.timer_outlined),
                pressedIcon: b.role == 'shutter'
                    ? Icons.camera_alt_rounded
                    : (b.role == 'video_rec'
                        ? Icons.videocam_rounded
                        : Icons.timer_rounded),
                accent: b.role == 'shutter' ? theme.primary : null,
                fill: b.role == 'shutter',
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildSignalConfirmationPill(
    StationeryTheme theme,
    IrTransmitResult tx,
  ) {
    final String message;
    final Color iconColor;
    final IconData icon;

    if (tx.hardwareUsed && tx.transmitted) {
      final src = tx.hardwareType == 'otg_usb' ? 'OTG IR' : 'IR Sensor';
      message = 'Sent "${tx.buttonLabel}" via $src';
      iconColor = const Color(0xFF10B981);
      icon = Icons.check_circle_rounded;
    } else if (tx.wifiDispatched) {
      message = 'Sent "${tx.buttonLabel}" via Wi-Fi';
      iconColor = const Color(0xFF10B981);
      icon = Icons.wifi_rounded;
    } else if (tx.bluetoothDispatched) {
      message = 'Sent "${tx.buttonLabel}" via Bluetooth';
      iconColor = const Color(0xFF10B981);
      icon = Icons.bluetooth_connected_rounded;
    } else if (tx.apiDispatched) {
      message =
          'Sent "${tx.buttonLabel}" via API Bridge (HTTP ${tx.apiStatusCode ?? 200})';
      iconColor = const Color(0xFF10B981);
      icon = Icons.cloud_done_rounded;
    } else {
      final err = tx.error?.trim() ?? '';
      message = (err.isNotEmpty && err.length <= 36)
          ? err
          : 'Preview · ${tx.buttonLabel}';
      iconColor = const Color(0xFFF59E0B);
      icon = Icons.info_outline_rounded;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: iconColor.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 17, color: iconColor),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              message,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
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
    );
  }

  // =========================================================================
  // SHEETS & DIALOGS (IR/OTG, WI-FI CONTROL, BLUETOOTH CONTROL, API, SAVE)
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
            final bool synced = _hwStatus.hasIrEmitter && _hwStatus.synced;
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
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'IR & USB OTG',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: theme.text,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: (synced
                                  ? const Color(0xFF10B981)
                                  : const Color(0xFFF59E0B))
                              .withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Text(
                          synced ? 'Synced' : 'Not Synced',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: synced
                                ? const Color(0xFF10B981)
                                : const Color(0xFFF59E0B),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (otgs.isNotEmpty) ...[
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
                              child: Text(
                                dev.productName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: theme.text,
                                ),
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
                  ],
                  if (selfTestMsg != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      selfTestMsg!,
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 11,
                        color: theme.primary,
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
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
                                'Re-Scan',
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
                        child: BouncyTap(
                          onTap: testing
                              ? null
                              : () async {
                                  setModalState(() {
                                    testing = true;
                                    selfTestMsg = 'Testing...';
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
                                'Test Burst',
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
            );
          },
        );
      },
    );
  }

  void _openWifiControlSheet() {
    SoundService().playClick();
    bool scanning = false;
    List<IrWifiDevice> discovered = const [];
    final nameCtrl = TextEditingController();
    final ipCtrl = TextEditingController();
    String selectedProto = 'samsung_ws';
    bool showManual = false;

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
            final saved = _backendConfig.savedWifiDevices;
            final activeId = _backendConfig.activeWifiDevice?.id ?? '';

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
                    Row(
                      children: [
                        Icon(Icons.wifi_rounded, color: theme.primary, size: 22),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Wi-Fi Remote Control',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: theme.text,
                            ),
                          ),
                        ),
                        BouncyTap(
                          onTap: () => _service.openWifiSettings(),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: theme.lavenderBubble,
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(color: theme.border),
                            ),
                            child: Text(
                              _wifiStatus.connected
                                  ? (_wifiStatus.ssid.isNotEmpty
                                      ? _wifiStatus.ssid
                                      : _wifiStatus.localIp)
                                  : 'Wi-Fi Off',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: _wifiStatus.connected
                                    ? const Color(0xFF10B981)
                                    : const Color(0xFFF59E0B),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Action Buttons: Scan Wi-Fi + Add IP
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: BouncyTap(
                            key: const ValueKey('ir_wifi_scan_btn'),
                            onTap: scanning
                                ? null
                                : () async {
                                    setModalState(() => scanning = true);
                                    final st = await _service.getWifiStatus();
                                    final found =
                                        await _service.discoverWifiDevices();
                                    if (!ctx.mounted) return;
                                    setState(() => _wifiStatus = st);
                                    setModalState(() {
                                      scanning = false;
                                      discovered = found;
                                    });
                                  },
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              decoration: BoxDecoration(
                                color: theme.primary,
                                borderRadius: BorderRadius.circular(13),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  if (scanning)
                                    const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  else
                                    const Icon(
                                      Icons.radar_rounded,
                                      size: 16,
                                      color: Colors.white,
                                    ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      scanning ? 'Scanning...' : 'Scan Wi-Fi TV',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 12.5,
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
                        const SizedBox(width: 8),
                        Expanded(
                          child: BouncyTap(
                            key: const ValueKey('ir_wifi_add_manual_btn'),
                            onTap: () =>
                                setModalState(() => showManual = !showManual),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              decoration: BoxDecoration(
                                color: theme.lavenderBubble,
                                borderRadius: BorderRadius.circular(13),
                                border: Border.all(color: theme.border),
                              ),
                              child: Center(
                                child: Text(
                                  '+ Add IP',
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
                      ],
                    ),

                    if (showManual) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: theme.lavenderBubble,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: theme.border),
                        ),
                        child: Column(
                          children: [
                            TextField(
                              key: const ValueKey('ir_wifi_ip_field'),
                              controller: ipCtrl,
                              keyboardType: TextInputType.url,
                              style: GoogleFonts.jetBrainsMono(
                                fontSize: 12.5,
                                color: theme.text,
                              ),
                              decoration: InputDecoration(
                                hintText: '192.168.1.50',
                                filled: true,
                                fillColor: theme.cardBg,
                                isDense: true,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: nameCtrl,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 12.5,
                                      color: theme.text,
                                    ),
                                    decoration: InputDecoration(
                                      hintText: 'Living Room TV',
                                      filled: true,
                                      fillColor: theme.cardBg,
                                      isDense: true,
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                SizedBox(
                                  width: 132,
                                  child: DropdownButtonFormField<String>(
                                    initialValue: selectedProto,
                                    isExpanded: true,
                                    isDense: true,
                                    dropdownColor: theme.cardBg,
                                    decoration: InputDecoration(
                                      filled: true,
                                      fillColor: theme.cardBg,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 9,
                                      ),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                    items: const [
                                      DropdownMenuItem(
                                          value: 'samsung_ws',
                                          child: Text('Samsung TV')),
                                      DropdownMenuItem(
                                          value: 'lg_webos',
                                          child: Text('LG webOS')),
                                      DropdownMenuItem(
                                          value: 'roku_ecp',
                                          child: Text('Roku / TCL')),
                                      DropdownMenuItem(
                                          value: 'sony_bravia',
                                          child: Text('Sony Bravia')),
                                      DropdownMenuItem(
                                          value: 'tasmota_ir',
                                          child: Text('Tasmota IR')),
                                      DropdownMenuItem(
                                          value: 'http_bridge',
                                          child: Text('HTTP Bridge')),
                                    ],
                                    onChanged: (v) {
                                      if (v != null) {
                                        setModalState(() => selectedProto = v);
                                      }
                                    },
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              child: BouncyTap(
                                key: const ValueKey('ir_wifi_save_ip_btn'),
                                onTap: () async {
                                  final ip = ipCtrl.text.trim();
                                  if (ip.isEmpty) return;
                                  final port = switch (selectedProto) {
                                    'samsung_ws' => 8001,
                                    'lg_webos' => 3000,
                                    'roku_ecp' => 8060,
                                    _ => 80,
                                  };
                                  final dev = IrWifiDevice(
                                    id: 'wifi_${ip}_$port',
                                    name: nameCtrl.text.trim().isEmpty
                                        ? '$selectedProto ($ip)'
                                        : nameCtrl.text.trim(),
                                    ip: ip,
                                    port: port,
                                    protocolType: selectedProto,
                                  );
                                  await _selectAndSaveWifiDevice(dev);
                                  if (!ctx.mounted) return;
                                  setModalState(() => showManual = false);
                                },
                                child: Container(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 10),
                                  decoration: BoxDecoration(
                                    color: theme.primary,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Center(
                                    child: Text(
                                      'Connect Wi-Fi Device',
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
                      ),
                    ],

                    if (discovered.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Found on Wi-Fi',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: theme.text,
                        ),
                      ),
                      const SizedBox(height: 6),
                      ...discovered.map((dev) {
                        final isSel = dev.id == activeId;
                        return _wifiDeviceRow(
                          theme: theme,
                          dev: dev,
                          isSelected: isSel,
                          onSelect: () async {
                            await _selectAndSaveWifiDevice(dev);
                            if (ctx.mounted) setModalState(() {});
                          },
                        );
                      }),
                    ],

                    if (saved.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Saved Wi-Fi Devices',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: theme.text,
                        ),
                      ),
                      const SizedBox(height: 6),
                      ...saved.map((dev) {
                        final isSel = dev.id == activeId;
                        return _wifiDeviceRow(
                          theme: theme,
                          dev: dev,
                          isSelected: isSel,
                          onSelect: () async {
                            await _selectAndSaveWifiDevice(dev);
                            if (ctx.mounted) setModalState(() {});
                          },
                          onDelete: () async {
                            final nextList = _backendConfig.savedWifiDevices
                                .where((d) => d.id != dev.id)
                                .toList();
                            final nextCfg = _backendConfig.copyWith(
                              savedWifiDevices: nextList,
                              activeWifiDeviceId: nextList.isEmpty
                                  ? ''
                                  : nextList.first.id,
                            );
                            await _service.saveBackendConfig(nextCfg);
                            if (!mounted) return;
                            setState(() => _backendConfig = nextCfg);
                            if (ctx.mounted) setModalState(() {});
                          },
                        );
                      }),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _selectAndSaveWifiDevice(IrWifiDevice dev) async {
    final existing =
        _backendConfig.savedWifiDevices.where((d) => d.id != dev.id).toList();
    final updated = [dev, ...existing];
    final nextCfg = _backendConfig.copyWith(
      savedWifiDevices: updated,
      activeWifiDeviceId: dev.id,
      controlTransport: IrControlTransport.wifi,
    );
    await _service.saveBackendConfig(nextCfg);
    if (!mounted) return;
    setState(() => _backendConfig = nextCfg);
    SoundService().playSuccess();
    _showToast('Wi-Fi: ${dev.name}');
  }

  Widget _wifiDeviceRow({
    required StationeryTheme theme,
    required IrWifiDevice dev,
    required bool isSelected,
    required VoidCallback onSelect,
    VoidCallback? onDelete,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: isSelected
            ? theme.primary.withValues(alpha: 0.12)
            : theme.lavenderBubble,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: isSelected ? theme.primary : theme.border,
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.tv_rounded,
            size: 18,
            color: isSelected ? theme.primary : theme.textSecondary,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  dev.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: theme.text,
                  ),
                ),
                Text(
                  '${dev.ip}:${dev.port} · ${dev.protocolBadge}',
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 10,
                    color: theme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          if (onDelete != null)
            IconButton(
              onPressed: onDelete,
              icon: const Icon(Icons.delete_outline_rounded, size: 17),
              color: theme.textSecondary,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            ),
          BouncyTap(
            onTap: onSelect,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: isSelected ? const Color(0xFF10B981) : theme.primary,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Text(
                isSelected ? 'Active' : 'Use',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11,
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

  void _openBluetoothControlSheet() {
    SoundService().playClick();
    bool scanning = false;
    bool connecting = false;
    List<IrBluetoothDevice> devices = _btStatus.bondedDevices;
    String selectedMode = _backendConfig.bluetoothMode;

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
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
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
                    Row(
                      children: [
                        Icon(
                          Icons.bluetooth_rounded,
                          color: theme.primary,
                          size: 22,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Bluetooth Control',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: theme.text,
                            ),
                          ),
                        ),
                        BouncyTap(
                          onTap: () => _service.openBluetoothSettings(),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: theme.lavenderBubble,
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(color: theme.border),
                            ),
                            child: Text(
                              _btStatus.isConnected
                                  ? _btStatus.connectedName
                                  : (_btStatus.enabled ? 'BT On' : 'BT Off'),
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: _btStatus.isConnected
                                    ? const Color(0xFF10B981)
                                    : theme.text,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Bluetooth Mode Pills (HID / Audio / SPP / BLE)
                    Row(
                      children: [
                        ('hid', 'HID TV'),
                        ('media_avrcp', 'Audio'),
                        ('spp', 'SPP'),
                        ('ble_uart', 'BLE'),
                      ].map((pair) {
                        final sel = selectedMode == pair.$1;
                        return Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2.5),
                            child: BouncyTap(
                              onTap: () =>
                                  setModalState(() => selectedMode = pair.$1),
                              child: Container(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 8),
                                decoration: BoxDecoration(
                                  color: sel
                                      ? theme.primary
                                      : theme.lavenderBubble,
                                  borderRadius: BorderRadius.circular(11),
                                  border: Border.all(
                                    color: sel ? theme.primary : theme.border,
                                  ),
                                ),
                                child: Center(
                                  child: Text(
                                    pair.$2,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 11,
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
                        if (!_btStatus.hasConnectPermission ||
                            !_btStatus.hasScanPermission) ...[
                          Expanded(
                            child: BouncyTap(
                              onTap: () async {
                                await _service.requestBluetoothPermissions();
                                final st = await _service.getBluetoothStatus();
                                if (!ctx.mounted) return;
                                setState(() => _btStatus = st);
                                setModalState(
                                    () => devices = st.bondedDevices);
                              },
                              child: Container(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 11),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF59E0B),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Center(
                                  child: Text(
                                    'Allow BT',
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
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          flex: 2,
                          child: BouncyTap(
                            key: const ValueKey('ir_bt_scan_btn'),
                            onTap: scanning
                                ? null
                                : () async {
                                    setModalState(() => scanning = true);
                                    if (!_btStatus.hasConnectPermission ||
                                        !_btStatus.hasScanPermission) {
                                      await _service
                                          .requestBluetoothPermissions();
                                    }
                                    final st =
                                        await _service.getBluetoothStatus();
                                    final scanned =
                                        await _service.scanBluetoothDevices();
                                    if (!ctx.mounted) return;
                                    setState(() => _btStatus = st);
                                    setModalState(() {
                                      scanning = false;
                                      devices = scanned.isNotEmpty
                                          ? scanned
                                          : st.bondedDevices;
                                    });
                                  },
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              decoration: BoxDecoration(
                                color: theme.primary,
                                borderRadius: BorderRadius.circular(13),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  if (scanning)
                                    const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  else
                                    const Icon(
                                      Icons.bluetooth_searching_rounded,
                                      size: 16,
                                      color: Colors.white,
                                    ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      scanning ? 'Scanning...' : 'Scan Bluetooth',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 12.5,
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
                      ],
                    ),

                    if (devices.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      ...devices.map((dev) {
                        final bool isConn =
                            dev.address == _btStatus.connectedAddress ||
                                dev.address ==
                                    _backendConfig.savedBluetoothAddress;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 7),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: isConn
                                ? theme.primary.withValues(alpha: 0.12)
                                : theme.lavenderBubble,
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(
                              color: isConn ? theme.primary : theme.border,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                dev.supportsAudio
                                    ? Icons.speaker_rounded
                                    : Icons.bluetooth_rounded,
                                size: 18,
                                color: isConn
                                    ? theme.primary
                                    : theme.textSecondary,
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                  dev.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    color: theme.text,
                                  ),
                                ),
                              ),
                              if (dev.isPaired) ...[
                                Icon(
                                  Icons.link_rounded,
                                  size: 14,
                                  color: theme.textSecondary,
                                ),
                                const SizedBox(width: 6),
                              ],
                              BouncyTap(
                                onTap: connecting
                                    ? null
                                    : () async {
                                        if (isConn) {
                                          final st = await _service
                                              .disconnectBluetoothDevice();
                                          final nextCfg =
                                              _backendConfig.copyWith(
                                            savedBluetoothAddress: '',
                                            savedBluetoothName: '',
                                          );
                                          await _service
                                              .saveBackendConfig(nextCfg);
                                          if (!mounted) return;
                                          setState(() {
                                            _btStatus = st;
                                            _backendConfig = nextCfg;
                                          });
                                          if (ctx.mounted) setModalState(() {});
                                          return;
                                        }
                                        setModalState(() => connecting = true);
                                        final modeToTry = dev.supportsAudio &&
                                                selectedMode == 'hid'
                                            ? 'media_avrcp'
                                            : selectedMode;
                                        final res = await _service
                                            .connectBluetoothDevice(
                                          dev.address,
                                          mode: modeToTry,
                                        );
                                        final st = await _service
                                            .getBluetoothStatus();
                                        if (!mounted) return;
                                        setModalState(() => connecting = false);
                                        if (res.ok) {
                                          final nextCfg =
                                              _backendConfig.copyWith(
                                            savedBluetoothAddress: dev.address,
                                            savedBluetoothName: dev.name,
                                            bluetoothMode: res.activeMode,
                                            controlTransport:
                                                IrControlTransport.bluetooth,
                                          );
                                          await _service
                                              .saveBackendConfig(nextCfg);
                                          if (!mounted) return;
                                          setState(() {
                                            _btStatus = st;
                                            _backendConfig = nextCfg;
                                          });
                                          SoundService().playSuccess();
                                          _showToast('Bluetooth: ${dev.name}');
                                        } else {
                                          setState(() => _btStatus = st);
                                          _showToast(
                                            res.error ??
                                                'Bluetooth connect failed',
                                            isError: true,
                                          );
                                        }
                                        if (ctx.mounted) setModalState(() {});
                                      },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isConn
                                        ? const Color(0xFF10B981)
                                        : theme.primary,
                                    borderRadius: BorderRadius.circular(9),
                                  ),
                                  child: Text(
                                    isConn ? 'Connected' : 'Connect',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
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
                  ],
                ),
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
                      'API & Signal Settings',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: theme.text,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        'Cloud IRDB',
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
                        'Flipper-IRDB',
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
                        'Haptic Feedback',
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
                    const SizedBox(height: 6),

                    // Relay Mode Selector
                    Row(
                      children: [
                        Text(
                          'API Relay',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: theme.text,
                          ),
                        ),
                        const Spacer(),
                        ...[1, 2, 3].map((r) {
                          final sel = draft.repeatBoost == r;
                          return Padding(
                            padding: const EdgeInsets.only(left: 5),
                            child: BouncyTap(
                              onTap: () => setModalState(
                                () => draft = draft.copyWith(repeatBoost: r),
                              ),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: sel
                                      ? theme.primary
                                      : theme.lavenderBubble,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: sel ? theme.primary : theme.border,
                                  ),
                                ),
                                child: Text(
                                  '${r}x',
                                  style: GoogleFonts.jetBrainsMono(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: sel ? Colors.white : theme.text,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: IrRelayMode.values.map((m) {
                        final sel = draft.relayMode == m;
                        return Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2.5),
                            child: BouncyTap(
                              onTap: () => setModalState(
                                () => draft = draft.copyWith(relayMode: m),
                              ),
                              child: Container(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 8),
                                decoration: BoxDecoration(
                                  color: sel
                                      ? theme.primary
                                      : theme.lavenderBubble,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: sel ? theme.primary : theme.border,
                                  ),
                                ),
                                child: Center(
                                  child: Text(
                                    m.shortLabel,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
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
                    const SizedBox(height: 10),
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
                              hintText: 'API Key',
                              hintStyle: GoogleFonts.plusJakartaSans(
                                fontSize: 11.5,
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
                                .map((m) =>
                                    DropdownMenuItem(value: m, child: Text(m)))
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
                                      pingStatus = 'Testing...';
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
                              final bool noLocalHardware =
                                  !(_hwStatus.hasIrEmitter && _hwStatus.synced) &&
                                      !_backendConfig.hasActiveWifiDevice &&
                                      !(_btStatus.isConnected ||
                                          _backendConfig
                                              .hasActiveBluetoothDevice);
                              final trimmedUrl = urlCtrl.text.trim();
                              final finalCfg = draft.copyWith(
                                customApiUrl: trimmedUrl,
                                customApiKey: keyCtrl.text.trim(),
                                controlTransport: (trimmedUrl.isNotEmpty &&
                                        noLocalHardware)
                                    ? IrControlTransport.api
                                    : draft.controlTransport,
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
                    decoration: const InputDecoration(labelText: 'Name'),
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
                    ]
                        .map((r) => DropdownMenuItem(value: r, child: Text(r)))
                        .toList(),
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
    final brandCtrl = TextEditingController(text: 'Custom');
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
                      decoration: const InputDecoration(labelText: 'Brand'),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<IrDeviceCategory>(
                      initialValue: cat,
                      dropdownColor: theme.cardBg,
                      decoration: const InputDecoration(labelText: 'Device'),
                      items: IrDeviceCategory.values
                          .map((c) => DropdownMenuItem(
                              value: c, child: Text(c.shortLabel)))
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
                        labelText: '.ir / Pronto / CSV / JSON / Hex',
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
                      modelName: 'Imported',
                      category: cat,
                      rawPayload: codeCtrl.text,
                    );
                    if (parsed == null) {
                      _showToast('Invalid IR codes', isError: true);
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
  // TACTILE REMOTE BUTTONS WITH PRESS-STATE ICON CHANGE FEEDBACK
  // =========================================================================

  Widget _remoteActionButton({
    required StationeryTheme theme,
    Key? buttonKey,
    required String keyId,
    required IrSignalButton? button,
    required String fallbackLabel,
    IconData? icon,
    IconData? pressedIcon,
    Color? accent,
    bool fill = false,
    bool compact = false,
  }) {
    final enabled = button != null;
    final bool isHighlighted = _lastPressedKeyId == keyId;
    final Color effectiveAccent = accent ?? theme.primary;

    return _IrTactileKey(
      key: buttonKey,
      enabled: enabled,
      isHighlighted: isHighlighted,
      accent: effectiveAccent,
      fillColor: fill && enabled ? effectiveAccent : null,
      theme: theme,
      borderRadius: compact ? 13 : 15,
      height: compact ? 44 : 50,
      onTap: enabled ? () => _blastButton(button, keyId: keyId) : null,
      builder: (active) {
        final Color fg = (fill && enabled)
            ? Colors.white
            : (active
                ? effectiveAccent
                : (accent ??
                    (enabled
                        ? theme.text
                        : theme.textSecondary.withValues(alpha: 0.42))));
        final IconData? displayIcon =
            (active && pressedIcon != null) ? pressedIcon : icon;

        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (displayIcon != null) ...[
              Stack(
                clipBehavior: Clip.none,
                children: [
                  AnimatedScale(
                    scale: active ? 1.25 : 1.0,
                    duration: const Duration(milliseconds: 100),
                    curve: Curves.elasticOut,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 120),
                      switchInCurve: Curves.elasticOut,
                      switchOutCurve: Curves.easeIn,
                      transitionBuilder: (child, anim) => ScaleTransition(
                        scale: anim,
                        child: FadeTransition(
                          opacity: anim,
                          child: child,
                        ),
                      ),
                      child: Icon(
                        displayIcon,
                        key: ValueKey<String>(
                          '${keyId}_${displayIcon.codePoint}',
                        ),
                        size: compact ? 17 : 20,
                        color: fg,
                      ),
                    ),
                  ),
                  if (active)
                    Positioned(
                      right: -5,
                      top: -5,
                      child: AnimatedScale(
                        scale: 1.0,
                        duration: const Duration(milliseconds: 100),
                        child: Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: (fill && enabled)
                                ? Colors.white
                                : effectiveAccent,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: effectiveAccent.withValues(alpha: 0.6),
                                blurRadius: 4,
                                spreadRadius: 1,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (!compact) const SizedBox(width: 7),
            ] else if (active) ...[
              AnimatedScale(
                scale: 1.2,
                duration: const Duration(milliseconds: 100),
                curve: Curves.elasticOut,
                child: Icon(
                  Icons.bolt_rounded,
                  size: 14,
                  color: (fill && enabled) ? Colors.white : effectiveAccent,
                ),
              ),
              const SizedBox(width: 3),
            ],
            if (displayIcon == null || !compact)
              Flexible(
                child: AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 100),
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: compact ? 11.5 : 12.5,
                    fontWeight: active ? FontWeight.w900 : FontWeight.w800,
                    color: fg,
                  ),
                  child: Text(
                    button?.label ?? fallbackLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _rockerPill({
    required StationeryTheme theme,
    required String title,
    required Key upKey,
    required Key downKey,
    required String upId,
    required String downId,
    required IrSignalButton? upBtn,
    required IrSignalButton? downBtn,
    required IconData upIcon,
    IconData? upPressedIcon,
    required IconData downIcon,
    IconData? downPressedIcon,
  }) {
    final bool upLit = _lastPressedKeyId == upId;
    final bool downLit = _lastPressedKeyId == downId;

    return Container(
      width: 66,
      height: 158,
      decoration: BoxDecoration(
        color: theme.lavenderBubble,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: theme.border, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: theme.isDark ? 0.22 : 0.04),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        children: [
          Expanded(
            child: _IrTactileKey(
              key: upKey,
              enabled: upBtn != null,
              isHighlighted: upLit,
              accent: theme.primary,
              theme: theme,
              borderRadius: 22,
              isFlatSurface: true,
              onTap: upBtn != null
                  ? () => _blastButton(upBtn, keyId: upId)
                  : null,
              onLongPressStart: upBtn != null
                  ? () => _startRepeatableHold(upBtn, upId)
                  : null,
              onLongPressEnd: _stopRepeatableHold,
              builder: (active) {
                final shownUp =
                    (active && upPressedIcon != null) ? upPressedIcon : upIcon;
                return AnimatedSlide(
                  offset: active ? const Offset(0, -0.18) : Offset.zero,
                  duration: const Duration(milliseconds: 90),
                  curve: Curves.easeOutCubic,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AnimatedScale(
                        scale: active ? 1.25 : 1.0,
                        duration: const Duration(milliseconds: 90),
                        curve: Curves.elasticOut,
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 110),
                          switchInCurve: Curves.elasticOut,
                          switchOutCurve: Curves.easeIn,
                          child: Icon(
                            shownUp,
                            key: ValueKey<int>(shownUp.codePoint),
                            size: 26,
                            color: upBtn == null
                                ? theme.textSecondary.withValues(alpha: 0.4)
                                : (active ? theme.primary : theme.text),
                          ),
                        ),
                      ),
                      if (active)
                        Container(
                          margin: const EdgeInsets.only(top: 4),
                          width: 20,
                          height: 3,
                          decoration: BoxDecoration(
                            color: theme.primary.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: theme.cardBg.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              title,
              style: GoogleFonts.jetBrainsMono(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: theme.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: _IrTactileKey(
              key: downKey,
              enabled: downBtn != null,
              isHighlighted: downLit,
              accent: theme.primary,
              theme: theme,
              borderRadius: 22,
              isFlatSurface: true,
              onTap: downBtn != null
                  ? () => _blastButton(downBtn, keyId: downId)
                  : null,
              onLongPressStart: downBtn != null
                  ? () => _startRepeatableHold(downBtn, downId)
                  : null,
              onLongPressEnd: _stopRepeatableHold,
              builder: (active) {
                final shownDown = (active && downPressedIcon != null)
                    ? downPressedIcon
                    : downIcon;
                return AnimatedSlide(
                  offset: active ? const Offset(0, 0.18) : Offset.zero,
                  duration: const Duration(milliseconds: 90),
                  curve: Curves.easeOutCubic,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (active)
                        Container(
                          margin: const EdgeInsets.only(bottom: 4),
                          width: 20,
                          height: 3,
                          decoration: BoxDecoration(
                            color: theme.primary.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      AnimatedScale(
                        scale: active ? 1.25 : 1.0,
                        duration: const Duration(milliseconds: 90),
                        curve: Curves.elasticOut,
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 110),
                          switchInCurve: Curves.elasticOut,
                          switchOutCurve: Curves.easeIn,
                          child: Icon(
                            shownDown,
                            key: ValueKey<int>(shownDown.codePoint),
                            size: 26,
                            color: downBtn == null
                                ? theme.textSecondary.withValues(alpha: 0.4)
                                : (active ? theme.primary : theme.text),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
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
    final bool okLit = _lastPressedKeyId == 'dpad_ok';
    return Container(
      width: 162,
      height: 162,
      decoration: BoxDecoration(
        color: theme.lavenderBubble,
        shape: BoxShape.circle,
        border: Border.all(color: theme.border, width: 1.4),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: theme.isDark ? 0.24 : 0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            top: 5,
            child: _dPadArrow(
              theme,
              up,
              'dpad_up',
              Icons.keyboard_arrow_up_rounded,
              Icons.keyboard_double_arrow_up_rounded,
              const Offset(0, -0.18),
            ),
          ),
          Positioned(
            bottom: 5,
            child: _dPadArrow(
              theme,
              down,
              'dpad_down',
              Icons.keyboard_arrow_down_rounded,
              Icons.keyboard_double_arrow_down_rounded,
              const Offset(0, 0.18),
            ),
          ),
          Positioned(
            left: 5,
            child: _dPadArrow(
              theme,
              left,
              'dpad_left',
              Icons.keyboard_arrow_left_rounded,
              Icons.keyboard_double_arrow_left_rounded,
              const Offset(-0.18, 0),
            ),
          ),
          Positioned(
            right: 5,
            child: _dPadArrow(
              theme,
              right,
              'dpad_right',
              Icons.keyboard_arrow_right_rounded,
              Icons.keyboard_double_arrow_right_rounded,
              const Offset(0.18, 0),
            ),
          ),
          _IrTactileKey(
            key: const ValueKey('ir_btn_ok'),
            enabled: ok != null,
            isHighlighted: okLit,
            accent: theme.primary,
            fillColor: ok != null ? theme.primary : theme.cardBg,
            theme: theme,
            width: 60,
            height: 60,
            isCircle: true,
            onTap: ok != null
                ? () => _blastButton(ok, keyId: 'dpad_ok')
                : null,
            builder: (active) => Stack(
              alignment: Alignment.center,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 130),
                  child: active
                      ? const Icon(
                          Icons.check_rounded,
                          key: ValueKey('ok_check'),
                          size: 22,
                          color: Colors.white,
                        )
                      : Text(
                          ok?.label ?? 'OK',
                          key: const ValueKey('ok_label'),
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13,
                            fontWeight: FontWeight.w900,
                            color: ok != null
                                ? Colors.white
                                : theme.textSecondary,
                          ),
                        ),
                ),
                if (active)
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.7),
                        width: 2,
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

  Widget _dPadArrow(
    StationeryTheme theme,
    IrSignalButton? btn,
    String keyId,
    IconData icon,
    IconData pressedIcon,
    Offset nudge,
  ) {
    final bool lit = _lastPressedKeyId == keyId;
    return _IrTactileKey(
      key: ValueKey('ir_btn_$keyId'),
      enabled: btn != null,
      isHighlighted: lit,
      accent: theme.primary,
      theme: theme,
      width: 44,
      height: 44,
      isCircle: true,
      isFlatSurface: true,
      onTap: btn != null ? () => _blastButton(btn, keyId: keyId) : null,
      builder: (active) => AnimatedSlide(
        offset: active ? nudge : Offset.zero,
        duration: const Duration(milliseconds: 90),
        curve: Curves.easeOutCubic,
        child: AnimatedScale(
          scale: active ? 1.28 : 1.0,
          duration: const Duration(milliseconds: 90),
          curve: Curves.elasticOut,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 110),
            switchInCurve: Curves.elasticOut,
            switchOutCurve: Curves.easeIn,
            child: Icon(
              active ? pressedIcon : icon,
              key: ValueKey<bool>(active),
              size: 28,
              color: btn == null
                  ? theme.textSecondary.withValues(alpha: 0.35)
                  : (active ? theme.primary : theme.text),
            ),
          ),
        ),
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
    return _IrTactileKey(
      isHighlighted: active,
      accent: theme.primary,
      theme: theme,
      borderRadius: 13,
      height: 42,
      onTap: onTap,
      builder: (pressed) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedScale(
            scale: pressed ? 1.15 : 1.0,
            duration: const Duration(milliseconds: 110),
            child: Icon(
              icon,
              size: 15,
              color: (active || pressed) ? theme.primary : theme.textSecondary,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: (active || pressed) ? theme.primary : theme.text,
            ),
          ),
        ],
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

/// ---------------------------------------------------------------------------
/// TACTILE REMOTE KEY WIDGET
/// Provides instant physical depression, border/halo glow, and subtle icon
/// shift/highlight feedback while pressed and briefly after release so the user
/// always knows visually whether their click registered.
/// ---------------------------------------------------------------------------
class _IrTactileKey extends StatefulWidget {
  final StationeryTheme theme;
  final Widget Function(bool isActive) builder;
  final VoidCallback? onTap;
  final VoidCallback? onLongPressStart;
  final VoidCallback? onLongPressEnd;
  final bool enabled;
  final bool isHighlighted;
  final Color accent;
  final Color? fillColor;
  final double borderRadius;
  final double? width;
  final double height;
  final bool isCircle;
  final bool isFlatSurface;

  const _IrTactileKey({
    super.key,
    required this.theme,
    required this.builder,
    this.onTap,
    this.onLongPressStart,
    this.onLongPressEnd,
    this.enabled = true,
    this.isHighlighted = false,
    required this.accent,
    this.fillColor,
    this.borderRadius = 14,
    this.width,
    this.height = 48,
    this.isCircle = false,
    this.isFlatSurface = false,
  });

  @override
  State<_IrTactileKey> createState() => _IrTactileKeyState();
}

class _IrTactileKeyState extends State<_IrTactileKey>
    with SingleTickerProviderStateMixin {
  bool _isDown = false;
  late final AnimationController _rippleController;
  late final Animation<double> _rippleAnimation;

  @override
  void initState() {
    super.initState();
    _rippleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _rippleAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _rippleController, curve: Curves.easeOut),
    );
  }

  @override
  void dispose() {
    _rippleController.dispose();
    super.dispose();
  }

  void _handleTapDown() {
    if (!widget.enabled) return;
    setState(() => _isDown = true);
    _rippleController.forward(from: 0.0);
  }

  void _handleTapUp() {
    if (!widget.enabled) return;
    setState(() => _isDown = false);
    widget.onTap?.call();
  }

  void _handleTapCancel() {
    if (!widget.enabled) return;
    setState(() => _isDown = false);
    _rippleController.reset();
  }

  @override
  Widget build(BuildContext context) {
    final bool active = widget.enabled && (_isDown || widget.isHighlighted);
    final Color bg;
    if (widget.fillColor != null) {
      bg = active
          ? Color.lerp(widget.fillColor!, Colors.black, _isDown ? 0.18 : 0.0) ??
              widget.fillColor!
          : widget.fillColor!;
    } else if (widget.isFlatSurface) {
      bg = active
          ? widget.accent.withValues(alpha: 0.20)
          : Colors.transparent;
    } else {
      bg = active
          ? widget.accent.withValues(alpha: widget.theme.isDark ? 0.25 : 0.16)
          : widget.theme.lavenderBubble
              .withValues(alpha: widget.enabled ? 1.0 : 0.45);
    }

    final Color borderColor = widget.isFlatSurface
        ? (active ? widget.accent.withValues(alpha: 0.5) : Colors.transparent)
        : (active
            ? widget.accent
            : (widget.fillColor ?? widget.theme.border));

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _handleTapDown(),
      onTapUp: (_) => _handleTapUp(),
      onTapCancel: _handleTapCancel,
      onLongPressStart: widget.enabled && widget.onLongPressStart != null
          ? (_) {
              _handleTapDown();
              widget.onLongPressStart?.call();
            }
          : null,
      onLongPressEnd: widget.enabled && widget.onLongPressEnd != null
          ? (_) {
              _handleTapCancel();
              widget.onLongPressEnd?.call();
            }
          : null,
      child: AnimatedScale(
        scale: _isDown ? 0.88 : 1.0,
        duration: const Duration(milliseconds: 70),
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          width: widget.width,
          height: widget.height,
          padding: widget.isCircle
              ? EdgeInsets.zero
              : const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: bg,
            shape: widget.isCircle ? BoxShape.circle : BoxShape.rectangle,
            borderRadius: widget.isCircle
                ? null
                : BorderRadius.circular(widget.borderRadius),
            border: Border.all(
              color: borderColor,
              width: active ? 1.8 : 1.0,
            ),
            boxShadow: active && !widget.isFlatSurface
                ? [
                    BoxShadow(
                      color: widget.accent.withValues(alpha: 0.35),
                      blurRadius: 14,
                      spreadRadius: 1,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          alignment: Alignment.center,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              widget.builder(active),
              if (active && !widget.isCircle)
                Positioned.fill(
                  child: AnimatedBuilder(
                    animation: _rippleAnimation,
                    builder: (context, child) {
                      return Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(widget.borderRadius),
                          gradient: RadialGradient(
                            center: Alignment.center,
                            radius: _rippleAnimation.value * 1.5,
                            colors: [
                              widget.accent.withValues(alpha: 0.0),
                              widget.accent.withValues(alpha: 0.15 * (1 - _rippleAnimation.value)),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
