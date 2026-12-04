import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/sos_service.dart';
import '../services/sound_service.dart';
import '../theme/stationery_theme.dart';
import '../widgets_3d/bouncy_tap.dart';
import '../widgets_3d/smooth_radial_gauge.dart';

/// ---------------------------------------------------------------------------
/// TOOLER SOS EMERGENCY & CYBER CELL SCREEN
/// - First-open cached country emergency contacts + Cyber Cell phone/web/mail
/// - Pinned US Emergency (911) bar always at the bottom regardless of country
/// - Big RED Tap-and-Hold SOS Siren button with hold countdown ring
/// - Flash Mode Toggle right beside SOS (Continuous first, SOS, HELP, DANGER)
///   with synchronized Morse screen blink & hardware camera flash
/// - Side Settings Menu for Screen Glow, Screen Flash, Siren Flash SOS & Hold s
/// - Auto-appearing Slide-to-Stop bar & auto-downloaded last-location .txt
/// ---------------------------------------------------------------------------
class SosScreen extends StatefulWidget {
  final StationeryTheme theme;
  final SosService? service;

  const SosScreen({
    super.key,
    required this.theme,
    this.service,
  });

  @override
  State<SosScreen> createState() => _SosScreenState();
}

class _SosScreenState extends State<SosScreen> with TickerProviderStateMixin {
  late final SosService _service;
  late final AnimationController _glowController;
  late final AnimationController _holdController;
  late final AnimationController _beatController;

  SosLocationSnapshot? _snapshot;
  SosCountryProfile _profile = SosService.buildDirectoryForCountry('IN');
  SosSettings _settings = const SosSettings();
  bool _loading = true;

  // Hold-to-trigger state
  bool _isHolding = false;
  bool _pendingHoldIsFlash = false;
  double _holdProgress = 0.0;

  // Active SOS outputs state
  bool _isSirenRunning = false;
  bool _isFlashSignalRunning = false;
  bool _isScreenBlinkLit = false;
  Timer? _blinkTimer;
  int _blinkSegmentIndex = 0;

  // Slide-to-stop gesture state
  double _slideProgress = 0.0;

  // Status feedback
  String? _savedTxtBanner;
  String? _holdHintMessage;

