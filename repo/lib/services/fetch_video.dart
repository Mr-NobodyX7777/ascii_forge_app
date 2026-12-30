import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'save.dart';
import 'video_pipeline.dart' show workRoot;

const int _maxVideoBytes = 500 * 1024 * 1024;

/// True when the link itself points at a video file (so the app can fetch it without the server).
bool looksLikeVideoFile(String input) {
  var t = input.trim();
  if (!t.contains('://')) t = 'https://$t';
  final path = (Uri.tryParse(t)?.path ?? '').toLowerCase();
  return const ['.mp4', '.webm', '.mov', '.mkv', '.m4v', '.avi'].any(path.endsWith);
}

/// Downloads a video from a direct link into the app's temp folder (streamed to disk, never held in
/// memory). Throws a [FormatException] with a plain-language message. The caller owns [dir] and
/// deletes it when the video is no longer needed.
Future<({PickedPath file, Directory dir})> fetchVideo(
  String input, {
  void Function(double? fraction)? onProgress,
  bool Function()? isCancelled,
}) async {
  var text = input.trim();
  if (text.isEmpty) throw const FormatException('Paste a link first.');
  if (!text.contains('://')) text = 'https://$text';
  final uri = Uri.tryParse(text);
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) {
    throw const FormatException('That does not look like a web link.');
  }

  final host = uri.host.toLowerCase();
  final isVideoSite = host == 'youtu.be' ||
      host == 'youtube.com' ||
      host.endsWith('.youtube.com') ||
      host.endsWith('vimeo.com') ||
      host.endsWith('tiktok.com') ||
      host.endsWith('instagram.com');
  if (isVideoSite) {
    throw const FormatException(
      'Links to YouTube and similar sites need your download server. Tap "Server" to set it up, '
      'or download the video yourself and use "Open video".',
    );
  }

  final root = await workRoot();
  final dir = await root.createTemp('dl_');
  final client = http.Client();
  try {
    final req = http.Request('GET', uri)..headers['User-Agent'] = 'Mozilla/5.0 ASCII-Forge';
    final res = await client.send(req).timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) {
      throw FormatException('The website answered with error ${res.statusCode}.');
    }
    final type = (res.headers['content-type'] ?? '').toLowerCase();
    if (type.startsWith('text/html')) {
      throw const FormatException(
          'That link is a web page, not a video file. Set up your download server (Server button) to use page links, '
          'or paste a direct link to a .mp4 / .webm file.');
    }
    final total = res.contentLength;
    if (total != null && total > _maxVideoBytes) {
      throw const FormatException('That video is larger than 500 MB.');
    }

    var name = uri.pathSegments.isNotEmpty ? uri.pathSegments.last : '';
    name = name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    if (name.isEmpty || !name.contains('.')) name = 'web_video.mp4';
    final file = File('${dir.path}/$name');
    final sink = file.openWrite();
    var got = 0;
    try {
      await for (final chunk in res.stream.timeout(const Duration(seconds: 30))) {
        if (isCancelled?.call() ?? false) throw const FormatException('Download cancelled.');
        got += chunk.length;
        if (got > _maxVideoBytes) throw const FormatException('That video is larger than 500 MB.');
        sink.add(chunk);
        onProgress?.call(total == null || total == 0 ? null : got / total);
      }
    } finally {
      await sink.close();
    }
    if (got == 0) throw const FormatException('The download was empty.');
    return (file: PickedPath(file.path, name), dir: dir);
  } on FormatException {
    await _tryDelete(dir);
    rethrow;
  } on TimeoutException {
    await _tryDelete(dir);
    throw const FormatException('The download took too long.');
  } catch (e) {
    await _tryDelete(dir);
    throw FormatException('Could not download the video: $e');
  } finally {
    client.close();
  }
}

Future<void> _tryDelete(Directory d) async {
  try {
    await d.delete(recursive: true);
  } catch (_) {}
}
