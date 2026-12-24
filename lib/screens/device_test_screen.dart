import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/device_test_service.dart';
import '../services/sound_service.dart';
import '../theme/stationery_theme.dart';
import '../widgets_3d/bouncy_tap.dart';
import '../widgets_3d/screen_dpi_aspect_card.dart';
import '../widgets_3d/signal_meter_card.dart';

/// ---------------------------------------------------------------------------
/// TOOLER DEVICE TEST & HARDWARE DIAGNOSTICS SCREEN
/// - Modular compact button groups per hardware subsystem:
///   Audio (Main Speaker & Earpiece with randomized tone chime),
///   Screen (Color Banding, Dead/Stuck Pixels, Multi-Touch Grid, Refresh Rate),
///   Flash / Torch (On, Blink, Pulse, SOS), Back & Front Camera live preview,
///   Biometrics (Fingerprint & Face Lock), Haptics Motor,
///   Full Sensor Audit (`Start` button + checkmarks for Gyro, Accel, GPS, BT,
///   Wi-Fi, NFC, IR, Temp, Light, etc.), and backend-conditional Fold Test.
/// ---------------------------------------------------------------------------
class DeviceTestScreen extends StatefulWidget {
  final StationeryTheme theme;
  final DeviceTestService? service;

  const DeviceTestScreen({
    super.key,
    required this.theme,
    this.service,
  });

  @override
  State<DeviceTestScreen> createState() => _DeviceTestScreenState();
}

