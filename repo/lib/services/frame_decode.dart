import 'dart:typed_data';
import 'dart:ui' as ui;

class RgbFrame {
  final Uint8List rgb;
  final int width, height;
  const RgbFrame(this.rgb, this.width, this.height);
}

/// Decodes a JPEG/PNG into packed RGB (used for the frames ffmpeg extracts).
Future<RgbFrame> decodeRgbFrame(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final w = image.width, h = image.height;
    image.dispose();
    if (data == null) throw const FormatException('Could not read a video frame.');
    final rgba = data.buffer.asUint8List();
    final rgb = Uint8List(w * h * 3);
    for (var i = 0, j = 0, k = 0; i < w * h; i++, j += 4, k += 3) {
      rgb[k] = rgba[j];
      rgb[k + 1] = rgba[j + 1];
      rgb[k + 2] = rgba[j + 2];
    }
    return RgbFrame(rgb, w, h);
  } finally {
    codec.dispose();
  }
}
