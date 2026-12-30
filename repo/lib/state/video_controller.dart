import 'dart:io';

import 'package:flutter/foundation.dart';

import '../services/ffmpeg_service.dart';
import '../services/fetch_video.dart';
import '../services/save.dart';
import '../services/server_client.dart';
import '../services/video_pipeline.dart';
import 'studio_controller.dart';

/// Settings and progress of the GIF / Video studios. The look (characters, colours...) lives in
/// [StudioController] and is shared, so the live preview and the video always match.
class VideoController extends ChangeNotifier {
  final StudioController studio;
  VideoController(this.studio);

  String? videoPath;
  String? videoName;
  double? duration;
  double previewAt = 0; // seconds: which moment the ASCII preview shows
  bool _scrubbing = false;
  double? _pendingAt;

  bool mp4 = true;
  bool gif = false;
  bool waveform = false;
  int fps = 24;
  int waveRows = 6;
  int gifFps = 12;
  int gifWidth = 480;
  String maxSecondsText = '10';

  bool running = false;
  String stage = '';
  double? fraction;
  String? error;
  List<ResultFile> results = const [];

  bool _cancel = false;
  Directory? _workDir;
  Directory? _dlDir; // folder of a video downloaded from a link

  /// 'gif' or 'video' - only decides which output is ticked by default.
  void setMode(String mode) {
    if (mode == 'gif') {
      gif = true;
      mp4 = false;
    } else {
      mp4 = true;
      gif = false;
    }
    notifyListeners();
  }

  void change(void Function() edit) {
    edit();
    studio.setWaveformRows(waveform ? waveRows : 0);
    notifyListeners();
  }

  double? get maxSeconds {
    final v = double.tryParse(maxSecondsText.trim().replaceAll(',', '.'));
    return (v == null || v <= 0) ? null : v;
  }

  Future<void> pickVideo() async {
    try {
      final picked = await pickVideoPath();
      if (picked == null) return;
      await _load(picked, null);
    } catch (e) {
      error = e is FormatException ? e.message : 'Could not open the video: $e';
      notifyListeners();
    }
  }

  /// Downloads a video from a direct link (.mp4, .webm ...) and opens it.
  Future<void> openLink(String link, {String quality = 'best'}) async {
    running = true;
    _cancel = false;
    error = null;
    stage = 'Downloading...';
    fraction = null;
    notifyListeners();
    try {
      final server = await ServerConfig.load();
      final got = (server != null && !looksLikeVideoFile(link))
          ? await fetchViaServer(
              server,
              link,
              quality: quality,
              onStage: (s, f) {
                stage = s;
                fraction = f;
                notifyListeners();
              },
              isCancelled: () => _cancel,
            )
          : await fetchVideo(
              link,
              onProgress: (f) {
                fraction = f;
                notifyListeners();
              },
              isCancelled: () => _cancel,
            );
      running = false;
      stage = '';
      await _load(got.file, got.dir);
    } on FormatException catch (e) {
      error = e.message;
    } catch (e) {
      error = 'Could not open the video: $e';
    }
    running = false;
    if (error != null) stage = '';
    fraction = null;
    notifyListeners();
  }

  /// Opens a file that is already on the server (from the "Server files" list).
  Future<void> openServerJob(ServerJob job) async {
    running = true;
    _cancel = false;
    error = null;
    stage = 'Contacting the server...';
    fraction = null;
    notifyListeners();
    try {
      final server = await ServerConfig.load();
      if (server == null) throw const FormatException('Set up the download server first (Server button).');
      final got = await fetchServerFile(
        server,
        job,
        onStage: (s, f) {
          stage = s;
          fraction = f;
          notifyListeners();
        },
        isCancelled: () => _cancel,
      );
      running = false;
      stage = '';
      await _load(got.file, got.dir);
    } on FormatException catch (e) {
      error = e.message;
    } catch (e) {
      error = 'Could not open the video: $e';
    }
    running = false;
    if (error != null) stage = '';
    fraction = null;
    notifyListeners();
  }

