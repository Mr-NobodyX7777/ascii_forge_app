import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';

import 'ffmpeg_types.dart';

/// Thin wrapper around ffmpeg_kit_flutter_new so the rest of the app never touches the plugin directly.
/// If the plugin's API changes, this is the only file to adjust.
class FfmpegService {
  static const bool available = true;

  /// Runs ffmpeg with [args] (no shell involved, so paths with spaces are fine).
  static Future<FfmpegResult> run(List<String> args) async {
    final session = await FFmpegKit.executeWithArguments(args);
    final code = await session.getReturnCode();
    final ok = ReturnCode.isSuccess(code);
    final cancelled = ReturnCode.isCancel(code);
    var log = '';
    if (!ok && !cancelled) {
      log = await session.getAllLogsAsString() ?? '';
      if (log.length > 1500) log = log.substring(log.length - 1500);
    }
    return FfmpegResult(ok, cancelled, log);
  }

  /// Length of the media in seconds, or null if it cannot be read.
  static Future<double?> probeDuration(String path) async {
    try {
      final session = await FFprobeKit.getMediaInformation(path);
      final info = session.getMediaInformation();
      final text = info?.getDuration();
      return text == null ? null : double.tryParse(text);
    } catch (_) {
      return null;
    }
  }

  static Future<void> cancelAll() => FFmpegKit.cancel();
}
