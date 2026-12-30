/// Pure-Dart renderer. No dart:ui / Flutter imports on purpose, so it can run in
/// a background isolate (via `compute`) and be unit-tested with `flutter test`.
library;

import 'dart:math' as math;
import 'dart:typed_data';

const int kMaxOutputPixels = 12000000;

class Layout {
  final int cols, rows, cw, ch, outW, outH, finalW, wfRows;

  const Layout(this.cols, this.rows, this.cw, this.ch, this.outW, this.outH, this.finalW,
      [this.wfRows = 0]);

  /// Height of the picture part (without the waveform strip).
  int get asciiH => rows * ch;
}

Layout computeLayout({
  required int columns,
  required int width,
  required int srcW,
  required int srcH,
  required String compare,
  int wfRows = 0,
}) {
  var cw = math.max(2, (width / columns).round());
  if (cw.isOdd) cw += 1; // even cell sizes keep video encoders happy
  final ch = cw * 2;
  final rows = math.max(1, (columns * cw * srcH / (srcW * ch)).round());
  final outW = columns * cw;
  final outH = (rows + wfRows) * ch;
  final finalW = compare == 'side' ? outW * 2 : outW;
  if (finalW * outH > kMaxOutputPixels) {
    throw ArgumentError('Output would be ${finalW}x$outH px - too large. Lower the resolution or density.');
  }
  return Layout(columns, rows, cw, ch, outW, outH, finalW, wfRows);
}

/// Everything the background task needs; only sendable types.
class RenderRequest {
  final Uint8List srcRgb;
  final int srcW, srcH;
  final Float32List masks;
  final List<String> chars;
  final int cw, ch, cols, rows, outW, outH;
  final String colorMode, compare;
  final int fg, bg;
  final List<int> palette;
  final double brightness, contrast, saturation;
  final bool randomChars, invert, wantText;

  /// Waveform strip under the picture (video only): number of rows, bar heights 0..1 per column,
  /// and the glyph used to draw the bars.
  final int wfRows;
  final Float32List? amps;
  final int denseIdx;

  /// Seed for the matrix-style random characters; videos pass the frame number so the rain moves.
  final int frameNo;

  const RenderRequest({
    required this.srcRgb,
    required this.srcW,
    required this.srcH,
    required this.masks,
    required this.chars,
    required this.cw,
    required this.ch,
    required this.cols,
    required this.rows,
    required this.outW,
    required this.outH,
    required this.colorMode,
    required this.compare,
    required this.fg,
    required this.bg,
    required this.palette,
    required this.brightness,
    required this.contrast,
    required this.saturation,
    required this.randomChars,
    required this.invert,
    required this.wantText,
    this.wfRows = 0,
    this.amps,
    this.denseIdx = 0,
    this.frameNo = 0,
  });
}

class RenderOutput {
  final Uint8List rgba;
  final int width, height;
  final String? text;
  const RenderOutput(this.rgba, this.width, this.height, this.text);
}

/// Box-filter resize of a packed RGB image.
Uint8List resizeRgb(Uint8List src, int sw, int sh, int dw, int dh) {
  final out = Uint8List(dw * dh * 3);
  final xs = sw / dw;
  final ys = sh / dh;
  for (var dy = 0; dy < dh; dy++) {
    final y0 = math.min((dy * ys).floor(), sh - 1);
    final y1 = math.min(math.max(y0 + 1, ((dy + 1) * ys).ceil()), sh);
    for (var dx = 0; dx < dw; dx++) {
      final x0 = math.min((dx * xs).floor(), sw - 1);
      final x1 = math.min(math.max(x0 + 1, ((dx + 1) * xs).ceil()), sw);
      var r = 0, g = 0, b = 0;
      for (var y = y0; y < y1; y++) {
        var p = (y * sw + x0) * 3;
        for (var x = x0; x < x1; x++) {
          r += src[p];
          g += src[p + 1];
          b += src[p + 2];
          p += 3;
        }
      }
      final n = (y1 - y0) * (x1 - x0);
      final o = (dy * dw + dx) * 3;
      out[o] = r ~/ n;
      out[o + 1] = g ~/ n;
      out[o + 2] = b ~/ n;
    }
  }
  return out;
}

