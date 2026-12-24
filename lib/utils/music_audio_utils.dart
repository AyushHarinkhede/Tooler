import 'dart:math' as math;
import 'dart:typed_data';

class PitchReading {
  final double frequencyHz;
  final String noteName;
  final int octave;
  final double targetHz;
  final double centsOffset;

  const PitchReading({
    required this.frequencyHz,
    required this.noteName,
    required this.octave,
    required this.targetHz,
    required this.centsOffset,
  });

  String get fullNote => '$noteName$octave';
  bool get isInTune => centsOffset.abs() <= 5.0;
}

/// Pure-Dart metronome click synthesizer, reference sine tone WAV builder,
/// note/frequency converter, and autocorrelation pitch detector.
abstract final class MusicAudioUtils {
  static const List<String> noteNames = [
    'C',
    'C#',
    'D',
    'D#',
    'E',
    'F',
    'F#',
    'G',
    'G#',
    'A',
    'A#',
    'B',
  ];

  static const Map<String, double> standardGuitarStrings = {
    'E2': 82.41,
    'A2': 110.00,
    'D3': 146.83,
    'G3': 196.00,
    'B3': 246.94,
    'E4': 329.63,
  };

  /// Maps a measured frequency (Hz) to the nearest musical note & cents offset.
  static PitchReading frequencyToNote(double frequencyHz, {double a4Hz = 440.0}) {
    final safeHz = frequencyHz.clamp(20.0, 4200.0);
    final midiFloat = 69.0 + 12.0 * (math.log(safeHz / a4Hz) / math.ln2);
    final nearestMidi = midiFloat.round();
    final targetHz = a4Hz * math.pow(2.0, (nearestMidi - 69) / 12.0);
    final cents = 1200.0 * (math.log(safeHz / targetHz) / math.ln2);
    final noteIdx = ((nearestMidi % 12) + 12) % 12;
    final octave = (nearestMidi ~/ 12) - 1;
    return PitchReading(
      frequencyHz: safeHz,
      noteName: noteNames[noteIdx],
      octave: octave,
      targetHz: targetHz,
      centsOffset: cents,
    );
  }

  /// Generates a crisp PCM16 mono WAV metronome click (no temp files needed).
  static Uint8List generateClickWav({
    bool accent = false,
    int sampleRate = 22050,
  }) {
    final freq = accent ? 1180.0 : 840.0;
    final durationMs = accent ? 48 : 36;
    final numSamples = (sampleRate * durationMs / 1000).round();
    final pcm = Int16List(numSamples);
    for (int i = 0; i < numSamples; i++) {
      final t = i / sampleRate;
      final env = math.exp(-t * (accent ? 68.0 : 82.0));
      final sample = math.sin(2 * math.pi * freq * t) * env * (accent ? 0.92 : 0.72);
      pcm[i] = (sample * 32767).round().clamp(-32768, 32767);
    }
    return _wrapPcm16MonoWav(pcm, sampleRate);
  }

  /// Generates a smooth PCM16 mono sine tone WAV for pitch reference playback.
  static Uint8List generateSineToneWav({
    required double frequencyHz,
    int durationMs = 1100,
    int sampleRate = 22050,
  }) {
    final numSamples = (sampleRate * durationMs / 1000).round();
    final pcm = Int16List(numSamples);
    final fadeSamples = math.min(numSamples ~/ 10, (sampleRate * 0.03).round());
    for (int i = 0; i < numSamples; i++) {
      final t = i / sampleRate;
      double env = 1.0;
      if (i < fadeSamples) env = i / fadeSamples;
      if (i > numSamples - fadeSamples) env = (numSamples - i) / fadeSamples;
      final sample = math.sin(2 * math.pi * frequencyHz * t) * env * 0.55;
      pcm[i] = (sample * 32767).round().clamp(-32768, 32767);
    }
    return _wrapPcm16MonoWav(pcm, sampleRate);
  }

  /// Normalized autocorrelation pitch detector for mono PCM samples in [-1, 1].
  static double? detectPitchHz(
    List<double> samples, {
    int sampleRate = 16000,
    double minHz = 65.0,
    double maxHz = 1100.0,
  }) {
    final n = samples.length;
    if (n < 256) return null;

    double rms = 0;
    for (final s in samples) {
      rms += s * s;
    }
    rms = math.sqrt(rms / n);
    if (rms < 0.012) return null;

    final minLag = (sampleRate / maxHz).floor().clamp(4, n ~/ 2);
    final maxLag = (sampleRate / minHz).ceil().clamp(minLag + 1, n ~/ 2);

    final corrs = List<double>.filled(maxLag - minLag + 1, 0.0);
    double bestCorr = 0.0;
    for (int lag = minLag; lag <= maxLag; lag++) {
      double num = 0.0;
      double denA = 0.0;
      double denB = 0.0;
      final limit = n - lag;
      for (int i = 0; i < limit; i++) {
        final a = samples[i];
        final b = samples[i + lag];
        num += a * b;
        denA += a * a;
        denB += b * b;
      }
      final den = math.sqrt(denA * denB);
      if (den <= 1e-9) continue;
      final corr = num / den;
      corrs[lag - minLag] = corr;
      if (corr > bestCorr) {
        bestCorr = corr;
      }
    }

    if (bestCorr < 0.62) return null;
    final threshold = math.max(0.62, bestCorr * 0.92);
    // Pick the first local peak (smallest lag = highest fundamental frequency)
    // to avoid octave/sub-harmonic period doubling/tripling.
    for (int idx = 1; idx < corrs.length - 1; idx++) {
      final c = corrs[idx];
      if (c >= threshold && c >= corrs[idx - 1] && c >= corrs[idx + 1]) {
        return sampleRate / (minLag + idx);
      }
    }
    final bestIdx = corrs.indexOf(bestCorr);
    return sampleRate / (minLag + bestIdx);
  }

  static Uint8List _wrapPcm16MonoWav(Int16List samples, int sampleRate) {
    final dataLen = samples.length * 2;
    final bytes = Uint8List(44 + dataLen);
    final bd = ByteData.sublistView(bytes);
    void writeAscii(int offset, String s) {
      for (int i = 0; i < s.length; i++) {
        bytes[offset + i] = s.codeUnitAt(i);
      }
    }

    writeAscii(0, 'RIFF');
    bd.setUint32(4, 36 + dataLen, Endian.little);
    writeAscii(8, 'WAVE');
    writeAscii(12, 'fmt ');
    bd.setUint32(16, 16, Endian.little);
    bd.setUint16(20, 1, Endian.little); // PCM
    bd.setUint16(22, 1, Endian.little); // mono
    bd.setUint32(24, sampleRate, Endian.little);
    bd.setUint32(28, sampleRate * 2, Endian.little);
    bd.setUint16(32, 2, Endian.little);
    bd.setUint16(34, 16, Endian.little);
    writeAscii(36, 'data');
    bd.setUint32(40, dataLen, Endian.little);
    for (int i = 0; i < samples.length; i++) {
      bd.setInt16(44 + i * 2, samples[i], Endian.little);
    }
    return bytes;
  }
}
