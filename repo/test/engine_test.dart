import 'dart:typed_data';

import 'package:ascii_forge/engine/audio.dart';
import 'package:ascii_forge/engine/params.dart';
import 'package:ascii_forge/engine/presets.dart';
import 'package:ascii_forge/engine/render.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fake glyphs: char i covers i/(n-1) of every pixel, so brightness maps to ink.
Float32List fakeMasks(int n, int cw, int ch) {
  final m = Float32List(n * cw * ch);
  for (var k = 0; k < n; k++) {
    for (var i = 0; i < cw * ch; i++) {
      m[k * cw * ch + i] = k / (n - 1);
    }
  }
  return m;
}

RenderRequest request({
  required Uint8List rgb,
  required int w,
  required int h,
  String colorMode = 'rgb',
  String compare = 'none',
  bool wantText = true,
  bool invert = false,
}) {
  final chars = ' .:-=+*#%@'.split('');
  final layout = computeLayout(columns: 20, width: 160, srcW: w, srcH: h, compare: compare);
  return RenderRequest(
    srcRgb: rgb,
    srcW: w,
    srcH: h,
    masks: fakeMasks(chars.length, layout.cw, layout.ch),
    chars: chars,
    cw: layout.cw,
    ch: layout.ch,
    cols: layout.cols,
    rows: layout.rows,
    outW: layout.outW,
    outH: layout.outH,
    colorMode: colorMode,
    compare: compare,
    fg: 0xFFFFFF,
    bg: 0x000000,
    palette: const [0x000000, 0xFF0000],
    brightness: 0,
    contrast: 1,
    saturation: 1,
    randomChars: false,
    invert: invert,
    wantText: wantText,
  );
}

Uint8List solid(int w, int h, int v) => Uint8List.fromList(List.filled(w * h * 3, v));

void main() {
  test('layout keeps even cell sizes and aspect ratio', () {
    final l = computeLayout(columns: 100, width: 1280, srcW: 1920, srcH: 1080, compare: 'none');
    expect(l.cw.isEven, isTrue);
    expect(l.ch, l.cw * 2);
    expect(l.outW, l.cols * l.cw);
    expect((l.outW / l.outH - 1920 / 1080).abs(), lessThan(0.1));
  });

  test('layout refuses absurd sizes', () {
    expect(
      () => computeLayout(columns: 30, width: 2560, srcW: 100, srcH: 100000, compare: 'none'),
      throwsArgumentError,
    );
  });

  test('resizeRgb averages blocks', () {
    final src = Uint8List.fromList([0, 0, 0, 100, 100, 100, 200, 200, 200, 100, 100, 100]);
    final out = resizeRgb(src, 4, 1, 2, 1);
    expect(out.toList(), [50, 50, 50, 150, 150, 150]);
  });

  test('white picture -> densest character, black -> blank', () {
    final white = renderTask(request(rgb: solid(40, 20, 255), w: 40, h: 20));
    final black = renderTask(request(rgb: solid(40, 20, 0), w: 40, h: 20));
    expect(white.text!.replaceAll('\n', '').split('').toSet(), {'@'});
    expect(black.text!.replaceAll('\n', '').split('').toSet(), {' '});
    expect(white.rgba[0], 255); // fully inked white-on-black
    expect(black.rgba[0], 0);
    expect(white.rgba[3], 255); // opaque
  });

  test('invert swaps the character choice', () {
    final r = renderTask(request(rgb: solid(40, 20, 255), w: 40, h: 20, invert: true));
    expect(r.text!.replaceAll('\n', '').split('').toSet(), {' '});
  });

  test('side by side doubles the width', () {
    final r = renderTask(request(rgb: solid(40, 20, 128), w: 40, h: 20, compare: 'side'));
    final l = computeLayout(columns: 20, width: 160, srcW: 40, srcH: 20, compare: 'side');
    expect(r.width, l.outW * 2);
    expect(r.rgba.length, r.width * r.height * 4);
  });

  test('palette mode maps brightness onto the gradient', () {
    final r = renderTask(request(rgb: solid(40, 20, 255), w: 40, h: 20, colorMode: 'palette'));
    expect(r.rgba[0], 255); // top palette stop is red
    expect(r.rgba[1], 0);
  });

  test('params survive a JSON round trip and bad input', () {
    final p = const ForgeParams().withStyle(styleById('matrix')).copyWith(columns: 99);
    final back = ForgeParams.fromJson(p.toJson());
    expect(back.columns, 99);
    expect(back.randomChars, isTrue);
    expect(back.palette, p.palette);
    final junk = ForgeParams.fromJson({'columns': 'many', 'colorMode': 'neon', 'palette': 3});
    expect(junk.columns, 160);
    expect(junk.colorMode, 'rgb');
  });

  test('waveform rows are added under the picture and follow the amplitudes', () {
    const cols = 20;
    final layout = computeLayout(columns: cols, width: 160, srcW: 40, srcH: 20, compare: 'none', wfRows: 4);
    expect(layout.outH, (layout.rows + 4) * layout.ch);
    final chars = ' .:-=+*#%@'.split('');
    final amps = Float32List(cols);
    for (var c = 0; c < cols; c++) {
      amps[c] = c < 10 ? 1.0 : 0.0; // left half loud, right half silent
    }
    final r = renderTask(RenderRequest(
      srcRgb: solid(40, 20, 0),
      srcW: 40,
      srcH: 20,
      masks: fakeMasks(chars.length, layout.cw, layout.ch),
      chars: chars,
      cw: layout.cw,
      ch: layout.ch,
      cols: layout.cols,
      rows: layout.rows,
      outW: layout.outW,
      outH: layout.outH,
      colorMode: 'mono',
      compare: 'none',
      fg: 0xFFFFFF,
      bg: 0x000000,
      palette: const [0x000000, 0xFF0000],
      brightness: 0,
      contrast: 1,
      saturation: 1,
      randomChars: false,
      invert: false,
      wantText: true,
      wfRows: 4,
      amps: amps,
      denseIdx: 9,
    ));
    final lines = r.text!.split('\n');
    expect(lines.length, layout.rows + 4);
    final strip = lines.sublist(layout.rows);
    expect(strip.first.substring(0, 10), '@@@@@@@@@@'); // loud side fills every strip row
    expect(strip.first.substring(10).replaceAll(' ', ''), isEmpty); // silent side is blank in the outer row
    expect(r.height, layout.outH);
  });

  test('audio envelope: loud section gives tall bars, silence gives none', () {
    const sr = 8000;
    final pcm = ByteData(sr * 2 * 2); // 2 seconds
    for (var i = 0; i < sr; i++) {
      pcm.setInt16(i * 2, i.isEven ? 20000 : -20000, Endian.little); // first second loud
    }
    final env = AudioEnvelope.fromPcm16(pcm.buffer.asUint8List(), sr);
    final loud = env.ampsAt(0.5, 10);
    final quiet = env.ampsAt(1.6, 10);
    expect(loud.every((v) => v > 0.9), isTrue);
    expect(quiet.every((v) => v < 0.05), isTrue);
  });
}
