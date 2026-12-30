/// Amplitude envelope of raw audio, used to draw the waveform strip. Pure Dart.
library;

import 'dart:math' as math;
import 'dart:typed_data';

class AudioEnvelope {
  static const int block = 64;

  final Float32List env; // peak per block of [block] samples
  final double blocksPerSecond;
  final double norm;

  AudioEnvelope._(this.env, this.blocksPerSecond, this.norm);

  /// [pcm] is signed 16-bit little-endian mono samples at [sampleRate] Hz.
  factory AudioEnvelope.fromPcm16(Uint8List pcm, int sampleRate) {
    final samples = pcm.length ~/ 2;
    final view = ByteData.sublistView(pcm);
    final blocks = math.max(1, (samples + block - 1) ~/ block);
    final env = Float32List(blocks);
    for (var i = 0; i < samples; i++) {
      final v = view.getInt16(i * 2, Endian.little).abs().toDouble();
      final b = i ~/ block;
      if (v > env[b]) env[b] = v;
    }
    // 99.5th percentile, so one loud click does not flatten the rest
    final sorted = Float32List.fromList(env)..sort();
    final p = sorted[math.min(sorted.length - 1, (sorted.length * 0.995).floor())];
    return AudioEnvelope._(env, sampleRate / block, math.max(p, 1.0));
  }

  /// Bar heights (0..1) for [cols] columns around time [t] seconds.
  Float32List ampsAt(double t, int cols, {double window = 0.12}) {
    final out = Float32List(cols);
    final i0 = math.max(((t - window / 2) * blocksPerSecond).floor(), 0);
    final i1 = math.min(((t + window / 2) * blocksPerSecond).floor() + 1, env.length);
    final len = i1 - i0;
    if (len < 2) return out;
    for (var c = 0; c < cols; c++) {
      final pos = cols == 1 ? 0.0 : c * (len - 1) / (cols - 1);
      final lo = pos.floor();
      final hi = math.min(lo + 1, len - 1);
      final f = pos - lo;
      final v = env[i0 + lo] * (1 - f) + env[i0 + hi] * f;
      out[c] = math.sqrt((v / norm).clamp(0.0, 1.0));
    }
    return out;
  }
}
