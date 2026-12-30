import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;

const String kFontRegular = 'PlexMono';
const String kFontBold = 'PlexMonoBold';

bool _fontsReady = false;

/// Registers the bundled IBM Plex Mono so glyphs look the same on every platform.
Future<void> ensureFonts() async {
  if (_fontsReady) return;
  final regular = FontLoader(kFontRegular)
    ..addFont(rootBundle.load('assets/fonts/IBMPlexMono-Regular.ttf'));
  final bold = FontLoader(kFontBold)
    ..addFont(rootBundle.load('assets/fonts/IBMPlexMono-Bold.ttf'));
  await Future.wait([regular.load(), bold.load()]);
  _fontsReady = true;
}

/// One rasterised alpha mask (cw x ch, values 0..1) per character.
class GlyphSet {
  final List<String> chars;
  final Float32List masks; // chars.length * ch * cw
  final int cw;
  final int ch;
  final int dense; // index of the glyph with the most ink (used for the waveform bars)
  const GlyphSet(this.chars, this.masks, this.cw, this.ch, this.dense);
}

final Map<String, GlyphSet> _cache = {};

Future<GlyphSet> buildGlyphs({
  required String charset,
  required int cw,
  required int ch,
  required double scale,
  required bool bold,
  required bool sort,
}) async {
  final key = '$charset|$cw|$ch|$scale|$bold|$sort';
  final cached = _cache[key];
  if (cached != null) return cached;
  await ensureFonts();

  final style = TextStyle(
    fontFamily: bold ? kFontBold : kFontRegular,
    fontSize: (ch * 0.8 * scale).clamp(3.0, 400.0).toDouble(),
    color: const ui.Color(0xFFFFFFFF),
    height: 1.0,
  );

  final chars = <String>[];
  final masks = <Float32List>[];
  final seen = <String>{};
  for (final rune in charset.runes) {
    final c = String.fromCharCode(rune);
    if (c == '\n' || c == '\r' || c == '\t' || !seen.add(c)) continue;
    chars.add(c);
    masks.add(c == ' ' ? Float32List(cw * ch) : await _rasterise(c, style, cw, ch));
    if (chars.length >= 64) break;
  }
  if (chars.length < 2) {
    throw const FormatException('Need at least 2 different characters in the character set.');
  }

  var order = List<int>.generate(chars.length, (i) => i);
  if (sort) {
    final ink = [
      for (final m in masks) m.fold<double>(0, (a, b) => a + b) / m.length
    ];
    order.sort((a, b) {
      final cmp = ink[a].compareTo(ink[b]);
      return cmp != 0 ? cmp : a.compareTo(b);
    });
  }

  var peak = 0.0;
  for (final m in masks) {
    for (final v in m) {
      if (v > peak) peak = v;
    }
  }
  final scaleBack = peak > 0 ? 1 / peak : 1.0; // tiny cells lose peak brightness to anti-aliasing
  final flat = Float32List(chars.length * cw * ch);
  for (var k = 0; k < order.length; k++) {
    final src = masks[order[k]];
    final base = k * cw * ch;
    for (var i = 0; i < src.length; i++) {
      flat[base + i] = src[i] * scaleBack;
    }
  }
  var dense = 0;
  var denseInk = -1.0;
  for (var k = 0; k < order.length; k++) {
    var ink = 0.0;
    for (var i = 0; i < cw * ch; i++) {
      ink += flat[k * cw * ch + i];
    }
    if (ink > denseInk) {
      denseInk = ink;
      dense = k;
    }
  }
  final set = GlyphSet([for (final i in order) chars[i]], flat, cw, ch, dense);
  if (_cache.length > 24) _cache.clear();
  _cache[key] = set;
  return set;
}

Future<Float32List> _rasterise(String c, TextStyle style, int cw, int ch) async {
  final painter = TextPainter(
    text: TextSpan(text: c, style: style),
    textDirection: ui.TextDirection.ltr,
  )..layout();
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder, ui.Rect.fromLTWH(0, 0, cw.toDouble(), ch.toDouble()));
  painter.paint(
    canvas,
    ui.Offset((cw - painter.width) / 2, (ch - painter.height) / 2),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(cw, ch);
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  image.dispose();
  picture.dispose();
  painter.dispose();
  final out = Float32List(cw * ch);
  if (data != null) {
    final bytes = data.buffer.asUint8List();
    for (var i = 0; i < out.length; i++) {
      out[i] = bytes[i * 4 + 3] / 255.0; // coverage = alpha of white-on-transparent
    }
  }
  return out;
}
