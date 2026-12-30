import 'ffmpeg_types.dart';

/// Web build: video needs ffmpeg, which is only bundled with the Android and desktop apps.
class FfmpegService {
  static const bool available = false;

  static Future<FfmpegResult> run(List<String> args) async =>
      throw UnsupportedError('Video is not available in the web version.');

  static Future<double?> probeDuration(String path) async => null;

  static Future<void> cancelAll() async {}
}