  Future<void> _load(PickedPath picked, Directory? downloadDir) async {
    try {
      error = null;
      await _dropResults();
      await _dropDownload();
      _dlDir = downloadDir;
      videoPath = picked.path;
      videoName = picked.name;
      duration = null;
      stage = '';
      notifyListeners();

      duration = await FfmpegService.probeDuration(picked.path);
      final at = (duration == null ? 0.5 : (duration! * 0.2).clamp(0.0, 3.0)).toDouble();
      previewAt = at;
      final frame = await extractPreviewFrame(picked.path, at: at);
      await studio.setSource(frame, 'video frame');
      studio.setWaveformRows(waveform ? waveRows : 0);
    } catch (e) {
      error = e is FormatException ? e.message : 'Could not open the video: $e';
    }
    notifyListeners();
  }

  void setPreviewAt(double t) {
    previewAt = t;
    notifyListeners();
  }

  /// Shows the ASCII preview of another moment of the video (called when the slider is released).
  Future<void> previewAtTime(double t) async {
    _pendingAt = t;
    if (_scrubbing) return;
    _scrubbing = true;
    notifyListeners();
    while (_pendingAt != null && videoPath != null) {
      var at = _pendingAt!;
      _pendingAt = null;
      final d = duration;
      if (d != null && at > d - 0.1) at = (d - 0.1).clamp(0.0, d).toDouble();
      try {
        final frame = await extractPreviewFrame(videoPath!, at: at);
        await studio.setSource(frame, 'video frame');
        studio.setWaveformRows(waveform ? waveRows : 0);
        error = null;
      } catch (e) {
        error = 'Could not read that moment of the video: $e';
      }
    }
    _scrubbing = false;
    notifyListeners();
  }

  Future<void> _dropDownload() async {
    final dir = _dlDir;
    _dlDir = null;
    if (dir != null) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
  }

  Future<void> start() async {
    final path = videoPath;
    final src = studio.source;
    if (path == null || src == null) {
      error = 'Open a video first.';
      notifyListeners();
      return;
    }
    if (!mp4 && !gif) {
      error = 'Tick at least one output (MP4 or GIF).';
      notifyListeners();
      return;
    }
    await _dropResults();
    running = true;
    _cancel = false;
    error = null;
    stage = 'Starting...';
    fraction = null;
    notifyListeners();
    try {
      final out = await runVideoJob(
        videoPath: path,
        params: studio.params,
        settings: VideoSettings(
          mp4: mp4,
          gif: gif,
          waveform: waveform,
          fps: fps,
          waveRows: waveRows,
          gifFps: gifFps,
          gifWidth: gifWidth,
          maxSeconds: maxSeconds,
        ),
        srcW: src.width,
        srcH: src.height,
        onProgress: (s, f) {
          stage = s;
          fraction = f;
          notifyListeners();
        },
        isCancelled: () => _cancel,
      );
      results = out.files;
      _workDir = out.workDir;
      stage = 'Done.';
    } on CancelledException {
      stage = 'Cancelled.';
    } on FormatException catch (e) {
      error = e.message;
    } on ArgumentError catch (e) {
      error = e.message.toString();
    } catch (e) {
      error = 'Something went wrong: $e';
    }
    running = false;
    notifyListeners();
  }

  void cancel() {
    _cancel = true;
    FfmpegService.cancelAll();
  }

  Future<bool> save(ResultFile f) =>
      saveFileFromPath(path: f.path, fileName: _baseName() + '.' + f.extension, extension: f.extension);

  String _baseName() {
    final n = videoName ?? 'video';
    final dot = n.lastIndexOf('.');
    return '${dot > 0 ? n.substring(0, dot) : n}_ascii';
  }

  Future<void> _dropResults() async {
    results = const [];
    final dir = _workDir;
    _workDir = null;
    if (dir != null) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _cancel = true;
    for (final dir in [_workDir, _dlDir]) {
      if (dir != null) {
        dir.delete(recursive: true).catchError((_) => dir);
      }
    }
    super.dispose();
  }
}
