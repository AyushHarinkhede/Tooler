import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../services/sound_service.dart';
import '../theme/stationery_theme.dart';
import '../utils/music_audio_utils.dart';
import 'bouncy_tap.dart';

/// Integrated Metronome & Pitch Tuner panel embedded inside Noise Capture.
class MetronomeTunerPanel extends StatefulWidget {
  final StationeryTheme theme;
  final double liveAmplitude;

  const MetronomeTunerPanel({
    super.key,
    required this.theme,
    this.liveAmplitude = 0.0,
  });

  @override
  State<MetronomeTunerPanel> createState() => _MetronomeTunerPanelState();
}

class _MetronomeTunerPanelState extends State<MetronomeTunerPanel> {
  final AudioPlayer _clickPlayer = AudioPlayer();
  final AudioPlayer _tonePlayer = AudioPlayer();
  late final Uint8List _accentWav;
  late final Uint8List _normalWav;

  int _bpm = 100;
  int _beatsPerBar = 4;
  int _currentBeat = 0;
  bool _isPlaying = false;
  Timer? _beatTimer;
  double _selectedRefHz = 440.0;
  String _selectedRefNote = 'A4';
  final List<DateTime> _tapTimes = [];

  @override
  void initState() {
    super.initState();
    _accentWav = MusicAudioUtils.generateClickWav(accent: true);
    _normalWav = MusicAudioUtils.generateClickWav(accent: false);
  }

  @override
  void dispose() {
    _beatTimer?.cancel();
    _clickPlayer.dispose();
    _tonePlayer.dispose();
    super.dispose();
  }

  void _toggleMetronome() {
    SoundService().playClick();
    if (_isPlaying) {
      _beatTimer?.cancel();
      _beatTimer = null;
      setState(() {
        _isPlaying = false;
        _currentBeat = 0;
      });
      return;
    }
    setState(() {
      _isPlaying = true;
      _currentBeat = 0;
    });
    _scheduleMetronome();
  }

  void _scheduleMetronome() {
    _beatTimer?.cancel();
    _fireBeat();
    final intervalMs = (60000 / _bpm).round().clamp(220, 2000);
    _beatTimer = Timer.periodic(Duration(milliseconds: intervalMs), (_) {
      if (mounted && _isPlaying) _fireBeat();
    });
  }

  void _fireBeat() {
    final nextBeat = (_currentBeat % _beatsPerBar) + 1;
    final isAccent = nextBeat == 1;
    setState(() => _currentBeat = nextBeat);
    HapticFeedback.selectionClick();
    try {
      _clickPlayer.play(BytesSource(isAccent ? _accentWav : _normalWav));
    } catch (_) {}
  }

  void _setBpm(int bpm) {
    final clamped = bpm.clamp(40, 220);
    if (clamped == _bpm) return;
    setState(() => _bpm = clamped);
    if (_isPlaying) _scheduleMetronome();
  }

  void _handleTapTempo() {
    final now = DateTime.now();
    if (_tapTimes.isNotEmpty &&
        now.difference(_tapTimes.last).inMilliseconds > 2500) {
      _tapTimes.clear();
    }
    _tapTimes.add(now);
    if (_tapTimes.length > 5) _tapTimes.removeAt(0);
    if (_tapTimes.length >= 2) {
      final spanMs = _tapTimes.last.difference(_tapTimes.first).inMilliseconds;
      final avgMs = spanMs / (_tapTimes.length - 1);
      if (avgMs > 0) _setBpm((60000 / avgMs).round());
    }
    HapticFeedback.lightImpact();
  }

  Future<void> _playReferenceTone(String label, double hz) async {
    SoundService().playTap();
    setState(() {
      _selectedRefNote = label;
      _selectedRefHz = hz;
    });
    final wav = MusicAudioUtils.generateSineToneWav(frequencyHz: hz);
    try {
      await _tonePlayer.stop();
      await _tonePlayer.play(BytesSource(wav));
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final reading = MusicAudioUtils.frequencyToNote(_selectedRefHz);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // METRONOME CARD
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: theme.cardBg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: theme.border, width: 1.2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.av_timer_rounded, color: theme.primary, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Metronome',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: theme.text,
                      ),
                    ),
                  ),
                  Text(
                    '$_bpm BPM',
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: theme.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(_beatsPerBar, (i) {
                  final active = _isPlaying && _currentBeat == i + 1;
                  final accent = i == 0;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 90),
                    margin: const EdgeInsets.symmetric(horizontal: 5),
                    width: active ? 22 : 16,
                    height: active ? 22 : 16,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: active
                          ? (accent ? const Color(0xFFF59E0B) : theme.primary)
                          : theme.lavenderCard,
                      border: Border.all(
                        color: active ? Colors.transparent : theme.border,
                      ),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 10),
              Slider(
                value: _bpm.toDouble(),
                min: 40,
                max: 220,
                activeColor: theme.primary,
                onChanged: (v) => _setBpm(v.round()),
              ),
              Row(
                children: [
                  for (final sig in [3, 4, 6])
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text('$sig/4'),
                        selected: _beatsPerBar == sig,
                        onSelected: (_) {
                          setState(() {
                            _beatsPerBar = sig;
                            _currentBeat = 0;
                          });
                        },
                      ),
                    ),
                  const Spacer(),
                  BouncyTap(
                    onTap: _handleTapTempo,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: theme.lavenderCard,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: theme.border),
                      ),
                      child: Text(
                        'Tap',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: theme.text,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  BouncyTap(
                    key: const ValueKey('metronome_toggle_btn'),
                    onTap: _toggleMetronome,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: _isPlaying ? const Color(0xFFE11D48) : theme.primary,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        _isPlaying ? 'Stop' : 'Start',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // PITCH TUNER / REFERENCE TONES CARD
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: theme.cardBg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: theme.border, width: 1.2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.music_note_rounded, color: theme.primary, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Pitch Tuner & Reference Fork',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: theme.text,
                      ),
                    ),
                  ),
                  Text(
                    '$_selectedRefNote • ${reading.frequencyHz.toStringAsFixed(1)} Hz',
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: theme.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Tap any guitar string or concert A440 to hear a pure sine reference tone.',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11.5,
                  color: theme.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final entry in {
                    ...MusicAudioUtils.standardGuitarStrings,
                    'A4': 440.0,
                  }.entries)
                    BouncyTap(
                      onTap: () => _playReferenceTone(entry.key, entry.value),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: _selectedRefNote == entry.key
                              ? theme.primary
                              : theme.lavenderCard,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: _selectedRefNote == entry.key
                                ? theme.primary
                                : theme.border,
                          ),
                        ),
                        child: Text(
                          '${entry.key} (${entry.value.toStringAsFixed(0)}Hz)',
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: _selectedRefNote == entry.key
                                ? ToolerTokens.onColor(theme.primary)
                                : theme.text,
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
    );
  }
}