class _DeviceTestScreenState extends State<DeviceTestScreen>
    with WidgetsBindingObserver {
  late final DeviceTestService _service;

  DeviceCapabilities _caps = const DeviceCapabilities();
  bool _loadingCaps = true;

  // Test pass/status tracking
  final Set<String> _passedTests = <String>{};

  // Speaker test state
  String? _activeSpeakerTarget;
  SpeakerToneResult? _lastToneResult;
  String? _speakerStatus;

  // Flash test state
  String _activeFlashMode = 'off';
  String? _flashStatus;

  // Biometric & Haptics state
  String? _biometricStatus;
  bool? _biometricPassed;
  String? _hapticsStatus;
  String _activeVibrationPattern = '';

  // Sensor audit & live stream state
  bool _isAuditing = false;
  List<SensorAuditItem> _auditResults = const [];
  String? _liveSensorKind;
  String? _liveSensorName;
  LiveSensorSample? _latestSample;
  String? _liveSensorError;
  StreamSubscription<LiveSensorSample>? _sensorSub;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? DeviceTestService();
    WidgetsBinding.instance.addObserver(this);
    _sensorSub = _service.sensorSamplesStream.listen((sample) {
      if (!mounted) return;
      setState(() {
        _latestSample = sample;
        _liveSensorError = null;
      });
    });
    _loadCapabilities();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sensorSub?.cancel();
    _service.stopAll();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _service.stopAll();
      if (mounted) {
        setState(() {
          _activeSpeakerTarget = null;
          _activeFlashMode = 'off';
        });
      }
    }
  }

  Future<void> _loadCapabilities() async {
    final caps = await _service.getHardwareCapabilities();
    if (!mounted) return;
    setState(() {
      _caps = caps;
      _loadingCaps = false;
    });
  }

  Future<void> _playSpeaker(String target) async {
    SoundService().playTap();
    setState(() {
      _activeSpeakerTarget = target;
      _speakerStatus = target == 'earpiece'
          ? 'Playing random tone on earpiece...'
          : 'Playing random tone on main speaker...';
    });
    final res = await _service.playSpeakerTone(target);
    if (!mounted) return;
    setState(() {
      _activeSpeakerTarget = null;
      _lastToneResult = res;
      if (res.ok) {
        _passedTests.add('speaker_$target');
        final chLabel = target == 'earpiece' ? 'Earpiece' : 'Main Speaker';
        _speakerStatus =
            '$chLabel played ${res.frequencyHz} Hz + ${res.secondFrequencyHz} Hz';
      } else {
        _speakerStatus = res.error ?? 'Failed to play tone on $target';
      }
    });
  }

  Future<void> _setFlash(String mode) async {
    SoundService().playTap();
    final res = await _service.setFlashMode(mode);
    if (!mounted) return;
    setState(() {
      if (res.ok) {
        _activeFlashMode = res.mode;
        if (res.mode != 'off') {
          _passedTests.add('flash_${res.mode}');
          _flashStatus = 'Flash mode active: ${res.mode.toUpperCase()}';
        } else {
          _flashStatus = 'Flash turned off';
        }
      } else {
        _activeFlashMode = 'off';
        _flashStatus = res.error ?? 'Flash hardware unavailable';
      }
    });
  }

  Future<void> _triggerVibration(String pattern) async {
    SoundService().playTap();
    setState(() => _activeVibrationPattern = pattern);
    final res = await _service.testVibration(pattern);
    if (!mounted) return;
    setState(() {
      if (res.ok && res.hasVibrator) {
        _passedTests.add('haptics_$pattern');
        _hapticsStatus = res.detail.isNotEmpty
            ? res.detail
            : '${pattern.toUpperCase()} pulse fired';
      } else {
        _hapticsStatus = res.detail.isNotEmpty
            ? res.detail
            : 'No vibrator motor detected';
      }
    });
  }

  Future<void> _testBiometric(String kind) async {
    SoundService().playTap();
    final label = kind == 'face' ? 'Face Lock' : 'Fingerprint';
    setState(() {
      _biometricStatus = 'Waiting for $label verification...';
      _biometricPassed = null;
    });
    final res = await _service.testBiometric(kind);
    if (!mounted) return;
    setState(() {
      _biometricPassed = res.passed;
      if (res.passed) {
        _passedTests.add('bio_$kind');
      }
      _biometricStatus = res.detail.isNotEmpty
          ? '$label: ${res.detail}'
          : (res.passed ? '$label verified' : '$label check incomplete');
    });
  }

  Future<void> _runFullAudit() async {
    SoundService().playTap();
    setState(() {
      _isAuditing = true;
    });
    final items = await _service.runFullSensorAudit();
    if (!mounted) return;
    setState(() {
      _auditResults = items;
      _isAuditing = false;
      if (items.isNotEmpty) {
        _passedTests.add('sensor_audit');
      }
    });
  }

  Future<void> _toggleLiveSensor(String kind) async {
    SoundService().playTap();
    if (_liveSensorKind == kind) {
      await _service.stopLiveSensorStream();
      if (!mounted) return;
      setState(() {
        _liveSensorKind = null;
        _liveSensorName = null;
        _latestSample = null;
        _liveSensorError = null;
      });
      return;
    }

    setState(() {
      _liveSensorKind = kind;
      _liveSensorName = null;
      _latestSample = null;
      _liveSensorError = null;
    });

    final res = await _service.startLiveSensorStream(kind);
    if (!mounted) return;
    if (res.ok) {
      setState(() {
        _liveSensorName = res.sensorName ?? kind.toUpperCase();
        _passedTests.add('sensor_$kind');
      });
    } else {
      setState(() {
        _liveSensorKind = null;
        _liveSensorError = res.error ?? '$kind sensor not available';
      });
    }
  }

  Future<void> _openCameraModal(String facing) async {
    SoundService().playTap();
    CameraPreviewInfo? preview;
    bool initialized = false;
    bool closing = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            if (!initialized) {
              initialized = true;
              _service.openCameraPreview(facing).then((info) {
                if (!closing && ctx.mounted) {
                  setModalState(() => preview = info);
                  if (info.ok && mounted) {
                    setState(() => _passedTests.add('cam_$facing'));
                  }
                }
              });
            }

            final title = facing == 'front' ? 'Front Camera' : 'Back Camera';
            final theme = widget.theme;

            return Dialog(
              backgroundColor: theme.cardBg,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(color: theme.border, width: 1.2),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          facing == 'front'
                              ? Icons.camera_front_rounded
                              : Icons.camera_rear_rounded,
                          color: theme.primary,
                          size: 22,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            title,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: theme.text,
                            ),
                          ),
                        ),
                        if (preview != null && preview!.sensorMp.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: theme.primary.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              preview!.sensorMp,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: theme.primary,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        height: 260,
                        color: Colors.black,
                        alignment: Alignment.center,
                        child: _buildCameraBody(preview, theme),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (preview != null && preview!.ok)
                      Text(
                        'Capture buffer: ${preview!.width}×${preview!.height} • Orientation ${preview!.sensorOrientation}°',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11,
                          color: theme.textSecondary,
                        ),
                      ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () {
                              Navigator.of(dialogCtx).pop();
                            },
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(color: theme.border),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: Text(
                              'Close',
                              style: GoogleFonts.plusJakartaSans(
                                fontWeight: FontWeight.w700,
                                color: theme.text,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton(
                            onPressed: () {
                              if (mounted) {
                                setState(
                                  () => _passedTests.add('cam_$facing'),
                                );
                              }
                              Navigator.of(dialogCtx).pop();
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: theme.primary,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: Text(
                              'Mark OK',
                              style: GoogleFonts.plusJakartaSans(
                                fontWeight: FontWeight.w700,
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

    closing = true;
    await _service.closeCameraPreview();
  }

  Widget _buildCameraBody(CameraPreviewInfo? preview, StationeryTheme theme) {
    if (preview == null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(strokeWidth: 2.5, color: theme.primary),
          const SizedBox(height: 10),
          Text(
            'Starting Camera2 session...',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              color: Colors.white70,
            ),
          ),
        ],
      );
    }

    if (!preview.ok || preview.textureId < 0) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.videocam_off_rounded,
              color: Color(0xFFF87171),
              size: 36,
            ),
            const SizedBox(height: 8),
            Text(
              preview.error ?? 'Camera sensor could not start.',
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ],
        ),
      );
    }

    final aspect = (preview.width > 0 && preview.height > 0)
        ? (preview.sensorOrientation == 90 || preview.sensorOrientation == 270
            ? preview.height / preview.width
            : preview.width / preview.height)
        : 3 / 4;

    return AspectRatio(
      aspectRatio: aspect.clamp(0.5, 2.0),
      child: RotatedBox(
        quarterTurns: (preview.sensorOrientation ~/ 90) % 4,
        child: Texture(textureId: preview.textureId),
      ),
    );
  }

  Future<void> _openFullScreenTest(String kind) async {
    SoundService().playTap();
    bool? passed;
    switch (kind) {
      case 'banding':
        passed = await Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) => const _ColorBandingTestPage(),
          ),
        );
        break;
      case 'pixels':
        passed = await Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) => const _DeadPixelTestPage(),
          ),
        );
        break;
      case 'touch':
        passed = await Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) => const _MultiTouchTestPage(),
          ),
        );
        break;
      case 'refresh':
        passed = await Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) => _RefreshRateScrollTestPage(
              claimedHz: _caps.activeRefreshHz,
              supportedHz: _caps.supportedRefreshHz,
              theme: widget.theme,
            ),
          ),
        );
        break;
    }
    if (passed == true && mounted) {
      setState(() => _passedTests.add('screen_$kind'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    return Scaffold(
      backgroundColor: theme.bg,
      body: SafeArea(
        child: _loadingCaps
            ? Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: theme.primary,
                ),
              )
            : SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildSummaryBanner(theme),
                    const SizedBox(height: 14),
                    _buildSectionCard(
                      theme: theme,
                      icon: Icons.volume_up_rounded,
                      title: 'Speakers & Earpiece',
                      subtitle: 'Plays randomized chime frequencies per output',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _SmallTestButton(
                                buttonKey: const ValueKey('dt_btn_speaker_main'),
                                theme: theme,
                                icon: Icons.speaker_rounded,
                                label: _activeSpeakerTarget == 'main'
                                    ? 'Playing...'
                                    : 'Main Speaker',
                                isActive: _activeSpeakerTarget == 'main',
                                isPassed: _passedTests.contains('speaker_main'),
                                onTap: () => _playSpeaker('main'),
                              ),
                              _SmallTestButton(
                                buttonKey:
                                    const ValueKey('dt_btn_speaker_earpiece'),
                                theme: theme,
                                icon: Icons.hearing_rounded,
                                label: _activeSpeakerTarget == 'earpiece'
                                    ? 'Playing...'
                                    : 'Earpiece',
                                isActive: _activeSpeakerTarget == 'earpiece',
                                isPassed:
                                    _passedTests.contains('speaker_earpiece'),
                                onTap: () => _playSpeaker('earpiece'),
                              ),
                              if (_activeSpeakerTarget != null)
                                _SmallTestButton(
                                  buttonKey:
                                      const ValueKey('dt_btn_speaker_stop'),
                                  theme: theme,
                                  icon: Icons.stop_rounded,
                                  label: 'Stop',
                                  onTap: () async {
                                    await _service.stopSpeakerTone();
                                    if (mounted) {
                                      setState(
                                        () => _activeSpeakerTarget = null,
                                      );
                                    }
                                  },
                                ),
                            ],
                          ),
                          if (_speakerStatus != null) ...[
                            const SizedBox(height: 10),
                            _buildStatusPill(
                              theme: theme,
                              text: _speakerStatus!,
                              isSuccess: _lastToneResult?.ok ?? false,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    _buildSectionCard(
                      theme: theme,
                      icon: Icons.screenshot_rounded,
                      title: 'Display & Screen Tests',
                      subtitle:
                          'Claimed ${_caps.activeRefreshHz}Hz (${_caps.supportedRefreshHz.map((h) => '${h}Hz').join('/')}) • ${_caps.resolution}',
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _SmallTestButton(
                            buttonKey: const ValueKey('dt_btn_screen_banding'),
                            theme: theme,
                            icon: Icons.gradient_rounded,
                            label: 'Color Banding',
                            isPassed: _passedTests.contains('screen_banding'),
                            onTap: () => _openFullScreenTest('banding'),
                          ),
                          _SmallTestButton(
                            buttonKey: const ValueKey('dt_btn_screen_pixels'),
                            theme: theme,
                            icon: Icons.grid_on_rounded,
                            label: 'Dead Pixels',
                            isPassed: _passedTests.contains('screen_pixels'),
                            onTap: () => _openFullScreenTest('pixels'),
                          ),
                          _SmallTestButton(
                            buttonKey: const ValueKey('dt_btn_screen_touch'),
                            theme: theme,
                            icon: Icons.touch_app_rounded,
                            label: 'Touch Grid',
                            isPassed: _passedTests.contains('screen_touch'),
                            onTap: () => _openFullScreenTest('touch'),
                          ),
                          _SmallTestButton(
                            buttonKey: const ValueKey('dt_btn_screen_refresh'),
                            theme: theme,
                            icon: Icons.speed_rounded,
                            label: 'Refresh Scroll',
                            isPassed: _passedTests.contains('screen_refresh'),
                            onTap: () => _openFullScreenTest('refresh'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    _buildSectionCard(
                      theme: theme,
                      icon: Icons.flashlight_on_rounded,
                      title: 'Flashlight Patterns',
                      subtitle: _caps.hasFlash
                          ? 'Solid torch, Blink strobe, Pulse & Morse SOS'
                          : 'Flash unit not reported by camera HAL',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _SmallTestButton(
                                buttonKey: const ValueKey('dt_flash_on'),
                                theme: theme,
                                icon: Icons.highlight_rounded,
                                label: 'On',
                                isActive: _activeFlashMode == 'on',
                                isPassed: _passedTests.contains('flash_on'),
                                onTap: () => _setFlash('on'),
                              ),
                              _SmallTestButton(
                                buttonKey: const ValueKey('dt_flash_blink'),
                                theme: theme,
                                icon: Icons.flash_on_rounded,
                                label: 'Blink',
                                isActive: _activeFlashMode == 'blink',
                                isPassed: _passedTests.contains('flash_blink'),
                                onTap: () => _setFlash('blink'),
                              ),
                              _SmallTestButton(
                                buttonKey: const ValueKey('dt_flash_pulse'),
                                theme: theme,
                                icon: Icons.flare_rounded,
                                label: 'Pulse',
                                isActive: _activeFlashMode == 'pulse',
                                isPassed: _passedTests.contains('flash_pulse'),
                                onTap: () => _setFlash('pulse'),
                              ),
                              _SmallTestButton(
                                buttonKey: const ValueKey('dt_flash_sos'),
                                theme: theme,
                                icon: Icons.sos_rounded,
                                label: 'SOS',
                                isActive: _activeFlashMode == 'sos',
                                isPassed: _passedTests.contains('flash_sos'),
                                onTap: () => _setFlash('sos'),
                              ),
                              _SmallTestButton(
                                buttonKey: const ValueKey('dt_flash_off'),
                                theme: theme,
                                icon: Icons.flashlight_off_rounded,
                                label: 'Off',
                                isActive: _activeFlashMode == 'off',
                                onTap: () => _setFlash('off'),
                              ),
                            ],
                          ),
                          if (_flashStatus != null) ...[
                            const SizedBox(height: 10),
                            _buildStatusPill(
                              theme: theme,
                              text: _flashStatus!,
                              isSuccess: _activeFlashMode != 'off',
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    _buildSectionCard(
                      theme: theme,
                      icon: Icons.photo_camera_rounded,
                      title: 'Cameras & Biometrics',
                      subtitle:
                          '${_caps.backCameraCount} Back / ${_caps.frontCameraCount} Front lens • OS BiometricPrompt',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _SmallTestButton(
                                buttonKey: const ValueKey('dt_btn_cam_back'),
                                theme: theme,
                                icon: Icons.camera_rear_rounded,
                                label: 'Back Camera',
                                isPassed: _passedTests.contains('cam_back'),
                                onTap: () => _openCameraModal('back'),
                              ),
                              _SmallTestButton(
                                buttonKey: const ValueKey('dt_btn_cam_front'),
                                theme: theme,
                                icon: Icons.camera_front_rounded,
                                label: 'Front Camera',
                                isPassed: _passedTests.contains('cam_front'),
                                onTap: () => _openCameraModal('front'),
                              ),
                              _SmallTestButton(
                                buttonKey: const ValueKey('dt_btn_fingerprint'),
                                theme: theme,
                                icon: Icons.fingerprint_rounded,
                                label: 'Fingerprint',
                                isPassed:
                                    _passedTests.contains('bio_fingerprint'),
                                onTap: () => _testBiometric('fingerprint'),
                              ),
                              _SmallTestButton(
                                buttonKey: const ValueKey('dt_btn_face'),
                                theme: theme,
                                icon: Icons.face_unlock_outlined,
                                label: 'Face Lock',
                                isPassed: _passedTests.contains('bio_face'),
                                onTap: () => _testBiometric('face'),
                              ),
                            ],
                          ),
                          if (_biometricStatus != null) ...[
                            const SizedBox(height: 10),
                            _buildStatusPill(
                              theme: theme,
                              text: _biometricStatus!,
                              isSuccess: _biometricPassed == true,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    _buildSectionCard(
                      theme: theme,
                      icon: Icons.vibration_rounded,
                      title: 'Haptics & Vibrator Motor',
                      subtitle: _caps.hasVibrator
                          ? (_caps.hasAmplitudeControl
                              ? 'Amplitude-controlled haptic actuator ready'
                              : 'Standard vibrator motor detected')
                          : 'No vibrator actuator reported',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _SmallTestButton(
                                buttonKey: const ValueKey('dt_vib_tick'),
                                theme: theme,
                                icon: Icons.touch_app_outlined,
                                label: 'Tick',
                                isActive: _activeVibrationPattern == 'tick',
                                isPassed: _passedTests.contains('haptics_tick'),
                                onTap: () => _triggerVibration('tick'),
                              ),
                              _SmallTestButton(
                                buttonKey: const ValueKey('dt_vib_heavy'),
                                theme: theme,
                                icon: Icons.waves_rounded,
                                label: 'Heavy',
                                isActive: _activeVibrationPattern == 'heavy',
                                isPassed:
                                    _passedTests.contains('haptics_heavy'),
                                onTap: () => _triggerVibration('heavy'),
                              ),
                              _SmallTestButton(
                                buttonKey: const ValueKey('dt_vib_pulse'),
                                theme: theme,
                                icon: Icons.graphic_eq_rounded,
                                label: 'Pulse',
                                isActive: _activeVibrationPattern == 'pulse',
                                isPassed:
                                    _passedTests.contains('haptics_pulse'),
                                onTap: () => _triggerVibration('pulse'),
                              ),
                              _SmallTestButton(
                                buttonKey: const ValueKey('dt_vib_sweep'),
                                theme: theme,
                                icon: Icons.vibration_rounded,
                                label: 'Sweep',
                                isActive: _activeVibrationPattern == 'sweep',
                                isPassed:
                                    _passedTests.contains('haptics_sweep'),
                                onTap: () => _triggerVibration('sweep'),
                              ),
                            ],
                          ),
                          if (_hapticsStatus != null) ...[
                            const SizedBox(height: 10),
                            _buildStatusPill(
                              theme: theme,
                              text: _hapticsStatus!,
                              isSuccess: _caps.hasVibrator,
                            ),
                          ],
                        ],
                      ),
                    ),
                    // Strictly backend-gated: only rendered when device has physical hinge / fold sensor
                    if (_caps.isFoldable) ...[
                      const SizedBox(height: 12),
                      _buildFoldableSection(theme),
                    ],
                    const SizedBox(height: 12),
                    _buildSensorAuditSection(theme),
                    const SizedBox(height: 12),
                    ScreenDpiAspectCard(theme: theme),
                    const SizedBox(height: 12),
                    SignalMeterCard(theme: theme),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildSummaryBanner(StationeryTheme theme) {
    final activeColor = theme.primary;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.lavenderCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.border, width: 1.2),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: activeColor.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              Icons.health_and_safety_rounded,
              color: activeColor,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Hardware Self-Check',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: theme.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${_caps.activeRefreshHz}Hz Display • ${_caps.resolution} • ${_caps.backCameraCount}R/${_caps.frontCameraCount}F Cam',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: theme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: theme.cardBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: theme.border),
            ),
            child: Text(
              '${_passedTests.length} Verified',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: activeColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFoldableSection(StationeryTheme theme) {
    final isHingeLive = _liveSensorKind == 'hinge';
    final angleText = (isHingeLive &&
            _latestSample != null &&
            _latestSample!.kind == 'hinge' &&
            _latestSample!.values.isNotEmpty)
        ? '${_latestSample!.values.first.toStringAsFixed(1)}°'
        : '--°';

    return KeyedSubtree(
      key: const ValueKey('dt_fold_section'),
      child: _buildSectionCard(
        theme: theme,
        icon: Icons.devices_fold_rounded,
        title: 'Fold & Hinge Sensor',
        subtitle: 'Detected hardware foldable hinge angle sensor',
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 10,
          runSpacing: 8,
          children: [
            _SmallTestButton(
              buttonKey: const ValueKey('dt_btn_fold_test'),
              theme: theme,
              icon: Icons.screen_rotation_alt_rounded,
              label: isHingeLive ? 'Stop Hinge Test' : 'Test Fold Angle',
              isActive: isHingeLive,
              isPassed: _passedTests.contains('sensor_hinge'),
              onTap: () => _toggleLiveSensor('hinge'),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: theme.lavenderCard,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: theme.border),
              ),
              child: Text(
                'Angle: $angleText',
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: theme.primary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSensorAuditSection(StationeryTheme theme) {
    final presentWorkingCount =
        _auditResults.where((e) => e.available && e.working).length;
    final presentTotalCount = _auditResults.where((e) => e.available).length;

    return Container(
      key: const ValueKey('dt_sensor_audit_card'),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.border, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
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
                child: Icon(Icons.sensors_rounded, color: theme.primary, size: 19),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Sensor & Radio Audit',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: theme.text,
                      ),
                    ),
                    Text(
                      'Gyro, Accel, GPS, BT, Wi-Fi, NFC, IR, Temp & Light',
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
                key: const ValueKey('dt_start_audit_btn'),
                onTap: _isAuditing ? () {} : _runFullAudit,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: theme.primary,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_isAuditing)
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
                          Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 16,
                        ),
                      const SizedBox(width: 4),
                      Text(
                        _isAuditing ? 'Auditing' : 'Start',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Individual small live sensor stream buttons
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _SmallTestButton(
                buttonKey: const ValueKey('dt_live_gyro'),
                theme: theme,
                icon: Icons.screen_rotation_rounded,
                label: 'Gyroscope',
                isActive: _liveSensorKind == 'gyro',
                isPassed: _passedTests.contains('sensor_gyro'),
                onTap: () => _toggleLiveSensor('gyro'),
              ),
              _SmallTestButton(
                buttonKey: const ValueKey('dt_live_accel'),
                theme: theme,
                icon: Icons.open_with_rounded,
                label: 'Accelerometer',
                isActive: _liveSensorKind == 'accel',
                isPassed: _passedTests.contains('sensor_accel'),
                onTap: () => _toggleLiveSensor('accel'),
              ),
              _SmallTestButton(
                buttonKey: const ValueKey('dt_live_light'),
                theme: theme,
                icon: Icons.light_mode_rounded,
                label: 'Light Sensor',
                isActive: _liveSensorKind == 'light',
                isPassed: _passedTests.contains('sensor_light'),
                onTap: () => _toggleLiveSensor('light'),
              ),
              _SmallTestButton(
                buttonKey: const ValueKey('dt_live_temp'),
                theme: theme,
                icon: Icons.thermostat_rounded,
                label: 'Temp Sensor',
                isActive: _liveSensorKind == 'temp',
                isPassed: _passedTests.contains('sensor_temp'),
                onTap: () => _toggleLiveSensor('temp'),
              ),
            ],
          ),
          if (_liveSensorKind != null || _liveSensorError != null) ...[
            const SizedBox(height: 10),
            _buildLiveSensorBox(theme),
          ],
          if (_auditResults.isNotEmpty) ...[
            const SizedBox(height: 14),
            Divider(color: theme.border, height: 1),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Audit Results',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: theme.text,
                    ),
                  ),
                ),
                Text(
                  '$presentWorkingCount/$presentTotalCount present OK',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF10B981),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ..._auditResults.map((item) => _buildAuditRow(theme, item)),
          ],
        ],
      ),
    );
  }

  Widget _buildLiveSensorBox(StationeryTheme theme) {
    if (_liveSensorError != null) {
      return _buildStatusPill(
        theme: theme,
        text: _liveSensorError!,
        isSuccess: false,
      );
    }
    final values = _latestSample?.values ?? const [];
    final formatted = values.isEmpty
        ? 'Waiting for hardware samples...'
        : _formatLiveValues(_liveSensorKind ?? '', values);

    return Container(
      key: const ValueKey('dt_live_sensor_box'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: theme.lavenderCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _liveSensorName ?? (_liveSensorKind ?? '').toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: theme.primary,
                  ),
                ),
              ),
              Text(
                'LIVE',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                  color: const Color(0xFF10B981),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            formatted,
            style: GoogleFonts.jetBrainsMono(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: theme.text,
            ),
          ),
        ],
      ),
    );
  }

  String _formatLiveValues(String kind, List<double> values) {
    switch (kind) {
      case 'light':
        return '${values.first.toStringAsFixed(1)} lx';
      case 'temp':
        return '${values.first.toStringAsFixed(1)} °C';
      case 'hinge':
        return '${values.first.toStringAsFixed(1)}° Fold Angle';
      case 'gyro':
      case 'accel':
        final x = values.isNotEmpty ? values[0].toStringAsFixed(2) : '0.00';
        final y = values.length > 1 ? values[1].toStringAsFixed(2) : '0.00';
        final z = values.length > 2 ? values[2].toStringAsFixed(2) : '0.00';
        final unit = kind == 'gyro' ? 'rad/s' : 'm/s²';
        return 'X: $x  Y: $y  Z: $z ($unit)';
      default:
        return values.map((v) => v.toStringAsFixed(2)).join(', ');
    }
  }

  Widget _buildAuditRow(StationeryTheme theme, SensorAuditItem item) {
    final IconData statusIcon;
    final Color statusColor;
    final String statusText;

    if (!item.available) {
      statusIcon = Icons.cancel_outlined;
      statusColor = const Color(0xFFEF4444);
      statusText = 'Not Present';
    } else if (item.working) {
      statusIcon = Icons.check_circle_rounded;
      statusColor = const Color(0xFF10B981);
      statusText = 'Working';
    } else {
      statusIcon = Icons.error_outline_rounded;
      statusColor = const Color(0xFFF59E0B);
      statusText = 'Off / Idle';
    }

    return Container(
      key: ValueKey('dt_audit_row_${item.id}'),
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: theme.bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.border),
      ),
      child: Row(
        children: [
          Icon(statusIcon, size: 19, color: statusColor),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: theme.text,
                  ),
                ),
                if (item.detail.isNotEmpty)
                  Text(
                    item.detail,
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
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              statusText,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: statusColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionCard({
    required StationeryTheme theme,
    required IconData icon,
    required String title,
    required String subtitle,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.border, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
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
                child: Icon(icon, color: theme.primary, size: 19),
              ),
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
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: theme.text,
                      ),
                    ),
                    Text(
                      subtitle,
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
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  Widget _buildStatusPill({
    required StationeryTheme theme,
    required String text,
    required bool isSuccess,
  }) {
    final accent = isSuccess ? const Color(0xFF10B981) : theme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Text(
        text,
        style: GoogleFonts.plusJakartaSans(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: theme.text,
        ),
      ),
    );
  }
}

