import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../engine/audio.dart';
import '../engine/glyphs.dart';
import '../engine/params.dart';
import '../engine/render.dart';
import '../state/studio_controller.dart' show rgbaToImage;
import 'ffmpeg_service.dart';
import 'frame_decode.dart';

class VideoSettings {
  final bool mp4;
  final bool gif;
  final bool waveform;
  final int fps;
  final int waveRows;
  final int gifFps;
  final int gifWidth;
  final double? maxSeconds;

  const VideoSettings({
    required this.mp4,
    required this.gif,
    required this.waveform,
    required this.fps,
    required this.waveRows,
    required this.gifFps,
    required this.gifWidth,
    required this.maxSeconds,
  });
}

class ResultFile {
  final String path;
  final String name;
  final String label;
  final String extension;
  final int size;
  const ResultFile(this.path, this.name, this.label, this.extension, this.size);
}

class JobOutput {
  final List<ResultFile> files;
  final Directory workDir;
  const JobOutput(this.files, this.workDir);
}

class CancelledException implements Exception {
  const CancelledException();
}

// ---------------------------------------------------------------- temp files

Future<Directory> workRoot() async {
  final tmp = await getTemporaryDirectory();
  final dir = Directory('${tmp.path}/forge_work');
  if (!await dir.exists()) await dir.create(recursive: true);
  return dir;
}

/// Deletes leftovers of earlier runs (crashes, forgotten results). Called at app start.
Future<void> cleanOldWork({Duration maxAge = const Duration(hours: 24)}) async {
  try {
    final root = await workRoot();
    await for (final entry in root.list()) {
      final stat = await entry.stat();
      if (DateTime.now().difference(stat.modified) > maxAge) {
        await entry.delete(recursive: true);
      }
    }
  } catch (_) {
    // best effort only
  }
}

// ------------------------------------------------------------------- helpers

/// One still frame from the video (JPEG bytes), used for the live preview.
Future<Uint8List> extractPreviewFrame(String videoPath, {double at = 0.5}) async {
  final root = await workRoot();
  final out = File('${root.path}/preview_${DateTime.now().microsecondsSinceEpoch}.jpg');
  for (final t in [at, 0.0]) {
    final r = await FfmpegService.run([
      '-y', '-ss', t.toStringAsFixed(2), '-i', videoPath,
      '-frames:v', '1', '-vf', "scale='min(1600,iw)':-2", '-q:v', '2', out.path,
    ]);
    if (r.ok && await out.exists() && await out.length() > 0) {
      final bytes = await out.readAsBytes();
      await out.delete();
      return bytes;
    }
  }
  throw const FormatException('Could not read a picture from that video.');
}

String _pad(int n) => n.toString().padLeft(6, '0');

// ----------------------------------------------------------------- the job