  static const Color _sosRed = Color(0xFFEF4444);
  static const Color _sosDeepRed = Color(0xFFB91C1C);

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? SosService();
    _glowController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _beatController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 780),
    );
    _holdController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    );
    _holdController.addListener(() {
      if (mounted && _isHolding) {
        setState(() => _holdProgress = _holdController.value);
      }
    });
    _holdController.addStatusListener((status) {
      if (status == AnimationStatus.completed && _isHolding && mounted) {
        final isFlash = _pendingHoldIsFlash;
        _isHolding = false;
        _holdProgress = 0.0;
        if (isFlash) {
          _activateFlashSignal();
        } else {
          _activateSiren();
        }
      }
    });
    _initData();
  }

  @override
  void dispose() {
    _blinkTimer?.cancel();
    _glowController.dispose();
    _beatController.dispose();
    _holdController.dispose();
    super.dispose();
  }

  bool get _anySosActive => _isSirenRunning || _isFlashSignalRunning;

  Future<void> _initData() async {
    final settings = await _service.loadSettings();
    final snap = await _service.syncOnceIfNeeded();
    if (!mounted) return;
    setState(() {
      _settings = settings;
      _snapshot = snap;
      _profile = SosService.buildDirectoryForCountry(snap.countryCode);
      _loading = false;
    });
  }

  Future<void> _updateSettings(SosSettings next) async {
    setState(() => _settings = next);
    await _service.saveSettings(next);

    // Dynamically apply pattern/blink updates if Flash Signal is running
    if (_isFlashSignalRunning) {
      await _service.startFlashPattern(next.flashPattern);
      _restartBlinkLoop();
    } else if (_isSirenRunning) {
      _restartBlinkLoop();
    }
  }

  // ===========================================================================
  // HOLD GESTURE & SOS ACTIVATION LOGIC
  // ===========================================================================

  void _syncBeatAnimation() {
    if (_isHolding || _anySosActive) {
      if (!_beatController.isAnimating) {
        _beatController.repeat();
      }
    } else {
      _beatController.stop();
      _beatController.reset();
    }
  }

  void _onSosPointerDown() {
    if (_anySosActive) return;

    SoundService().playTap();
    if (_settings.flashModeEnabled) {
      // Visual Flash mode activates quickly on short hold/tap
      _startHoldProgress(targetMs: 450, isFlashActivation: true);
    } else {
      final holdMs = _settings.holdDurationSeconds * 1000;
      _startHoldProgress(targetMs: holdMs, isFlashActivation: false);
    }
  }

  void _onSosPointerUpOrCancel() {
    if (!_isHolding) return;
    _holdController.stop();
    _holdController.reset();

    if (!_anySosActive) {
      setState(() {
        _isHolding = false;
        _holdProgress = 0.0;
        _holdHintMessage = _settings.flashModeEnabled
            ? 'Hold briefly to start ${_settings.flashPattern.label} Flash'
            : 'Keep holding for ${_settings.holdDurationSeconds}s to trigger Siren';
      });
    } else {
      setState(() {
        _isHolding = false;
        _holdProgress = 0.0;
      });
    }
    _syncBeatAnimation();
  }

  void _startHoldProgress({
    required int targetMs,
    required bool isFlashActivation,
  }) {
    _pendingHoldIsFlash = isFlashActivation;
    _holdController.duration = Duration(milliseconds: targetMs);
    setState(() {
      _isHolding = true;
      _holdProgress = 0.02;
      _holdHintMessage = null;
    });
    _syncBeatAnimation();
    _holdController.forward(from: 0.0);
  }

  Future<void> _activateSiren() async {
    SoundService().playClick();
    setState(() {
      _isSirenRunning = true;
      _isFlashSignalRunning = false;
      _slideProgress = 0.0;
      _holdHintMessage = null;
    });
    _syncGlowAnimation();
    _syncBeatAnimation();
    _restartBlinkLoop();

    await _service.startSiren(flashSos: _settings.sirenTorchSosEnabled);
    await _triggerAutoLocationDownload('Loud SOS Siren');
  }

  Future<void> _activateFlashSignal() async {
    SoundService().playClick();
    setState(() {
      _isFlashSignalRunning = true;
      _isSirenRunning = false;
      _slideProgress = 0.0;
      _holdHintMessage = null;
    });
    _syncGlowAnimation();
    _syncBeatAnimation();
    _restartBlinkLoop();

    await _service.startFlashPattern(_settings.flashPattern);
    await _triggerAutoLocationDownload(
      'Flash Signal (${_settings.flashPattern.label})',
    );
  }

  Future<void> _stopActiveSos() async {
    SoundService().playSuccess();
    _blinkTimer?.cancel();
    _blinkTimer = null;
    _glowController.stop();
    _glowController.reset();

    setState(() {
      _isSirenRunning = false;
      _isFlashSignalRunning = false;
      _isScreenBlinkLit = false;
      _slideProgress = 0.0;
      _holdProgress = 0.0;
    });
    _syncBeatAnimation();

    await _service.stopAllSosOutputs();
  }

  Future<void> _triggerAutoLocationDownload(String modeLabel) async {
    if (!_settings.autoDownloadLocationTxt) return;
    final snap = _snapshot ??
        SosLocationSnapshot(
          countryCode: _profile.countryCode,
          countryName: _profile.countryName,
          syncedAt: DateTime.now(),
        );
    final res = await _service.downloadLastLocationTxt(
      fallbackSnapshot: snap,
      triggerModeLabel: modeLabel,
    );
    if (!mounted) return;
    if (res.ok) {
      setState(() {
        _savedTxtBanner = 'Location TXT saved: ${res.savedPath}';
      });
    } else {
      setState(() {
        _savedTxtBanner = res.error ?? 'Location TXT saved locally';
      });
    }
  }

  void _syncGlowAnimation() {
    if (_anySosActive && _settings.screenGlowEnabled) {
      if (!_glowController.isAnimating) {
        _glowController.repeat(reverse: true);
      }
    } else {
      _glowController.stop();
      _glowController.reset();
    }
  }

  void _restartBlinkLoop() {
    _blinkTimer?.cancel();
    _blinkTimer = null;
    _blinkSegmentIndex = 0;

    final bool shouldBlinkScreen = (_isSirenRunning &&
            _settings.sirenScreenFlashEnabled) ||
        (_isFlashSignalRunning && _settings.flashModeScreenBlink);

    if (!shouldBlinkScreen) {
      if (mounted) setState(() => _isScreenBlinkLit = false);
      return;
    }

    // Siren uses continuous urgent screen flash or SOS Morse; Flash mode follows selected pattern
    final pattern = _isFlashSignalRunning
        ? _settings.flashPattern
        : (_settings.sirenTorchSosEnabled
            ? SosFlashPattern.sos
            : SosFlashPattern.continuous);
    final segments = SosService.buildBlinkSegments(pattern);
    if (segments.isEmpty) return;

    void scheduleNext() {
      if (!mounted || !_anySosActive) {
        if (mounted) setState(() => _isScreenBlinkLit = false);
        return;
      }
      final seg = segments[_blinkSegmentIndex % segments.length];
      _blinkSegmentIndex = (_blinkSegmentIndex + 1) % segments.length;
      setState(() => _isScreenBlinkLit = seg.on);
      _blinkTimer = Timer(Duration(milliseconds: seg.durationMs), scheduleNext);
    }

    scheduleNext();
  }

  Future<void> _showCountryPicker() async {
    SoundService().playTap();
    final theme = widget.theme;
    final entries = SosService.countryNames.entries.toList()
      ..sort((a, b) => a.value.compareTo(b.value));

    final chosen = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: theme.cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
                child: Row(
                  children: [
                    Icon(Icons.public_rounded, color: theme.primary, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Select Country Directory',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: theme.text,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => Navigator.of(ctx).pop('__RESYNC__'),
                      icon: const Icon(Icons.my_location_rounded, size: 16),
                      label: const Text('GPS Sync'),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: entries.length,
                  itemBuilder: (_, i) {
                    final e = entries[i];
                    final selected = e.key == _profile.countryCode;
                    return ListTile(
                      dense: true,
                      leading: CircleAvatar(
                        radius: 15,
                        backgroundColor: selected
                            ? _sosRed.withValues(alpha: 0.16)
                            : theme.lavenderCard,
                        child: Text(
                          e.key,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: selected ? _sosRed : theme.text,
                          ),
                        ),
                      ),
                      title: Text(
                        e.value,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13.5,
                          fontWeight:
                              selected ? FontWeight.w800 : FontWeight.w600,
                          color: theme.text,
                        ),
                      ),
                      trailing: selected
                          ? const Icon(Icons.check_circle_rounded,
                              color: _sosRed, size: 19)
                          : null,
                      onTap: () => Navigator.of(ctx).pop(e.key),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );

    if (chosen == null || !mounted) return;
    setState(() => _loading = true);
    final updatedSnap = chosen == '__RESYNC__'
        ? await _service.forceRefreshLocation()
        : await _service.forceRefreshLocation(overrideCountryCode: chosen);
    if (!mounted) return;
    setState(() {
      _snapshot = updatedSnap;
      _profile = SosService.buildDirectoryForCountry(updatedSnap.countryCode);
      _loading = false;
    });
  }

  Future<void> _showSosSettingsMenu() async {
    SoundService().playTap();
    final theme = widget.theme;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: theme.cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            void commit(SosSettings updated) {
              setModalState(() {});
              _updateSettings(updated);
            }

            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(modalCtx).size.height * 0.78,
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 42,
                        height: 4,
                        decoration: BoxDecoration(
                          color: theme.border,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: _sosRed.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.tune_rounded,
                            color: _sosRed,
                            size: 19,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'SOS Siren & Flash Controls',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: theme.text,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    _MenuSwitchTile(
                      switchKey: const ValueKey('sos_opt_screen_glow'),
                      theme: theme,
                      title: 'Screen Side Glow',
                      subtitle: 'Illuminate glowing red frame around display edges',
                      value: _settings.screenGlowEnabled,
                      onChanged: (v) =>
                          commit(_settings.copyWith(screenGlowEnabled: v)),
                    ),
                    const SizedBox(height: 8),
                    _MenuSwitchTile(
                      switchKey: const ValueKey('sos_opt_siren_screen_flash'),
                      theme: theme,
                      title: 'Screen Flash on Siren',
                      subtitle: 'Strobe display brightness while emergency siren sounds',
                      value: _settings.sirenScreenFlashEnabled,
                      onChanged: (v) =>
                          commit(_settings.copyWith(sirenScreenFlashEnabled: v)),
                    ),
                    const SizedBox(height: 8),
                    _MenuSwitchTile(
                      switchKey: const ValueKey('sos_opt_siren_torch_sos'),
                      theme: theme,
                      title: 'Flash SOS Blink with Siren',
                      subtitle: 'Camera torch blinks Morse SOS continuously during siren',
                      value: _settings.sirenTorchSosEnabled,
                      onChanged: (v) =>
                          commit(_settings.copyWith(sirenTorchSosEnabled: v)),
                    ),
                    const SizedBox(height: 8),
                    _MenuSwitchTile(
                      switchKey: const ValueKey('sos_opt_flash_screen_blink'),
                      theme: theme,
                      title: 'Screen Blink in Flash Mode',
                      subtitle:
                          'Display blinks matching Continuous or Morse code pattern',
                      value: _settings.flashModeScreenBlink,
                      onChanged: (v) =>
                          commit(_settings.copyWith(flashModeScreenBlink: v)),
                    ),
                    const SizedBox(height: 8),
                    _MenuSwitchTile(
                      switchKey: const ValueKey('sos_opt_auto_txt'),
                      theme: theme,
                      title: 'Auto-Save Location .TXT',
                      subtitle:
                          'Save last GPS snapshot into Downloads/Tooler_SOS on SOS press',
                      value: _settings.autoDownloadLocationTxt,
                      onChanged: (v) =>
                          commit(_settings.copyWith(autoDownloadLocationTxt: v)),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Siren Hold Delay',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: theme.text,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [1, 2, 3, 5].map((sec) {
                        final selected = _settings.holdDurationSeconds == sec;
                        return ChoiceChip(
                          key: ValueKey('sos_opt_hold_$sec'),
                          label: Text('${sec}s Hold'),
                          selected: selected,
                          selectedColor: _sosRed.withValues(alpha: 0.2),
                          labelStyle: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: selected ? _sosRed : theme.text,
                          ),
                          onSelected: (_) => commit(
                            _settings.copyWith(holdDurationSeconds: sec),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Flash Signal Pattern (Continuous / Morse Code)',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: theme.text,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: SosFlashPattern.values.map((pat) {
                        final selected = _settings.flashPattern == pat;
                        return ChoiceChip(
                          key: ValueKey('sos_menu_pat_${pat.key}'),
                          label: Text(pat.label),
                          selected: selected,
                          selectedColor: _sosRed.withValues(alpha: 0.2),
                          labelStyle: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: selected ? _sosRed : theme.text,
                          ),
                          onSelected: (_) =>
                              commit(_settings.copyWith(flashPattern: pat)),
                        );
                      }).toList(),
                    ),
                  ],
                ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;

    return Stack(
      children: [
        Scaffold(
          backgroundColor: theme.bg,
          body: SafeArea(
            child: _loading
                ? const Center(
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: _sosRed,
                    ),
                  )
                : SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // 1. BIG RED HOLD SOS HERO + SIDE FLASH TOGGLE + MENU
                        _buildSosHeroCard(theme),

                        if (_savedTxtBanner != null) ...[
                          const SizedBox(height: 10),
                          _buildSavedTxtChip(theme),
                        ],

                        const SizedBox(height: 14),

                        // 2. DETECTED COUNTRY HEADER (ONCE-SYNCED) + SWITCHER
                        _buildCountryDirectoryHeader(theme),

                        const SizedBox(height: 10),

                        // 3. LOCAL EMERGENCY CONTACTS + CYBER CELL BARS + US 911 AT BOTTOM
                        ..._profile.contacts.map(
                          (entry) => _buildEmergencyContactBar(theme, entry),
                        ),
                      ],
                    ),
                  ),
          ),
        ),

        // 4. SCREEN SIDE GLOW OVERLAY (NON-INTERFERING VISUAL PERIMETER GLOW)
        if (_anySosActive && _settings.screenGlowEnabled)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _glowController,
                builder: (_, __) {
                  final pulse = 0.45 + (_glowController.value * 0.45);
                  return Container(
                    key: const ValueKey('sos_screen_glow_overlay'),
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: _sosRed.withValues(alpha: pulse),
                        width: 10,
                      ),
                      gradient: RadialGradient(
                        radius: 1.05,
                        colors: [
                          Colors.transparent,
                          _sosRed.withValues(alpha: pulse * 0.28),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),

        // 5. SYNCHRONIZED SCREEN BLINK / STROBE OVERLAY (CONTINUOUS OR MORSE)
        if (_anySosActive && _isScreenBlinkLit)
          Positioned.fill(
            child: IgnorePointer(
              child: Container(
                key: const ValueKey('sos_screen_blink_overlay'),
                color: (_isFlashSignalRunning
                        ? Colors.white
                        : _sosRed)
                    .withValues(alpha: 0.38),
              ),
            ),
          ),

        // 6. AUTO-APPEARING SLIDE-TO-STOP BAR AT BOTTOM WHILE SOS ACTIVE
        if (_anySosActive)
          Positioned(
            left: 16,
            right: 16,
            bottom: 18,
            child: SafeArea(
              child: _buildSlideToStopBar(theme),
            ),
          ),
      ],
    );
  }

  Widget _buildSosHeroCard(StationeryTheme theme) {
    final bool isFlash = _settings.flashModeEnabled;
    final String idleOrActiveText;
    if (_isSirenRunning) {
      idleOrActiveText = 'SIREN RINGING';
    } else if (_isFlashSignalRunning) {
      idleOrActiveText = '${_settings.flashPattern.label.toUpperCase()} FLASH ACTIVE';
    } else if (_isHolding) {
      if (isFlash) {
        idleOrActiveText =
            'Holding Flash • ${(_holdProgress * 100).round()}%';
      } else {
        final totalSec = _settings.holdDurationSeconds;
        final remain =
            (totalSec * (1.0 - _holdProgress)).clamp(0.0, totalSec.toDouble());
        idleOrActiveText =
            'Hold ${remain.toStringAsFixed(1)}s / ${totalSec}s for Siren';
      }
    } else if (isFlash) {
      idleOrActiveText = 'Hold to Blink ${_settings.flashPattern.label}';
    } else {
      idleOrActiveText = 'Hold ${_settings.holdDurationSeconds}s for Siren';
    }

    final String statusLine =
        (!_isHolding && !_anySosActive && _holdHintMessage != null)
            ? _holdHintMessage!
            : idleOrActiveText;

    return Padding(
      key: const ValueKey('sos_hero_transparent_stage'),
      padding: const EdgeInsets.fromLTRB(0, 6, 0, 4),
      child: Column(
        children: [
          // Top row: Left Flash Mode | Center Unboxed SmoothRadialGauge + Circular SOS (Only SOS + Beat Ring) | Right Menu (Icon + Menu Only)
          LayoutBuilder(
            builder: (context, constraints) {
              final sideWidth = constraints.maxWidth < 340 ? 54.0 : 58.0;
              final availableCenter =
                  math.max(164.0, constraints.maxWidth - (sideWidth * 2) - 8);
              final gaugeSize = availableCenter.clamp(164.0, 236.0);
              final innerDiameter = (gaugeSize - 72.0).clamp(108.0, 162.0);
              final coreSize = (innerDiameter * 0.77).clamp(86.0, 124.0);

              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // LEFT: Flash / Visual Mode Toggle beside big SOS Gauge
                  _SideHeroActionPill(
                    pillKey: const ValueKey('sos_flash_mode_toggle'),
                    theme: theme,
                    width: sideWidth,
                    icon: isFlash
                        ? Icons.flashlight_on_rounded
                        : Icons.flashlight_off_outlined,
                    label: isFlash ? 'Flash\nON' : 'Flash\nMode',
                    isSelected: isFlash,
                    onTap: () {
                      SoundService().playTap();
                      final nextFlash = !_settings.flashModeEnabled;
                      _updateSettings(
                        _settings.copyWith(flashModeEnabled: nextFlash),
                      );
                    },
                  ),

                  // CENTER: Large Unboxed Radial/Half-Circle Gauge + Beat Circular SOS Button
                  Listener(
                    key: const ValueKey('sos_main_red_button'),
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: (_) => _onSosPointerDown(),
                    onPointerUp: (_) => _onSosPointerUpOrCancel(),
                    onPointerCancel: (_) => _onSosPointerUpOrCancel(),
                    child: AnimatedBuilder(
                      animation: _beatController,
                      builder: (context, coreButton) {
                        final bool isBeating = _isHolding || _anySosActive;
                        final double t = _beatController.value;
                        double beatPulse = 0.0;
                        if (isBeating) {
                          // Realistic double lub-dub beat when pressed or active
                          if (t >= 0.05 && t < 0.27) {
                            beatPulse =
                                math.sin((t - 0.05) / 0.22 * math.pi) * 0.065;
                          } else if (t >= 0.33 && t < 0.55) {
                            beatPulse =
                                math.sin((t - 0.33) / 0.22 * math.pi) * 0.04;
                          }
                        }

                        final activeProg = _anySosActive ? 1.0 : _holdProgress;

                        return SizedBox(
                          width: gaugeSize,
                          height: gaugeSize,
                          child: SmoothRadialGauge(
                            size: gaugeSize,
                            progress: activeProg,
                            gaugeColor:
                                _anySosActive ? Colors.white : _sosRed,
                            primaryColor: const Color(0xFFF87171),
                            trackColor: _sosRed.withValues(
                              alpha: theme.isDark ? 0.24 : 0.18,
                            ),
                            endBenchmarkColor: _sosDeepRed,
                            strokeWidth: 11.0,
                            smoothDamping: false,
                            enableAutoPeakHold: false,
                            showRestingPointer: true,
                            center: SizedBox(
                              width: innerDiameter,
                              height: innerDiameter,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  CustomPaint(
                                    key: const ValueKey(
                                      'sos_hold_progress_ring',
                                    ),
                                    size: Size(innerDiameter, innerDiameter),
                                    painter: _HoldRingPainter(
                                      progress: activeProg,
                                      ringColor: _anySosActive
                                          ? Colors.white
                                          : _sosRed,
                                      trackColor: _sosRed.withValues(
                                        alpha: theme.isDark ? 0.22 : 0.16,
                                      ),
                                      segments: isFlash
                                          ? 1
                                          : _settings.holdDurationSeconds,
                                      coreRadius: coreSize / 2,
                                      beatPhase: t,
                                      isBeating: isBeating,
                                      isActive: _anySosActive,
                                    ),
                                  ),
                                  Transform.scale(
                                    scale: 1.0 + beatPulse,
                                    child: coreButton,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                      child: Container(
                        width: coreSize,
                        height: coreSize,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const RadialGradient(
                            colors: [Color(0xFFF87171), _sosRed, _sosDeepRed],
                            radius: 0.9,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: _sosRed.withValues(
                                alpha: (_isHolding || _anySosActive)
                                    ? 0.58
                                    : 0.40,
                              ),
                              blurRadius:
                                  (_isHolding || _anySosActive) ? 24 : 15,
                              spreadRadius:
                                  (_isHolding || _anySosActive) ? 3 : 1,
                            ),
                          ],
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          'SOS',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 28,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 2.0,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),

                  // RIGHT: Settings Menu Button (Only Menu + Icon, NO seconds)
                  _SideHeroActionPill(
                    pillKey: const ValueKey('sos_settings_menu_btn'),
                    theme: theme,
                    width: sideWidth,
                    icon: Icons.tune_rounded,
                    label: 'Menu',
                    isSelected: false,
                    onTap: _showSosSettingsMenu,
                  ),
                ],
              );
            },
          ),

          const SizedBox(height: 10),

          // Seconds & Hold Progress Indicator strictly BELOW the SOS circle
          Container(
            key: const ValueKey('sos_hold_status_pill'),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: (_isHolding || _anySosActive)
                  ? _sosRed.withValues(alpha: theme.isDark ? 0.22 : 0.12)
                  : theme.cardBg,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: (_isHolding || _anySosActive)
                    ? _sosRed.withValues(alpha: 0.65)
                    : theme.border,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isFlash
                      ? Icons.flashlight_on_rounded
                      : Icons.timer_outlined,
                  size: 14,
                  color: (_isHolding || _anySosActive)
                      ? _sosRed
                      : theme.textSecondary,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    statusLine,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: (_isHolding || _anySosActive)
                          ? _sosRed
                          : theme.text,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Pattern selector + Screen Blink option directly visible when Flash toggle ON
          if (isFlash) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              decoration: BoxDecoration(
                color: theme.cardBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _sosRed.withValues(alpha: 0.3)),
              ),
              child: Column(
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Flash Pattern (First: Continuous • Morse Codes):',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: theme.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 7,
                    runSpacing: 7,
                    alignment: WrapAlignment.center,
                    children: SosFlashPattern.values.map((pat) {
                      final selected = _settings.flashPattern == pat;
                      return BouncyTap(
                        key: ValueKey('sos_pattern_chip_${pat.key}'),
                        onTap: () {
                          SoundService().playTap();
                          _updateSettings(_settings.copyWith(flashPattern: pat));
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: selected ? _sosRed : theme.bg,
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(
                              color: selected ? _sosRed : theme.border,
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                pat.label,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: selected ? Colors.white : theme.text,
                                ),
                              ),
                              Text(
                                pat.morseNotation,
                                style: GoogleFonts.jetBrainsMono(
                                  fontSize: 9.5,
                                  color: selected
                                      ? Colors.white.withValues(alpha: 0.9)
                                      : theme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(
                        Icons.phonelink_ring_rounded,
                        size: 16,
                        color: theme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Screen Blink with ${_settings.flashPattern.label}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: theme.text,
                          ),
                        ),
                      ),
                      Switch.adaptive(
                        key: const ValueKey('sos_flash_screen_blink_toggle'),
                        value: _settings.flashModeScreenBlink,
                        activeTrackColor: _sosRed,
                        onChanged: (v) => _updateSettings(
                          _settings.copyWith(flashModeScreenBlink: v),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSavedTxtChip(StationeryTheme theme) {
    return Container(
      key: const ValueKey('sos_saved_txt_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xFF10B981).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: const Color(0xFF10B981).withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.download_done_rounded,
            size: 18,
            color: Color(0xFF10B981),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _savedTxtBanner!,
              maxLines: 2,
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
    );
  }

  Widget _buildCountryDirectoryHeader(StationeryTheme theme) {
    final cityText = (_snapshot?.city ?? '').trim();
    final locationLabel = cityText.isNotEmpty
        ? '${_profile.countryName} (${_profile.countryCode}) • $cityText'
        : '${_profile.countryName} (${_profile.countryCode})';

    return Row(
      children: [
        const Icon(Icons.emergency_share_rounded, color: _sosRed, size: 18),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                locationLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: theme.text,
                ),
              ),
              Text(
                'Cached region emergency & Cyber Cell directory',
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
        const SizedBox(width: 8),
        BouncyTap(
          key: const ValueKey('sos_country_picker_btn'),
          onTap: _showCountryPicker,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: theme.lavenderCard,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: theme.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.public_rounded, size: 14, color: theme.primary),
                const SizedBox(width: 5),
                Text(
                  _profile.countryCode,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: theme.text,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEmergencyContactBar(
    StationeryTheme theme,
    SosContactEntry entry,
  ) {
    final IconData actionIcon;
    final IconData leadingIcon;
    final Color badgeColor;

    switch (entry.actionType) {
      case SosContactActionType.phone:
        actionIcon = Icons.call_rounded;
        break;
      case SosContactActionType.website:
        actionIcon = Icons.language_rounded;
        break;
      case SosContactActionType.email:
        actionIcon = Icons.mail_rounded;
        break;
    }

    if (entry.isUsGlobalFallback) {
      leadingIcon = Icons.shield_rounded;
      badgeColor = const Color(0xFF2563EB);
    } else if (entry.isCyberCell) {
      leadingIcon = entry.actionType == SosContactActionType.email
          ? Icons.alternate_email_rounded
          : (entry.actionType == SosContactActionType.website
              ? Icons.security_rounded
              : Icons.support_agent_rounded);
      badgeColor = const Color(0xFF7C3AED);
    } else {
      leadingIcon = Icons.local_hospital_rounded;
      badgeColor = _sosRed;
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: BouncyTap(
        key: ValueKey('sos_contact_bar_${entry.id}'),
        onTap: () {
          SoundService().playClick();
          _service.launchContactEntry(entry);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
          decoration: BoxDecoration(
            color: entry.isUsGlobalFallback ? theme.lavenderCard : theme.cardBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: entry.isUsGlobalFallback
                  ? badgeColor.withValues(alpha: 0.45)
                  : theme.border,
              width: 1.15,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(leadingIcon, color: badgeColor, size: 19),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: theme.text,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      entry.value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: badgeColor,
                      ),
                    ),
                    if (entry.subtitle.isNotEmpty)
                      Text(
                        entry.subtitle,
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
              const SizedBox(width: 10),
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(actionIcon, color: badgeColor, size: 19),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSlideToStopBar(StationeryTheme theme) {
    return Container(
      key: const ValueKey('sos_slide_to_stop'),
      height: 60,
      decoration: BoxDecoration(
        color: const Color(0xFF18181B).withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: _sosRed, width: 1.8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 18,
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          const thumbSize = 48.0;
          const pad = 6.0;
          final maxDrag =
              math.max(1.0, constraints.maxWidth - thumbSize - pad * 2);

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragUpdate: (details) {
              setState(() {
                _slideProgress =
                    (_slideProgress + details.delta.dx / maxDrag)
                        .clamp(0.0, 1.0);
              });
              if (_slideProgress >= 0.82) {
                _stopActiveSos();
              }
            },
            onHorizontalDragEnd: (_) {
              if (_slideProgress >= 0.82) {
                _stopActiveSos();
              } else {
                setState(() => _slideProgress = 0.0);
              }
            },
            child: Stack(
              alignment: Alignment.center,
              children: [
                Text(
                  _isSirenRunning
                      ? 'Slide to Stop Siren  >>>'
                      : 'Slide to Stop Flash  >>>',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white.withValues(alpha: 0.9),
                    letterSpacing: 0.5,
                  ),
                ),
                Positioned(
                  left: pad + (maxDrag * _slideProgress),
                  top: pad - 1,
                  child: Container(
                    key: const ValueKey('sos_slide_thumb'),
                    width: thumbSize,
                    height: thumbSize,
                    decoration: const BoxDecoration(
                      color: _sosRed,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.double_arrow_rounded,
                      color: Colors.white,
                      size: 24,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _SideHeroActionPill extends StatelessWidget {
  final Key? pillKey;
  final StationeryTheme theme;
  final IconData icon;
  final String label;
  final bool isSelected;
  final double width;
  final VoidCallback onTap;

  const _SideHeroActionPill({
    this.pillKey,
    required this.theme,
    required this.icon,
    required this.label,
    required this.isSelected,
    this.width = 64,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    const activeRed = Color(0xFFEF4444);
    return BouncyTap(
      key: pillKey,
      onTap: onTap,
      child: Container(
        width: width,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 11),
        decoration: BoxDecoration(
          color: isSelected
              ? activeRed.withValues(alpha: 0.16)
              : theme.cardBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? activeRed : theme.border,
            width: 1.2,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 20,
              color: isSelected ? activeRed : theme.text,
            ),
            const SizedBox(height: 5),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 10.5,
                height: 1.15,
                fontWeight: FontWeight.w800,
                color: isSelected ? activeRed : theme.text,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuSwitchTile extends StatelessWidget {
  final Key? switchKey;
  final StationeryTheme theme;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _MenuSwitchTile({
    this.switchKey,
    required this.theme,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: theme.bg,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: theme.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: theme.text,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11,
                    color: theme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Switch.adaptive(
            key: switchKey,
            value: value,
            activeTrackColor: const Color(0xFFEF4444),
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _HoldRingPainter extends CustomPainter {
  final double progress;
  final Color ringColor;
  final Color trackColor;
  final int segments;
  final double coreRadius;
  final double beatPhase;
  final bool isBeating;
  final bool isActive;

  const _HoldRingPainter({
    required this.progress,
    required this.ringColor,
    required this.trackColor,
    required this.segments,
    required this.coreRadius,
    required this.beatPhase,
    required this.isBeating,
    required this.isActive,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerRadius = math.min(size.width, size.height) / 2 - 2;
    final progressRadius = coreRadius + (outerRadius - coreRadius) * 0.42;

    // 1. Concentric Heartbeat Ripple Waves when pressed or active
    if (isBeating) {
      for (final offset in [0.0, 0.5]) {
        final wave = (beatPhase + offset) % 1.0;
        final radius = coreRadius + (outerRadius - coreRadius) * wave;
        final alpha = (1.0 - wave).clamp(0.0, 1.0) * 0.46;
        final wavePaint = Paint()
          ..color = const Color(0xFFEF4444).withValues(alpha: alpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6 - (1.4 * wave);
        canvas.drawCircle(center, radius, wavePaint);
      }
    }

    // 2. Base Track Circular Progress Bar (always visible around core button)
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.5
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, progressRadius, trackPaint);

    // Subtle second-marker ticks showing user hold seconds segmentation
    if (segments > 1) {
      final tickPaint = Paint()
        ..color = const Color(0xFFEF4444).withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6;
      for (int i = 0; i < segments; i++) {
        final angle = -math.pi / 2 + (2 * math.pi * i / segments);
        final p1 = Offset(
          center.dx + (progressRadius - 4.5) * math.cos(angle),
          center.dy + (progressRadius - 4.5) * math.sin(angle),
        );
        final p2 = Offset(
          center.dx + (progressRadius + 4.5) * math.cos(angle),
          center.dy + (progressRadius + 4.5) * math.sin(angle),
        );
        canvas.drawLine(p1, p2, tickPaint);
      }
    }

    // 3. Active Circular Hold Progress Sweep
    final clamped = progress.clamp(0.0, 1.0);
    if (clamped > 0.0) {
      final sweepPaint = Paint()
        ..color = isActive ? Colors.white : ringColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6.8
        ..strokeCap = StrokeCap.round;
      final rect = Rect.fromCircle(center: center, radius: progressRadius);
      canvas.drawArc(
        rect,
        -math.pi / 2,
        2 * math.pi * clamped,
        false,
        sweepPaint,
      );

      if (!isActive) {
        final tipAngle = -math.pi / 2 + 2 * math.pi * clamped;
        final tipOffset = Offset(
          center.dx + progressRadius * math.cos(tipAngle),
          center.dy + progressRadius * math.sin(tipAngle),
        );
        final tipGlow = Paint()
          ..color = Colors.white.withValues(alpha: 0.92)
          ..style = PaintingStyle.fill;
        canvas.drawCircle(tipOffset, 3.6, tipGlow);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HoldRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.ringColor != ringColor ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.segments != segments ||
      oldDelegate.coreRadius != coreRadius ||
      oldDelegate.beatPhase != beatPhase ||
      oldDelegate.isBeating != isBeating ||
      oldDelegate.isActive != isActive;
}
