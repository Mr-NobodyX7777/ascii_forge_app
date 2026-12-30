import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../engine/glyphs.dart';
import '../engine/params.dart';
import '../engine/render.dart';

/// A decoded picture: packed RGB for the renderer plus a ui.Image for the before/after view.
class SourceImage {
  final Uint8List rgb;
  final int width, height;
  final ui.Image image;
  final String name;
  SourceImage(this.rgb, this.width, this.height, this.image, this.name);
}

const int _maxSourceWidth = 2560;

Future<SourceImage> decodeSource(Uint8List bytes, String name) async {
  var codec = await ui.instantiateImageCodec(bytes);
  var frame = await codec.getNextFrame();
  var image = frame.image;
  if (image.width > _maxSourceWidth) {
    image.dispose();
    codec.dispose();
    codec = await ui.instantiateImageCodec(bytes, targetWidth: _maxSourceWidth);
    frame = await codec.getNextFrame();
    image = frame.image;
  }
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  codec.dispose();
  if (data == null) throw const FormatException('Could not read that image.');
  final rgba = data.buffer.asUint8List();
  final pixels = image.width * image.height;
  final rgb = Uint8List(pixels * 3);
  for (var i = 0, j = 0, k = 0; i < pixels; i++, j += 4, k += 3) {
    rgb[k] = rgba[j];
    rgb[k + 1] = rgba[j + 1];
    rgb[k + 2] = rgba[j + 2];
  }
  return SourceImage(rgb, image.width, image.height, image, name);
}

Future<ui.Image> rgbaToImage(Uint8List rgba, int w, int h) {
  final completer = Completer<ui.Image>();
  ui.decodeImageFromPixels(rgba, w, h, ui.PixelFormat.rgba8888, completer.complete);
  return completer.future;
}

/// Holds the current picture + settings and keeps a live preview up to date.
class StudioController extends ChangeNotifier {
  ForgeParams params = const ForgeParams();
  SourceImage? source;
  ui.Image? preview;
  bool busy = false;
  bool sliderMode = false; // show before/after slider instead of the plain preview
  int waveformRows = 0; // video studios: rows of the audio waveform strip under the picture
  String? error;

  Timer? _debounce;
  int _generation = 0;

  Future<void> setSource(Uint8List bytes, String name) async {
    try {
      final next = await decodeSource(bytes, name);
      source?.image.dispose();
      source = next;
      error = null;
      notifyListeners();
      _schedule(immediate: true);
    } catch (e) {
      error = 'Could not open that image: $e';
      notifyListeners();
    }
  }

  void update(ForgeParams next) {
    params = next;
    notifyListeners();
    _schedule();
  }

  void setWaveformRows(int rows) {
    if (rows == waveformRows) return;
    waveformRows = rows;
    notifyListeners();
    _schedule();
  }

  void setSliderMode(bool on) {
    sliderMode = on;
    notifyListeners();
    _schedule(immediate: true);
  }

  void _schedule({bool immediate = false}) {
    _debounce?.cancel();
    if (source == null) return;
    if (immediate) {
      _renderPreview();
    } else {
      _debounce = Timer(const Duration(milliseconds: 220), _renderPreview);
    }
  }

  Future<RenderOutput> _render(ForgeParams p, SourceImage src, {required bool wantText}) async {
    final layout = computeLayout(
      columns: p.columns,
      width: p.width,
      srcW: src.width,
      srcH: src.height,
      compare: p.compare,
      wfRows: waveformRows,
    );
    final glyphs = await buildGlyphs(
      charset: p.charset,
      cw: layout.cw,
      ch: layout.ch,
      scale: p.glyphScale,
      bold: p.bold,
      sort: p.sortChars,
    );
    final request = RenderRequest(
      srcRgb: src.rgb,
      srcW: src.width,
      srcH: src.height,
      masks: glyphs.masks,
      chars: glyphs.chars,
      cw: layout.cw,
      ch: layout.ch,
      cols: layout.cols,
      rows: layout.rows,
      outW: layout.outW,
      outH: layout.outH,
      colorMode: p.colorMode,
      compare: p.compare,
      fg: p.fg,
      bg: p.bg,
      palette: p.palette,
      brightness: p.brightness,
      contrast: p.contrast,
      saturation: p.saturation,
      randomChars: p.randomChars,
      invert: p.invert,
      wantText: wantText,
      wfRows: waveformRows,
      amps: waveformRows > 0 ? _demoAmps(layout.cols) : null, // preview shows a sample wave
      denseIdx: glyphs.dense,
    );
    return compute(renderTask, request);
  }

  Float32List _demoAmps(int cols) {
    final a = Float32List(cols);
    for (var i = 0; i < cols; i++) {
      a[i] = (math.sin(i / cols * 9)).abs() * 0.8;
    }
    return a;
  }

  Future<void> _renderPreview() async {
    final src = source;
    if (src == null) return;
    final gen = ++_generation;
    busy = true;
    error = null;
    notifyListeners();
    try {
      final p = params.copyWith(
        width: math.min(params.width, 1280),
        compare: sliderMode ? 'none' : params.compare,
      );
      final out = await _render(p, src, wantText: false);
      if (gen != _generation) return; // a newer render superseded this one
      final img = await rgbaToImage(out.rgba, out.width, out.height);
      if (gen != _generation) {
        img.dispose();
        return;
      }
      preview?.dispose();
      preview = img;
    } catch (e) {
      if (gen == _generation) error = _friendly(e);
    } finally {
      if (gen == _generation) {
        busy = false;
        notifyListeners();
      }
    }
  }

  String _friendly(Object e) {
    if (e is ArgumentError) return e.message.toString();
    if (e is FormatException) return e.message;
    return e.toString();
  }

  /// Full-resolution PNG at the chosen output width (includes before/after if selected).
  Future<Uint8List> exportPng() async {
    final src = source;
    if (src == null) throw StateError('Open an image first.');
    final out = await _render(params, src, wantText: false);
    final img = await rgbaToImage(out.rgba, out.width, out.height);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    if (data == null) throw StateError('Could not encode the PNG.');
    return data.buffer.asUint8List();
  }

  Future<String> exportText() async {
    final src = source;
    if (src == null) throw StateError('Open an image first.');
    final out = await _render(params.copyWith(compare: 'none'), src, wantText: true);
    return out.text ?? '';
  }

  String exportBaseName() {
    final n = source?.name ?? 'ascii';
    final dot = n.lastIndexOf('.');
    return '${dot > 0 ? n.substring(0, dot) : n}_ascii';
  }

  @override
  void dispose() {
    _debounce?.cancel();
    preview?.dispose();
    source?.image.dispose();
    super.dispose();
  }
}