class _SmallTestButton extends StatelessWidget {
  final Key? buttonKey;
  final StationeryTheme theme;
  final IconData icon;
  final String label;
  final bool isActive;
  final bool isPassed;
  final VoidCallback onTap;

  const _SmallTestButton({
    this.buttonKey,
    required this.theme,
    required this.icon,
    required this.label,
    this.isActive = false,
    this.isPassed = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final borderColor = isActive
        ? theme.primary
        : (isPassed ? const Color(0xFF10B981) : theme.border);
    final bgColor = isActive
        ? theme.primary.withValues(alpha: 0.16)
        : theme.lavenderCard;
    final fgColor = isActive ? theme.primary : theme.text;

    return BouncyTap(
      key: buttonKey,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: borderColor, width: 1.2),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: isActive ? theme.primary : theme.primary),
            const SizedBox(width: 6),
            Text(
              label,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: fgColor,
              ),
            ),
            if (isPassed) ...[
              const SizedBox(width: 5),
              const Icon(
                Icons.check_circle_rounded,
                size: 13,
                color: Color(0xFF10B981),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// FULL-SCREEN DISPLAY TESTS
// =============================================================================

/// 1. Color Banding Test: smooth gradient bars vs discrete steps.
class _ColorBandingTestPage extends StatefulWidget {
  const _ColorBandingTestPage();

  @override
  State<_ColorBandingTestPage> createState() => _ColorBandingTestPageState();
}

class _ColorBandingTestPageState extends State<_ColorBandingTestPage> {
  int _paletteIndex = 0;

  static const _palettes = <({String label, List<Color> colors})>[
    (
      label: 'RGB + White Gradients',
      colors: [
        Color(0xFFFF0000),
        Color(0xFF00FF00),
        Color(0xFF0000FF),
        Color(0xFFFFFFFF),
      ],
    ),
    (
      label: 'CMY + Warm Gradients',
      colors: [
        Color(0xFF00FFFF),
        Color(0xFFFF00FF),
        Color(0xFFFFFF00),
        Color(0xFFFF8800),
      ],
    ),
    (
      label: '64-Level Monochrome Banding',
      colors: [
        Color(0xFFFFFFFF),
        Color(0xFFE5E5E5),
        Color(0xFFCCCCCC),
        Color(0xFF999999),
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final p = _palettes[_paletteIndex];
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onTap: () => setState(
          () => _paletteIndex = (_paletteIndex + 1) % _palettes.length,
        ),
        child: Stack(
          children: [
            Column(
              children: p.colors.map((c) {
                return Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: [Colors.black, c],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 24,
              child: SafeArea(
                child: _FullScreenTestOverlayBar(
                  title: 'Color Banding • ${p.label}',
                  subtitle: 'Check for staircase jumps • Tap screen to switch',
                  onPass: () => Navigator.of(context).pop(true),
                  onClose: () => Navigator.of(context).pop(false),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 2. Dead / Stuck Pixels Test: tap to cycle solid full-screen primaries.
class _DeadPixelTestPage extends StatefulWidget {
  const _DeadPixelTestPage();

  @override
  State<_DeadPixelTestPage> createState() => _DeadPixelTestPageState();
}

class _DeadPixelTestPageState extends State<_DeadPixelTestPage> {
  int _colorIndex = 0;

  static const _colors = <({String name, Color color})>[
    (name: 'Red (#FF0000)', color: Color(0xFFFF0000)),
    (name: 'Green (#00FF00)', color: Color(0xFF00FF00)),
    (name: 'Blue (#0000FF)', color: Color(0xFF0000FF)),
    (name: 'Pure White', color: Color(0xFFFFFFFF)),
    (name: 'Pure Black', color: Color(0xFF000000)),
    (name: 'Cyan', color: Color(0xFF00FFFF)),
    (name: 'Magenta', color: Color(0xFFFF00FF)),
    (name: 'Yellow', color: Color(0xFFFFFF00)),
  ];

  @override
  Widget build(BuildContext context) {
    final active = _colors[_colorIndex];
    return Scaffold(
      backgroundColor: active.color,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(
          () => _colorIndex = (_colorIndex + 1) % _colors.length,
        ),
        child: Stack(
          children: [
            const SizedBox.expand(),
            Positioned(
              left: 16,
              right: 16,
              bottom: 24,
              child: SafeArea(
                child: _FullScreenTestOverlayBar(
                  title: 'Pixel Check • ${active.name}',
                  subtitle:
                      'Color ${_colorIndex + 1}/${_colors.length} • Tap screen to cycle',
                  onPass: () => Navigator.of(context).pop(true),
                  onClose: () => Navigator.of(context).pop(false),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 3. Multi-Touch Grid & Digitizer Canvas Test.
class _MultiTouchTestPage extends StatefulWidget {
  const _MultiTouchTestPage();

  @override
  State<_MultiTouchTestPage> createState() => _MultiTouchTestPageState();
}

class _MultiTouchTestPageState extends State<_MultiTouchTestPage> {
  static const int _cols = 6;
  static const int _rows = 10;

  final Set<int> _touchedCells = <int>{};
  final Map<int, Offset> _activePointers = <int, Offset>{};
  final List<List<Offset>> _strokes = <List<Offset>>[];
  final Map<int, List<Offset>> _pointerPaths = <int, List<Offset>>{};

  void _recordTouch(PointerEvent event, Size size) {
    final pos = event.localPosition;
    if (size.width <= 0 || size.height <= 0) return;
    final col = ((pos.dx / size.width) * _cols).floor().clamp(0, _cols - 1);
    final row = ((pos.dy / size.height) * _rows).floor().clamp(0, _rows - 1);
    setState(() {
      _touchedCells.add(row * _cols + col);
      _activePointers[event.pointer] = pos;
      final path = _pointerPaths.putIfAbsent(event.pointer, () {
        final created = <Offset>[];
        _strokes.add(created);
        return created;
      });
      path.add(pos);
    });
  }

  @override
  Widget build(BuildContext context) {
    const totalCells = _cols * _rows;
    final percent = ((_touchedCells.length / totalCells) * 100).round();

    return Scaffold(
      backgroundColor: const Color(0xFF09090B),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, constraints.maxHeight);
          return Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (e) => _recordTouch(e, size),
            onPointerMove: (e) => _recordTouch(e, size),
            onPointerUp: (e) => setState(() {
              _activePointers.remove(e.pointer);
              _pointerPaths.remove(e.pointer);
            }),
            onPointerCancel: (e) => setState(() {
              _activePointers.remove(e.pointer);
              _pointerPaths.remove(e.pointer);
            }),
            child: Stack(
              children: [
                CustomPaint(
                  size: size,
                  painter: _TouchGridPainter(
                    cols: _cols,
                    rows: _rows,
                    touchedCells: _touchedCells,
                    strokes: _strokes,
                    activePointers: _activePointers,
                  ),
                ),
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 24,
                  child: SafeArea(
                    child: _FullScreenTestOverlayBar(
                      title: 'Touch Test • $percent% Covered',
                      subtitle:
                          '${_activePointers.length} active fingers • Swipe across every box',
                      extraLabel: 'Clear',
                      onExtra: () => setState(() {
                        _touchedCells.clear();
                        _strokes.clear();
                      }),
                      onPass: () => Navigator.of(context).pop(true),
                      onClose: () => Navigator.of(context).pop(false),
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

class _TouchGridPainter extends CustomPainter {
  final int cols;
  final int rows;
  final Set<int> touchedCells;
  final List<List<Offset>> strokes;
  final Map<int, Offset> activePointers;

  _TouchGridPainter({
    required this.cols,
    required this.rows,
    required this.touchedCells,
    required this.strokes,
    required this.activePointers,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cw = size.width / cols;
    final ch = size.height / rows;
    final fill = Paint()..color = const Color(0xFF10B981).withValues(alpha: 0.34);
    final grid = Paint()
      ..color = Colors.white.withValues(alpha: 0.14)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < cols; c++) {
        final rect = Rect.fromLTWH(c * cw, r * ch, cw, ch);
        if (touchedCells.contains(r * cols + c)) {
          canvas.drawRect(rect, fill);
        }
        canvas.drawRect(rect, grid);
      }
    }

    final strokePaint = Paint()
      ..color = const Color(0xFF38BDF8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    for (final pts in strokes) {
      if (pts.length < 2) continue;
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (int i = 1; i < pts.length; i++) {
        path.lineTo(pts[i].dx, pts[i].dy);
      }
      canvas.drawPath(path, strokePaint);
    }

    final dotPaint = Paint()..color = const Color(0xFFFBBF24);
    for (final pt in activePointers.values) {
      canvas.drawCircle(pt, 22, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _TouchGridPainter oldDelegate) => true;
}

/// 4. Interactive Scroll Bar & Refresh Rate FPS Test:
///    User can drag the horizontal/vertical scroll bar to feel real 60/90/120/144Hz
///    smoothness alongside animated reference lanes & live measured FPS.
class _RefreshRateScrollTestPage extends StatefulWidget {
  final int claimedHz;
  final List<int> supportedHz;
  final StationeryTheme theme;

  const _RefreshRateScrollTestPage({
    required this.claimedHz,
    required this.supportedHz,
    required this.theme,
  });

  @override
  State<_RefreshRateScrollTestPage> createState() =>
      _RefreshRateScrollTestPageState();
}

class _RefreshRateScrollTestPageState extends State<_RefreshRateScrollTestPage>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final ScrollController _scrollController = ScrollController();

  double _phase = 0.0;
  Duration? _lastElapsed;
  int _framesInWindow = 0;
  int _windowStartMs = 0;
  double _measuredFps = 0.0;

  @override
  void initState() {
    super.initState();
    _windowStartMs = DateTime.now().millisecondsSinceEpoch;
    _ticker = createTicker((elapsed) {
      final dt = _lastElapsed == null
          ? 0.016
          : ((elapsed - _lastElapsed!).inMicroseconds / 1000000.0)
              .clamp(0.001, 0.1);
      _lastElapsed = elapsed;
      _phase = (_phase + dt * 0.45) % 1.0;

      _framesInWindow++;
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final windowElapsed = nowMs - _windowStartMs;
      if (windowElapsed >= 500) {
        final fps = (_framesInWindow * 1000.0) / math.max(1, windowElapsed);
        _framesInWindow = 0;
        _windowStartMs = nowMs;
        if (mounted) {
          setState(() => _measuredFps = fps);
        }
      } else if (mounted) {
        setState(() {});
      }
    });
    _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final fpsText = _measuredFps > 0
        ? '${_measuredFps.toStringAsFixed(0)} FPS'
        : '${widget.claimedHz} Hz';

    return Scaffold(
      backgroundColor: theme.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Live FPS vs Claimed Hz readout card
              Container(
                key: const ValueKey('dt_refresh_readout'),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: theme.lavenderCard,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: theme.border, width: 1.2),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Refresh Rate Scroll Test',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: theme.text,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Claimed: ${widget.claimedHz}Hz (Modes: ${widget.supportedHz.map((e) => '${e}Hz').join(', ')})',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11.5,
                              color: theme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: theme.primary,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        fpsText,
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              // Animated motion comparison lane (Native vs simulated 60/30 reference)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.cardBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: theme.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _MotionLaneRow(
                      label: 'Native ${widget.claimedHz}Hz',
                      phase: _phase,
                      color: theme.primary,
                      textColor: theme.text,
                    ),
                    const SizedBox(height: 8),
                    _MotionLaneRow(
                      label: '30 FPS Reference',
                      phase: (_phase * 30).floor() / 30.0,
                      color: theme.textSecondary,
                      textColor: theme.textSecondary,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Drag & scroll this high-contrast bar fast to verify panel smoothness:',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: theme.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: Scrollbar(
                  controller: _scrollController,
                  thumbVisibility: true,
                  thickness: 8,
                  radius: const Radius.circular(8),
                  child: ListView.builder(
                    key: const ValueKey('dt_refresh_scroll_list'),
                    controller: _scrollController,
                    physics: const BouncingScrollPhysics(),
                    itemCount: 80,
                    itemBuilder: (_, idx) {
                      return Container(
                        height: 52,
                        margin: const EdgeInsets.only(bottom: 8, right: 12),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: idx.isEven ? theme.cardBg : theme.lavenderCard,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: theme.border),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 10,
                              height: 28,
                              decoration: BoxDecoration(
                                color: idx % 3 == 0
                                    ? theme.primary
                                    : const Color(0xFF10B981),
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Scroll Bar Row #${idx + 1} • Track Motion',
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
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: theme.border),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        'Close',
                        style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.w700,
                          color: theme.text,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      key: const ValueKey('dt_refresh_pass_btn'),
                      onPressed: () => Navigator.of(context).pop(true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: theme.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        'Smooth / Passed',
                        style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MotionLaneRow extends StatelessWidget {
  final String label;
  final double phase;
  final Color color;
  final Color textColor;

  const _MotionLaneRow({
    required this.label,
    required this.phase,
    required this.color,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: textColor,
          ),
        ),
        const SizedBox(height: 4),
        LayoutBuilder(
          builder: (context, constraints) {
            final maxLeft = math.max(0.0, constraints.maxWidth - 28.0);
            return SizedBox(
              height: 22,
              child: Stack(
                children: [
                  Positioned(
                    left: maxLeft * phase,
                    top: 0,
                    child: Container(
                      width: 28,
                      height: 22,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

class _FullScreenTestOverlayBar extends StatelessWidget {
  final String title;
  final String subtitle;
  final String? extraLabel;
  final VoidCallback? onExtra;
  final VoidCallback onPass;
  final VoidCallback onClose;

  const _FullScreenTestOverlayBar({
    required this.title,
    required this.subtitle,
    this.extraLabel,
    this.onExtra,
    required this.onPass,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11,
              color: Colors.white70,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              if (extraLabel != null && onExtra != null) ...[
                OutlinedButton(
                  onPressed: onExtra,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: BorderSide(color: Colors.white.withValues(alpha: 0.3)),
                  ),
                  child: Text(extraLabel!),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: OutlinedButton(
                  onPressed: onClose,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: BorderSide(color: Colors.white.withValues(alpha: 0.3)),
                  ),
                  child: const Text('Back'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton(
                  onPressed: onPass,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('Passed'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
