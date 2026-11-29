import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import '../theme/stationery_theme.dart';
import '../theme/notebook_painter.dart';
import '../services/sound_service.dart';
import '../services/storage_service.dart';
import '../services/tooler_input_service.dart';
import '../services/notification_service.dart';
import '../services/native_alert_service.dart';
import '../widgets_3d/bouncy_tap.dart';
import '../widgets_3d/smooth_radial_gauge.dart';
import '../widgets_3d/tooler_character.dart';

class TimerScreen extends StatefulWidget {
  final StationeryTheme theme;
  const TimerScreen({super.key, required this.theme});

  @override
  State<TimerScreen> createState() => _TimerScreenState();
}

class _TimerScreenState extends State<TimerScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  int _initialSeconds = 300; // 5 min default
  int _currentSeconds = 300;
  Timer? _timer;
  bool _isRunning = false;
  late AnimationController _pulseController;
  Ticker? _countdownTicker;
  int? _runningTargetEpochMs;
  final ValueNotifier<double> _targetProgressNotifier =
      ValueNotifier<double>(1.0);

  // Custom manual time inputs
  int _customHours = 0;
  int _customMinutes = 5;
  int _customSeconds = 0;
  bool _showCustomInput = false;
  AlertPermissionStatus? _alertPermStatus;
  String _digitEntryBuffer = '';

  void _syncStaticTargetProgress() {
    _targetProgressNotifier.value = _initialSeconds > 0
        ? (_currentSeconds / _initialSeconds).clamp(0.0, 1.0)
        : 0.0;
  }

  void _startSmoothCountdownTicker(int targetEpochMs) {
    _runningTargetEpochMs = targetEpochMs;
    if (!(_countdownTicker?.isActive ?? false)) {
      _countdownTicker?.start();
    }
  }

  void _stopSmoothCountdownTicker() {
    _runningTargetEpochMs = null;
    _countdownTicker?.stop();
    _syncStaticTargetProgress();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_onHardwareKeyEvent);
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _syncStaticTargetProgress();
    _countdownTicker = createTicker((_) {
      if (!mounted ||
          !_isRunning ||
          _runningTargetEpochMs == null ||
          _initialSeconds <= 0) {
        return;
      }
      final double remSec = ((_runningTargetEpochMs! -
                  DateTime.now().millisecondsSinceEpoch) /
              1000.0)
          .clamp(0.0, _initialSeconds.toDouble());
      _targetProgressNotifier.value =
          (remSec / _initialSeconds).clamp(0.0, 1.0);
    });
    _restoreTimerState();
    _refreshAlertPermissions();
  }

  Future<void> _refreshAlertPermissions() async {
    final status = await NativeAlertService().getAlertPermissionsStatus();
    if (mounted && status != null) {
      setState(() => _alertPermStatus = status);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      _persistCurrentTimer();
    } else if (state == AppLifecycleState.resumed) {
      _refreshAlertPermissions();
      _restoreTimerState();
    }
  }

  void _persistCurrentTimer({bool scheduleNativeAlarm = true}) {
    if (_isRunning && _currentSeconds > 0) {
      final targetEpoch = DateTime.now().millisecondsSinceEpoch + (_currentSeconds * 1000);
      StorageService().saveTimerState(
        isRunning: true,
        initialSeconds: _initialSeconds,
        remainingSeconds: _currentSeconds,
        targetEpochMs: targetEpoch,
      );
      if (scheduleNativeAlarm) {
        NativeAlertService().scheduleTimer(
          targetEpochMs: targetEpoch,
          label: _formatTimerDisplay(_initialSeconds),
        );
        NotificationService().scheduleTimerNotification(
          secondsRemaining: _currentSeconds,
          label: _formatTimerDisplay(_initialSeconds),
          completionTime: DateTime.fromMillisecondsSinceEpoch(targetEpoch),
        );
      }
    } else if (!_isRunning && _currentSeconds < _initialSeconds && _currentSeconds > 0) {
      StorageService().saveTimerState(
        isRunning: false,
        initialSeconds: _initialSeconds,
        remainingSeconds: _currentSeconds,
        targetEpochMs: 0,
      );
      NotificationService().cancelTimerNotification();
    }
  }

  void _restoreTimerState() async {
    final state = await StorageService().loadTimerState();
    final nativeState = await NativeAlertService().consumePendingMutations();
    if (!mounted) return;

    final now = DateTime.now().millisecondsSinceEpoch;

    // If user tapped "+1 MINUTE" on Lock Screen / Home Screen overlay, resume to that exact target!
    if (nativeState != null &&
        nativeState.timerActive &&
        nativeState.timerTargetMs > now) {
      final remaining = ((nativeState.timerTargetMs - now) / 1000).ceil();
      setState(() {
        _initialSeconds = math.max(
            (state['initialSeconds'] as int?) ?? remaining, remaining);
        _currentSeconds = remaining;
      });
      await StorageService().saveTimerState(
        isRunning: true,
        initialSeconds: _initialSeconds,
        remainingSeconds: _currentSeconds,
        targetEpochMs: nativeState.timerTargetMs,
      );
      _resumeActiveTicker();
      return;
    }

    final isRunning = state['isRunning'] as bool? ?? false;
    final initialSec = state['initialSeconds'] as int? ?? 300;
    final remainingSec = state['remainingSeconds'] as int? ?? 300;
    final targetEpoch = state['targetEpochMs'] as int? ?? 0;

    // If native alert engine stopped/dismissed the timer from Lock/Home Screen, reset cleanly without double-ringing
    if (nativeState != null && !nativeState.timerActive && isRunning && targetEpoch <= now) {
      _timer?.cancel();
      await StorageService().clearTimerState();
      if (!mounted) return;
      setState(() {
        _isRunning = false;
        _initialSeconds = initialSec;
        _currentSeconds = initialSec;
      });
      _stopSmoothCountdownTicker();
      return;
    }

    if (isRunning && targetEpoch > 0) {
      final diffMs = targetEpoch - now;

      if (diffMs <= 0) {
        // Timer completed while app was away or closed in RAM!
        setState(() {
          _initialSeconds = initialSec;
          _currentSeconds = 0;
          _isRunning = false;
        });
        _stopSmoothCountdownTicker();
        await StorageService().clearTimerState();
        _onTimerFinished(wasBackground: true);
      } else {
        // Still running!
        final remaining = (diffMs / 1000).ceil();
        setState(() {
          _initialSeconds = initialSec;
          _currentSeconds = remaining;
        });
        _resumeActiveTicker();
      }
    } else if (remainingSec > 0 && remainingSec != initialSec && !_isRunning) {
      setState(() {
        _initialSeconds = initialSec;
        _currentSeconds = remainingSec;
        _isRunning = false;
      });
      _syncStaticTargetProgress();
    }
  }

  void _resumeActiveTicker() {
    _timer?.cancel();
    setState(() => _isRunning = true);

    // Schedule real-time exact AlarmManager notification so it rings even if app is closed or killed in RAM
    final targetEpoch = DateTime.now().millisecondsSinceEpoch + (_currentSeconds * 1000);
    _startSmoothCountdownTicker(targetEpoch);
    NativeAlertService().scheduleTimer(
      targetEpochMs: targetEpoch,
      label: _formatTimerDisplay(_initialSeconds),
    );
    NotificationService().scheduleTimerNotification(
      secondsRemaining: _currentSeconds,
      label: _formatTimerDisplay(_initialSeconds),
      completionTime: DateTime.fromMillisecondsSinceEpoch(targetEpoch),
    );

    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_currentSeconds > 1) {
        setState(() => _currentSeconds--);
        _persistCurrentTimer(scheduleNativeAlarm: false);
      } else if (_currentSeconds == 1) {
        setState(() => _currentSeconds = 0);
        _onTimerFinished();
      }
    });
  }

  void _startTimer() {
    if (_currentSeconds <= 0) {
      if (_initialSeconds > 0) {
        setState(() => _currentSeconds = _initialSeconds);
      } else {
        return;
      }
    }
    SoundService().playSpecialClick();
    setState(() => _isRunning = true);

    final targetEpoch = DateTime.now().millisecondsSinceEpoch + (_currentSeconds * 1000);
    _startSmoothCountdownTicker(targetEpoch);
    StorageService().saveTimerState(
      isRunning: true,
      initialSeconds: _initialSeconds,
      remainingSeconds: _currentSeconds,
      targetEpochMs: targetEpoch,
    );

    // Schedule real-time exact AlarmManager notification so it rings even if app is closed or killed in RAM
    NativeAlertService().scheduleTimer(
      targetEpochMs: targetEpoch,
      label: _formatTimerDisplay(_initialSeconds),
    );
    NotificationService().scheduleTimerNotification(
      secondsRemaining: _currentSeconds,
      label: _formatTimerDisplay(_initialSeconds),
      completionTime: DateTime.fromMillisecondsSinceEpoch(targetEpoch),
    );

    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_currentSeconds > 1) {
        setState(() => _currentSeconds--);
        _persistCurrentTimer(scheduleNativeAlarm: false);
      } else if (_currentSeconds == 1) {
        setState(() => _currentSeconds = 0);
        _onTimerFinished();
      }
    });
  }

  void _pauseTimer() {
    SoundService().playClick();
    _timer?.cancel();
    setState(() => _isRunning = false);
    _stopSmoothCountdownTicker();
    StorageService().saveTimerState(
      isRunning: false,
      initialSeconds: _initialSeconds,
      remainingSeconds: _currentSeconds,
      targetEpochMs: 0,
    );
    NativeAlertService().cancelTimer();
    NotificationService().cancelTimerNotification();
  }

  void _resetTimer() {
    SoundService().playClick();
    _timer?.cancel();
    StorageService().clearTimerState();
    SoundService().stopTimerAlarm();
    NativeAlertService().cancelTimer();
    NotificationService().cancelTimerNotification();
    setState(() {
      _isRunning = false;
      _currentSeconds = _initialSeconds;
    });
    _stopSmoothCountdownTicker();
  }

  void _setPreset(int totalSec) {
    SoundService().playClick();
    _timer?.cancel();
    StorageService().clearTimerState();
    SoundService().stopTimerAlarm();
    NativeAlertService().cancelTimer();
    NotificationService().cancelTimerNotification();
    setState(() {
      _isRunning = false;
      _initialSeconds = totalSec;
      _currentSeconds = totalSec;
      _customHours = totalSec ~/ 3600;
      _customMinutes = (totalSec % 3600) ~/ 60;
      _customSeconds = totalSec % 60;
    });
    _stopSmoothCountdownTicker();
  }

  /// Direct quick-add time to running or paused timer
  void _addTime(int secondsToAdd) {
    SoundService().playTap();
    setState(() {
      _currentSeconds += secondsToAdd;
      _initialSeconds = math.max(_initialSeconds, _currentSeconds);
    });
    if (_isRunning) {
      final targetEpoch = DateTime.now().millisecondsSinceEpoch + (_currentSeconds * 1000);
      _startSmoothCountdownTicker(targetEpoch);
      StorageService().saveTimerState(
        isRunning: true,
        initialSeconds: _initialSeconds,
        remainingSeconds: _currentSeconds,
        targetEpochMs: targetEpoch,
      );
      NativeAlertService().scheduleTimer(
        targetEpochMs: targetEpoch,
        label: _formatTimerDisplay(_initialSeconds),
      );
      NotificationService().scheduleTimerNotification(
        secondsRemaining: _currentSeconds,
        label: _formatTimerDisplay(_initialSeconds),
        completionTime: DateTime.fromMillisecondsSinceEpoch(targetEpoch),
      );
    } else {
      _syncStaticTargetProgress();
    }
  }

  void _applyCustomTime() {
    final int total = (_customHours * 3600) + (_customMinutes * 60) + _customSeconds;
    if (total <= 0) return;
    SoundService().playSpecialClick();
    _timer?.cancel();
    StorageService().clearTimerState();
    SoundService().stopTimerAlarm();
    NativeAlertService().cancelTimer();
    NotificationService().cancelTimerNotification();
    setState(() {
      _isRunning = false;
      _initialSeconds = total;
      _currentSeconds = total;
      _showCustomInput = false;
    });
    _stopSmoothCountdownTicker();
  }

  /// Alarm chime sound sequence & background notification when countdown completes
  void _onTimerFinished({bool wasBackground = false}) {
    _timer?.cancel();
    setState(() => _isRunning = false);
    _stopSmoothCountdownTicker();
    StorageService().clearTimerState();
    NativeAlertService().cancelTimer();
    NotificationService().cancelTimerNotification();

    // Ring continuous timer alarm audio
    SoundService().playTimerAlarm();

    if (!wasBackground) {
      // Trigger high-priority notification with sound if app was active in foreground
      NotificationService().showTimerCompleteNotification(
        label: _formatTimerDisplay(_initialSeconds),
      );
    }

    _showFinishedDialog();
  }

  void _showFinishedDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return AlertDialog(
          backgroundColor: widget.theme.cardBg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(color: widget.theme.border, width: 2.0),
          ),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF2ED573).withValues(alpha: 0.18),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.alarm_on_rounded,
                  color: Color(0xFF2ED573),
                  size: 26,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                "Time's Up!",
                style: widget.theme.fontDisplay(
                  fontSize: 22,
                  color: widget.theme.primary,
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              ToolerCharacter.celebrating(
                theme: widget.theme,
                width: 140,
                height: 110,
                animate: true,
              ),
              const SizedBox(height: 12),
              Text(
                "Your countdown timer (${_formatTimerDisplay(_initialSeconds)}) has completed.",
                textAlign: TextAlign.center,
                style: widget.theme.fontDoodle(fontSize: 15),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.music_note_rounded, size: 16, color: Color(0xFF2ED573)),
                  const SizedBox(width: 6),
                  Text(
                    "Alarm ringing...",
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: widget.theme.textSecondary,
                    ),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: widget.theme.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                elevation: 4,
              ),
              onPressed: () {
                SoundService().stopTimerAlarm();
                NativeAlertService().stopRinging();
                Navigator.pop(context);
                _resetTimer();
              },
              child: const Text("Stop Alarm & Done", style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
        );
      },
    );
  }

  String _formatTimerDisplay(int totalSec) {
    final int hr = totalSec ~/ 3600;
    final int min = (totalSec % 3600) ~/ 60;
    final int sec = totalSec % 60;

    if (hr > 0) {
      return "${hr.toString().padLeft(2, '0')}:${min.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}";
    }
    return "${min.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}";
  }

  void _applyKeyboardTimerDigits(String buffer) {
    final padded = buffer.padLeft(4, '0');
    final int mins = int.tryParse(padded.substring(0, 2)) ?? 0;
    final int secs = int.tryParse(padded.substring(2, 4)) ?? 0;
    final int total = (mins * 60 + secs).clamp(0, 5999);
    setState(() {
      _digitEntryBuffer = buffer;
      if (total > 0) {
        _initialSeconds = total;
        _currentSeconds = total;
        _customHours = total ~/ 3600;
        _customMinutes = (total % 3600) ~/ 60;
        _customSeconds = total % 60;
      }
    });
    _syncStaticTargetProgress();
  }

  bool _onHardwareKeyEvent(KeyEvent event) {
    if (!mounted ||
        !ToolerKeyboardHelper.canInterceptUnfocusedKeys(context) ||
        !ToolerKeyboardHelper.isDownOrRepeat(event)) {
      return false;
    }

    final logical = event.logicalKey;
    if (logical == LogicalKeyboardKey.space ||
        ToolerKeyboardHelper.isConfirmKey(event)) {
      if (event is KeyRepeatEvent) return true;
      _digitEntryBuffer = '';
      _isRunning ? _pauseTimer() : _startTimer();
      return true;
    }
    if (logical == LogicalKeyboardKey.keyR && event is KeyDownEvent) {
      _digitEntryBuffer = '';
      _resetTimer();
      return true;
    }

    if (!_isRunning) {
      if (ToolerKeyboardHelper.isBackspaceOrDelete(event)) {
        if (_digitEntryBuffer.isNotEmpty) {
          final next =
              _digitEntryBuffer.substring(0, _digitEntryBuffer.length - 1);
          _applyKeyboardTimerDigits(next);
        } else {
          _resetTimer();
        }
        return true;
      }
      final digit = ToolerKeyboardHelper.extractDigit(
        event,
        allowDecimal: false,
        allowMinus: false,
      );
      if (digit != null && _digitEntryBuffer.length < 4) {
        final next = '$_digitEntryBuffer$digit';
        _applyKeyboardTimerDigits(next);
        return true;
      }
    }
    return false;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    HardwareKeyboard.instance.removeHandler(_onHardwareKeyEvent);
    _timer?.cancel();
    _countdownTicker?.dispose();
    _targetProgressNotifier.dispose();
    _pulseController.dispose();
    SoundService().stopTimerAlarm();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double progress = (_initialSeconds > 0)
        ? (_currentSeconds / _initialSeconds)
        : 0.0;
    final int percentRemaining = (progress * 100).round();

    Color progressColor = const Color(0xFF2ED573);
    if (_currentSeconds <= 10) {
      progressColor = const Color(0xFFFF4757);
    } else if (_currentSeconds <= 30) {
      progressColor = const Color(0xFFFFA502);
    }

    return Scaffold(
      backgroundColor: widget.theme.bg,
      body: Stack(
        children: [
          CustomPaint(
            size: Size.infinite,
            painter: NotebookBackgroundPainter(mode: widget.theme.mode),
          ),
          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Column(
                children: [
                  const SizedBox(height: 8),

                  // Best Way: Independent Silky Smooth Circular Countdown Progress Instrument
                  Center(
                    child: SizedBox(
                      width: 264,
                      height: 264,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          // Animated pulse ring when under 10 seconds
                          if (_isRunning && _currentSeconds <= 10)
                            AnimatedBuilder(
                              animation: _pulseController,
                              builder: (context, child) {
                                return Container(
                                  width: 254 + (_pulseController.value * 12),
                                  height: 254 + (_pulseController.value * 12),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: const Color(0xFFFF4757).withValues(alpha: 0.4 * (1 - _pulseController.value)),
                                      width: 4,
                                    ),
                                  ),
                                );
                              },
                            ),

                          // Noise-Meter Grade Silky Smooth Radial Bar Gauge & Pointer
                          SmoothRadialGauge(
                            size: 264,
                            progress: progress,
                            progressListenable: _targetProgressNotifier,
                            gaugeColor: progressColor,
                            primaryColor: widget.theme.primary,
                            trackColor: widget.theme.border.withValues(
                              alpha: widget.theme.isDark ? 0.45 : 0.65,
                            ),
                            smoothDamping: true,
                            enableAutoPeakHold: true,
                            endBenchmarkColor: progressColor,
                            center: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // State badge
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: _isRunning
                                        ? progressColor.withValues(alpha: 0.15)
                                        : widget.theme.border.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    _isRunning ? "RUNNING" : (_currentSeconds == 0 ? "FINISHED" : "PAUSED"),
                                    style: widget.theme.fontMono(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: _isRunning ? progressColor : widget.theme.textSecondary,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),

                                // Big crisp digital digits with spring pop
                                AnimatedTextPop(
                                  text: _formatTimerDisplay(_currentSeconds),
                                  style: widget.theme.fontMono(
                                    fontSize: 44,
                                    fontWeight: FontWeight.w800,
                                    color: widget.theme.text,
                                  ),
                                ),
                                const SizedBox(height: 4),

                                // Percent remaining pill
                                Text(
                                  "$percentRemaining% remaining",
                                  style: widget.theme.fontMono(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: widget.theme.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 20),

                  // Quick live add buttons (+30s, +1m, +5m)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _buildQuickAddChip("+30s", 30),
                      const SizedBox(width: 10),
                      _buildQuickAddChip("+1m", 60),
                      const SizedBox(width: 10),
                      _buildQuickAddChip("+5m", 300),
                    ],
                  ),

                  const SizedBox(height: 20),

                  // Controls: Reset & Start / Pause
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _buildActionBtn(
                        label: "Reset",
                        icon: Icons.refresh_rounded,
                        color: widget.theme.cardBg,
                        onTap: _resetTimer,
                      ),
                      const SizedBox(width: 24),
                      _buildActionBtn(
                        label: _isRunning ? "Pause" : "Start",
                        icon: _isRunning ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        color: _isRunning ? const Color(0xFFFFA502) : widget.theme.primary,
                        isLarge: true,
                        onTap: _isRunning ? _pauseTimer : _startTimer,
                      ),
                    ],
                  ),

                  const SizedBox(height: 20),

                  AlertLockHomeReadinessCard(
                    status: _alertPermStatus,
                    theme: widget.theme,
                    onRefresh: _refreshAlertPermissions,
                  ),

                  // Manual Custom Time Adder Accordion/Card
                  if (_showCustomInput) ...[
                    Container(
                      margin: const EdgeInsets.only(bottom: 20),
                      padding: const EdgeInsets.all(16),
                      decoration: widget.theme.doodleCard(borderWidth: 2.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                "Manual Time Input",
                                style: widget.theme.fontDisplay(fontSize: 16),
                              ),
                              IconButton(
                                constraints: const BoxConstraints(),
                                padding: EdgeInsets.zero,
                                icon: const Icon(Icons.close_rounded, size: 20),
                                onPressed: () => setState(() => _showCustomInput = false),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              _buildTimeStepper(
                                label: "Hours",
                                value: _customHours,
                                max: 23,
                                onChanged: (val) => setState(() => _customHours = val),
                              ),
                              Text(":", style: widget.theme.fontMono(fontSize: 24, fontWeight: FontWeight.bold)),
                              _buildTimeStepper(
                                label: "Minutes",
                                value: _customMinutes,
                                max: 59,
                                onChanged: (val) => setState(() => _customMinutes = val),
                              ),
                              Text(":", style: widget.theme.fontMono(fontSize: 24, fontWeight: FontWeight.bold)),
                              _buildTimeStepper(
                                label: "Seconds",
                                value: _customSeconds,
                                max: 59,
                                onChanged: (val) => setState(() => _customSeconds = val),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: widget.theme.primary,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              onPressed: _applyCustomTime,
                              child: Text(
                                "Set Custom Duration",
                                style: widget.theme.fontDisplay(fontSize: 15, color: Colors.white),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  // Quick Select Presets Toolbar
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: widget.theme.doodleCard(borderWidth: 2.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "Quick Select Presets",
                          style: widget.theme.fontDisplay(fontSize: 16),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _buildPresetChip("30s", 30),
                            _buildPresetChip("1m", 60),
                            _buildPresetChip("2m", 120),
                            _buildPresetChip("5m", 300),
                            _buildPresetChip("10m", 600),
                            _buildPresetChip("15m", 900),
                            _buildPresetChip("25m", 1500),
                            _buildPresetChip("30m", 1800),
                            _buildPresetChip("45m", 2700),
                            _buildPresetChip("1h", 3600),
                            _buildCustomChip(),
                          ],
                        ),
                      ],
                    ),
                  ),

                  // Focus Mode Mascot Companion Card
                  Container(
                    margin: const EdgeInsets.only(top: 8, bottom: 20),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: widget.theme.cardBg,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: widget.theme.border.withValues(alpha: 0.6)),
                    ),
                    child: Row(
                      children: [
                        ToolerCharacter(
                          pose: _isRunning ? ToolerCharacterPose.workingLaptop : ToolerCharacterPose.studyWriting,
                          theme: widget.theme,
                          width: 80,
                          height: 70,
                          animate: _isRunning,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _isRunning ? "Focus Session in Progress" : "Ready for Deep Work",
                                style: widget.theme.fontDisplay(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: widget.theme.text,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                _isRunning
                                    ? "Stay in flow. Background alerts will notify you when done."
                                    : "Pick a duration or custom timer to start your focus sprint.",
                                style: TextStyle(
                                  fontSize: 11,
                                  color: widget.theme.textSecondary,
                                  height: 1.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTimeStepper({
    required String label,
    required int value,
    required int max,
    required ValueChanged<int> onChanged,
  }) {
    return Column(
      children: [
        Text(label, style: widget.theme.fontMono(fontSize: 11, color: widget.theme.textSecondary)),
        const SizedBox(height: 4),
        Container(
          decoration: BoxDecoration(
            color: widget.theme.cardBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: widget.theme.border, width: 1.5),
          ),
          child: Column(
            children: [
              InkWell(
                onTap: () => onChanged(value < max ? value + 1 : 0),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: Icon(Icons.keyboard_arrow_up_rounded, size: 20),
                ),
              ),
              Text(
                value.toString().padLeft(2, '0'),
                style: widget.theme.fontMono(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              InkWell(
                onTap: () => onChanged(value > 0 ? value - 1 : max),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: Icon(Icons.keyboard_arrow_down_rounded, size: 20),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildQuickAddChip(String label, int secondsToAdd) {
    return BouncyTap(
      onTap: () => _addTime(secondsToAdd),
      scaleFraction: 0.90,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: widget.theme.cardBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: widget.theme.border, width: 1.5),
        ),
        child: Text(
          label,
          style: widget.theme.fontMono(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: widget.theme.primary,
          ),
        ),
      ),
    );
  }

  Widget _buildActionBtn({
    required String label,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
    bool isLarge = false,
  }) {
    final double size = isLarge ? 68 : 54;
    return Column(
      children: [
        BouncyTap(
          onTap: onTap,
          scaleFraction: 0.88,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: widget.theme.border, width: 2.5),
              boxShadow: [
                BoxShadow(
                  color: widget.theme.border.withValues(alpha: 0.3),
                  offset: const Offset(2, 3),
                  blurRadius: 0,
                ),
              ],
            ),
            child: Icon(
              icon,
              size: isLarge ? 32 : 24,
              color: isLarge ? Colors.white : widget.theme.text,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: widget.theme.fontMono(fontSize: 12, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }

  Widget _buildPresetChip(String label, int seconds) {
    final bool isSelected = (_initialSeconds == seconds && !_showCustomInput);
    return BouncyTap(
      onTap: () {
        setState(() => _showCustomInput = false);
        _setPreset(seconds);
      },
      scaleFraction: 0.92,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected ? widget.theme.primary : widget.theme.bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? widget.theme.primary : widget.theme.border,
            width: 1.8,
          ),
        ),
        child: Text(
          label,
          style: widget.theme.fontDisplay(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: isSelected ? Colors.white : widget.theme.text,
          ),
        ),
      ),
    );
  }

  Widget _buildCustomChip() {
    final bool isSelected = _showCustomInput;
    return BouncyTap(
      onTap: () {
        SoundService().playTap();
        setState(() => _showCustomInput = !_showCustomInput);
      },
      scaleFraction: 0.92,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7.5),
        decoration: BoxDecoration(
          color: isSelected ? widget.theme.primary : widget.theme.primary.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: widget.theme.primary,
            width: 1.8,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: widget.theme.primary.withValues(alpha: 0.28),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isSelected ? Icons.check_circle_outline_rounded : Icons.tune_rounded,
              size: 14,
              color: isSelected ? Colors.white : widget.theme.primary,
            ),
            const SizedBox(width: 5),
            Text(
              "Custom",
              style: widget.theme.fontDisplay(
                fontSize: 12.5,
                fontWeight: FontWeight.bold,
                color: isSelected ? Colors.white : widget.theme.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