/// 256-entry colour lookup (brightness -> colour) interpolated between palette stops.
Uint8List buildLut(List<int> stops) {
  final lut = Uint8List(256 * 3);
  final n = stops.length;
  for (var i = 0; i < 256; i++) {
    final pos = n == 1 ? 0.0 : i / 255 * (n - 1);
    final lo = math.min(pos.floor(), n - 1);
    final hi = math.min(lo + 1, n - 1);
    final t = pos - lo;
    for (var k = 0; k < 3; k++) {
      final shift = 16 - 8 * k; // R, G, B
      final a = (stops[lo] >> shift) & 0xFF;
      final b = (stops[hi] >> shift) & 0xFF;
      lut[i * 3 + k] = (a + (b - a) * t).round();
    }
  }
  return lut;
}

int _clamp255(double v) => v < 0 ? 0 : (v > 255 ? 255 : v.round());

/// Top-level so it can be handed to `compute`.
RenderOutput renderTask(RenderRequest q) {
  final cols = q.cols, rows = q.rows, n = q.chars.length;
  final totalRows = rows + q.wfRows;
  final asciiH = rows * q.ch;
  final small = resizeRgb(q.srcRgb, q.srcW, q.srcH, cols, rows);
  final cells = cols * rows;

  final idx = Int32List(totalRows * cols); // waveform rows start as blank (index 0)
  final fgRgb = Uint8List(totalRows * cols * 3);
  final lut = q.colorMode == 'palette' ? buildLut(q.palette) : null;
  final rng = math.Random(1234 + q.frameNo ~/ 3);
  final bAdd = q.brightness * 2.55;
  final fgR = (q.fg >> 16) & 0xFF, fgG = (q.fg >> 8) & 0xFF, fgB = q.fg & 0xFF;

  for (var i = 0; i < cells; i++) {
    var r = (small[i * 3] - 127.5) * q.contrast + 127.5 + bAdd;
    var g = (small[i * 3 + 1] - 127.5) * q.contrast + 127.5 + bAdd;
    var b = (small[i * 3 + 2] - 127.5) * q.contrast + 127.5 + bAdd;
    final gray = 0.299 * r + 0.587 * g + 0.114 * b;
    r = gray + (r - gray) * q.saturation;
    g = gray + (g - gray) * q.saturation;
    b = gray + (b - gray) * q.saturation;
    final ri = _clamp255(r), gi = _clamp255(g), bi = _clamp255(b);
    final lum = math.min(255.0, math.max(0.0, 0.299 * ri + 0.587 * gi + 0.114 * bi));

    if (q.randomChars) {
      idx[i] = lum > 28 ? 1 + rng.nextInt(n - 1) : 0; // matrix rain: random glyph, picture sets brightness
    } else {
      final sel = q.invert ? 255 - lum : lum;
      idx[i] = (sel / 255 * (n - 1)).round();
    }

    switch (q.colorMode) {
      case 'rgb':
        fgRgb[i * 3] = ri;
        fgRgb[i * 3 + 1] = gi;
        fgRgb[i * 3 + 2] = bi;
        break;
      case 'mono':
        fgRgb[i * 3] = fgR;
        fgRgb[i * 3 + 1] = fgG;
        fgRgb[i * 3 + 2] = fgB;
        break;
      default:
        final table = lut!;
        final li = lum.toInt().clamp(0, 255);
        fgRgb[i * 3] = table[li * 3];
        fgRgb[i * 3 + 1] = table[li * 3 + 1];
        fgRgb[i * 3 + 2] = table[li * 3 + 2];
    }
  }

  // ---- waveform strip -----------------------------------------------------
  final accent = q.colorMode == 'mono'
      ? q.fg
      : (q.colorMode == 'palette' ? q.palette.last : 0x3DDC84);
  if (q.wfRows > 0) {
    final amps = q.amps;
    final aR = (accent >> 16) & 0xFF, aG = (accent >> 8) & 0xFF, aB = accent & 0xFF;
    for (var wr = 0; wr < q.wfRows; wr++) {
      final dist = (wr + 0.5 - q.wfRows / 2.0).abs();
      for (var c = 0; c < cols; c++) {
        final a = (amps != null && c < amps.length) ? amps[c] : 0.0;
        final half = math.max(a * q.wfRows / 2.0, 0.5);
        final cell = (rows + wr) * cols + c;
        idx[cell] = dist <= half ? q.denseIdx : 0;
        fgRgb[cell * 3] = aR;
        fgRgb[cell * 3 + 1] = aG;
        fgRgb[cell * 3 + 2] = aB;
      }
    }
  }

  String? text;
  if (q.wantText) {
    final sb = StringBuffer();
    for (var r = 0; r < totalRows; r++) {
      for (var c = 0; c < cols; c++) {
        sb.write(q.chars[idx[r * cols + c]]);
      }
      if (r < totalRows - 1) sb.write('\n');
    }
    text = sb.toString();
  }

  // ---- compose the ASCII picture ----------------------------------------
  final cw = q.cw, ch = q.ch, outW = q.outW, outH = q.outH;
  final totalW = q.compare == 'side' ? outW * 2 : outW;
  final xOff = q.compare == 'side' ? outW : 0;
  final out = Uint8List(totalW * outH * 4);
  final bgR = (q.bg >> 16) & 0xFF, bgG = (q.bg >> 8) & 0xFF, bgB = q.bg & 0xFF;
  final masks = q.masks;
  final maskSize = cw * ch;

  for (var r = 0; r < totalRows; r++) {
    for (var c = 0; c < cols; c++) {
      final cell = r * cols + c;
      final fr = fgRgb[cell * 3], fg = fgRgb[cell * 3 + 1], fb = fgRgb[cell * 3 + 2];
      final dr = fr - bgR, dg = fg - bgG, db = fb - bgB;
      final maskBase = idx[cell] * maskSize;
      for (var y = 0; y < ch; y++) {
        var o = (((r * ch + y) * totalW) + xOff + c * cw) * 4;
        var m = maskBase + y * cw;
        for (var x = 0; x < cw; x++) {
          final a = masks[m++];
          out[o] = (bgR + a * dr).round();
          out[o + 1] = (bgG + a * dg).round();
          out[o + 2] = (bgB + a * db).round();
          out[o + 3] = 255;
          o += 4;
        }
      }
    }
  }

  // ---- before / after ---------------------------------------------------
  if (q.compare != 'none') {
    final orig = resizeRgb(q.srcRgb, q.srcW, q.srcH, outW, asciiH);
    final copyW = q.compare == 'side' ? outW : outW ~/ 2;
    if (q.compare == 'side' && outH > asciiH) {
      // the original has no waveform strip: fill that corner with the background colour
      for (var y = asciiH; y < outH; y++) {
        var o = y * totalW * 4;
        for (var x = 0; x < outW; x++) {
          out[o] = bgR;
          out[o + 1] = bgG;
          out[o + 2] = bgB;
          out[o + 3] = 255;
          o += 4;
        }
      }
    }
    for (var y = 0; y < asciiH; y++) {
      var o = y * totalW * 4;
      var s = y * outW * 3;
      for (var x = 0; x < copyW; x++) {
        out[o] = orig[s];
        out[o + 1] = orig[s + 1];
        out[o + 2] = orig[s + 2];
        out[o + 3] = 255;
        o += 4;
        s += 3;
      }
    }
    if (q.compare == 'split') {
      final ar = (accent >> 16) & 0xFF, ag = (accent >> 8) & 0xFF, ab = accent & 0xFF;
      final half = outW ~/ 2;
      for (var y = 0; y < asciiH; y++) {
        for (var x = math.max(half - 1, 0); x <= half && x < outW; x++) {
          final o = (y * totalW + x) * 4;
          out[o] = ar;
          out[o + 1] = ag;
          out[o + 2] = ab;
        }
      }
    }
  }

  return RenderOutput(out, totalW, outH, text);
}