/// Video -> frames -> ASCII frames -> MP4 and/or GIF. Frames go through files on disk,
/// which works the same with the bundled ffmpeg on every platform.
Future<JobOutput> runVideoJob({
  required String videoPath,
  required ForgeParams params,
  required VideoSettings settings,
  required int srcW,
  required int srcH,
  required void Function(String stage, double? fraction) onProgress,
  required bool Function() isCancelled,
}) async {
  final s = settings;
  final root = await workRoot();
  final work = Directory('${root.path}/job_${DateTime.now().millisecondsSinceEpoch}');
  await work.create(recursive: true);
  final resultDir = Directory('${work.path}/result');
  await resultDir.create();

  void checkCancel() {
    if (isCancelled()) throw const CancelledException();
  }

  void requireOk(FfmpegResult r, String what) {
    if (r.cancelled || isCancelled()) throw const CancelledException();
    if (!r.ok) throw FormatException('$what failed.\n${r.log}');
  }

  try {
    final wf = s.waveform ? s.waveRows : 0;
    final layout = computeLayout(
      columns: params.columns,
      width: params.width,
      srcW: srcW,
      srcH: srcH,
      compare: params.compare,
      wfRows: wf,
    );
    final glyphs = await buildGlyphs(
      charset: params.charset,
      cw: layout.cw,
      ch: layout.ch,
      scale: params.glyphScale,
      bold: params.bold,
      sort: params.sortChars,
    );
    final limit = s.maxSeconds == null ? <String>[] : ['-t', s.maxSeconds.toString()];

    // 1. audio envelope for the waveform strip
    AudioEnvelope? env;
    if (wf > 0) {
      onProgress('Reading the audio...', null);
      final raw = File('${work.path}/audio.raw');
      final r = await FfmpegService.run([
        '-y', '-i', videoPath, ...limit, '-vn', '-ac', '1', '-ar', '8000', '-f', 's16le', raw.path,
      ]);
      if (r.cancelled) throw const CancelledException();
      if (r.ok && await raw.exists() && await raw.length() > 1000) {
        env = AudioEnvelope.fromPcm16(await raw.readAsBytes(), 8000);
      }
    }
    checkCancel();

    // 2. pull the frames out, already scaled to the output size
    onProgress('Reading the video frames...', null);
    final extract = await FfmpegService.run([
      '-y', '-i', videoPath, ...limit,
      '-vf', 'fps=${s.fps},scale=${layout.outW}:${layout.asciiH}:flags=area',
      '-q:v', '3', '${work.path}/in_%06d.jpg',
    ]);
    requireOk(extract, 'Reading the video');
    final frames = work
        .listSync()
        .whereType<File>()
        .where((f) => f.uri.pathSegments.last.startsWith('in_'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    if (frames.isEmpty) throw const FormatException('No frames could be read from that video.');

    // 3. turn every frame into ASCII
    final total = frames.length;
    for (var i = 0; i < total; i++) {
      checkCancel();
      final decoded = await decodeRgbFrame(await frames[i].readAsBytes());
      final out = await compute(
        renderTask,
        RenderRequest(
          srcRgb: decoded.rgb,
          srcW: decoded.width,
          srcH: decoded.height,
          masks: glyphs.masks,
          chars: glyphs.chars,
          cw: layout.cw,
          ch: layout.ch,
          cols: layout.cols,
          rows: layout.rows,
          outW: layout.outW,
          outH: layout.outH,
          colorMode: params.colorMode,
          compare: params.compare,
          fg: params.fg,
          bg: params.bg,
          palette: params.palette,
          brightness: params.brightness,
          contrast: params.contrast,
          saturation: params.saturation,
          randomChars: params.randomChars,
          invert: params.invert,
          wantText: false,
          wfRows: wf,
          amps: env?.ampsAt(i / s.fps, layout.cols),
          denseIdx: glyphs.dense,
          frameNo: i,
        ),
      );
      final image = await rgbaToImage(out.rgba, out.width, out.height);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (png == null) throw const FormatException('Could not encode a frame.');
      await File('${work.path}/out_${_pad(i + 1)}.png').writeAsBytes(png.buffer.asUint8List());
      await frames[i].delete();
      onProgress('Printing frame ${i + 1} of $total', 0.05 + 0.80 * (i + 1) / total);
    }

    // 4. encode
    final pattern = '${work.path}/out_%06d.png';
    final files = <ResultFile>[];

    if (s.mp4) {
      onProgress('Encoding the MP4 (with the original audio)...', 0.88);
      final outPath = '${resultDir.path}/ascii.mp4';
      final r = await FfmpegService.run([
        '-y', '-framerate', '${s.fps}', '-i', pattern, '-i', videoPath,
        '-map', '0:v:0', '-map', '1:a:0?',
        '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '20', '-pix_fmt', 'yuv420p',
        '-c:a', 'aac', '-b:a', '160k', '-shortest', '-movflags', '+faststart', outPath,
      ]);
      requireOk(r, 'Encoding the MP4');
      final f = File(outPath);
      files.add(ResultFile(outPath, 'ascii.mp4', 'Video (MP4)', 'mp4', await f.length()));
    }

    if (s.gif) {
      onProgress('Building the GIF...', 0.95);
      final outPath = '${resultDir.path}/ascii.gif';
      final gifFps = s.gifFps < s.fps ? s.gifFps : s.fps;
      final r = await FfmpegService.run([
        '-y', '-framerate', '${s.fps}', '-i', pattern,
        '-vf',
        "fps=$gifFps,scale='min(${s.gifWidth},iw)':-1:flags=lanczos,split[a][b];"
            '[a]palettegen=stats_mode=diff[p];[b][p]paletteuse',
        '-loop', '0', outPath,
      ]);
      requireOk(r, 'Building the GIF');
      final f = File(outPath);
      files.add(ResultFile(outPath, 'ascii.gif', 'Animated GIF', 'gif', await f.length()));
    }

    // the rendered frames are no longer needed
    for (final f in work.listSync().whereType<File>()) {
      if (f.uri.pathSegments.last.startsWith('out_')) await f.delete();
    }
    onProgress('Done.', 1.0);
    return JobOutput(files, work);
  } catch (_) {
    try {
      await work.delete(recursive: true);
    } catch (_) {}
    rethrow;
  }
}
