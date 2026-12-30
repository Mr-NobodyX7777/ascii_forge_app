import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'save.dart';
import 'video_pipeline.dart' show workRoot;

const int _maxBytes = 500 * 1024 * 1024;
const FlutterSecureStorage _secure = FlutterSecureStorage();

const String unreachableText = 'Cannot reach the download server. Check that it is running and that this device '
    'is on the same Wi-Fi network as the computer.';

/// Address and API key of the user's own download server. The key lives in secure storage
/// (Keystore / Keychain / Credential Manager), the address in normal preferences.
class ServerConfig {
  final String address;
  final String key;
  const ServerConfig(this.address, this.key);

  String get base {
    var a = address.trim();
    if (!a.contains('://')) a = 'http://$a';
    while (a.endsWith('/')) {
      a = a.substring(0, a.length - 1);
    }
    return '$a/api/v1';
  }

  Map<String, String> get headers => {'Authorization': 'Bearer ${key.trim()}'};

  static Future<ServerConfig?> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final addr = prefs.getString('server_address');
      final key = await _secure.read(key: 'server_key');
      if (addr == null || addr.trim().isEmpty || key == null || key.trim().isEmpty) return null;
      return ServerConfig(addr, key);
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(ServerConfig c) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('server_address', c.address.trim());
    await _secure.write(key: 'server_key', value: c.key.trim());
  }

  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('server_address');
    await _secure.delete(key: 'server_key');
  }
}

String _detail(http.Response r) {
  try {
    final d = jsonDecode(r.body);
    if (d is Map && d['detail'] != null) return _clean(d['detail'].toString());
  } catch (_) {}
  return 'The server answered with error ${r.statusCode}.';
}

bool _isNetworkError(Object e) =>
    e is SocketException || e is http.ClientException || e is TimeoutException || e is HandshakeException;

/// Checks the address (no key needed) and then the key. Never throws.
Future<({bool ok, String message})> testServer(ServerConfig cfg) async {
  if (cfg.address.trim().isEmpty || cfg.key.trim().isEmpty) {
    return (ok: false, message: 'Enter both the server address and the API key.');
  }
  try {
    final h = await http.get(Uri.parse('${cfg.base}/health')).timeout(const Duration(seconds: 6));
    if (h.statusCode != 200) return (ok: false, message: 'That address answered, but it is not the download server.');
    final s = await http.get(Uri.parse('${cfg.base}/settings'), headers: cfg.headers).timeout(const Duration(seconds: 6));
    if (s.statusCode == 401) return (ok: false, message: 'Server found, but the API key is wrong.');
    if (s.statusCode != 200) return (ok: false, message: _detail(s));
    final j = jsonDecode(s.body) as Map<String, dynamic>;
    final ff = j['ffmpeg_available'] == true ? '' : ' (FFmpeg missing on the server: audio/merging may fail)';
    return (ok: true, message: 'Connected. yt-dlp ${j['yt_dlp_version'] ?? '?'}$ff');
  } on FormatException {
    return (ok: false, message: 'That address is not valid.');
  } catch (e) {
    return (ok: false, message: _isNetworkError(e) ? unreachableText : 'Could not connect: $e');
  }
}

/// Asks the server to download [link] (YouTube and other sites), waits for it, then streams the
/// finished file into the app's temp folder. The job is deleted from the server afterwards.
String _clean(String t) {
  // yt-dlp colours its errors with ANSI codes, which show up as boxes in the app.
  var out = t.replaceAll(RegExp(r'\x1B\[[0-9;]*[A-Za-z]'), '').replaceAll(RegExp(r'\[[0-9;]*m'), '');
  out = out.replaceFirst(RegExp(r'^\s*ERROR:\s*'), '').trim();
  return out;
}

/// Qualities to try, in order, when the first one fails (a site often blocks one stream but not another).
List<String> _qualityChain(String q) {
  const ladder = ['1080p', '720p', '480p', '360p'];
  final chain = <String>[q];
  if (q == 'best') {
    chain.addAll(['720p', '480p', '360p']);
  } else {
    final i = ladder.indexOf(q);
    chain.addAll(i < 0 ? ['720p', '480p', '360p'] : ladder.sublist(i + 1));
    chain.add('best');
  }
  return chain;
}

bool _worthRetrying(FormatException e) {
  final m = e.message.toLowerCase();
  return m.contains('403') ||
      m.contains('forbidden') ||
      m.contains('format is not available') ||
      m.contains('unable to download');
}

Future<({PickedPath file, Directory dir})> fetchViaServer(
  ServerConfig cfg,
  String input, {
  String quality = '720p',
  required void Function(String stage, double? fraction) onStage,
  required bool Function() isCancelled,
}) async {
  final chain = _qualityChain(quality);
  FormatException? last;
  for (var i = 0; i < chain.length; i++) {
    if (i > 0) onStage('That did not work, retrying at ${chain[i]}...', null);
    try {
      return await _fetchViaServerOnce(cfg, input, quality: chain[i], onStage: onStage, isCancelled: isCancelled);
    } on FormatException catch (e) {
      last = e;
      if (isCancelled() || !_worthRetrying(e)) rethrow;
    }
  }
  throw last ?? const FormatException('The server could not download that link.');
}

Future<({PickedPath file, Directory dir})> _fetchViaServerOnce(
  ServerConfig cfg,
  String input, {
  required String quality,
  required void Function(String stage, double? fraction) onStage,
  required bool Function() isCancelled,
}) async {
  var text = input.trim();
  if (text.isEmpty) throw const FormatException('Paste a link first.');
  if (!text.contains('://')) text = 'https://$text';
  final uri = Uri.tryParse(text);
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) {
    throw const FormatException('That does not look like a web link.');
  }

  final root = await workRoot();
  final dir = await root.createTemp('dl_');
  final client = http.Client();
  String? jobId;
  var keepJob = false;
  try {
    onStage('Asking the server...', null);
    final start = await client
        .post(
          Uri.parse('${cfg.base}/download'),
          headers: {...cfg.headers, 'Content-Type': 'application/json'},
          body: jsonEncode({'url': text, 'media_type': 'video', 'quality': quality}),
        )
        .timeout(const Duration(seconds: 30));
    if (start.statusCode == 401) throw const FormatException('The server rejected the API key. Check it in Server settings.');
    if (start.statusCode != 202 && start.statusCode != 200) throw FormatException(_detail(start));
    jobId = (jsonDecode(start.body) as Map<String, dynamic>)['id'] as String;

    final began = DateTime.now();
    Map<String, dynamic> job;
    while (true) {
      if (isCancelled()) throw const FormatException('Download cancelled.');
      final r = await client
          .get(Uri.parse('${cfg.base}/downloads/$jobId'), headers: cfg.headers)
          .timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) throw FormatException(_detail(r));
      job = jsonDecode(r.body) as Map<String, dynamic>;
      final status = job['status']?.toString() ?? '';
      final progress = (job['progress'] as num?)?.toDouble() ?? 0;
      if (status == 'completed') break;
      if (status == 'failed') {
        throw FormatException(_clean(job['error']?.toString() ?? 'The server could not download that link.'));
      }
      if (status == 'cancelled' || status == 'cancelling') throw const FormatException('Cancelled on the server.');
      if (status == 'queued') {
        onStage('Waiting in the server queue...', null);
      } else if (status == 'processing') {
        onStage('Server is processing the video...', null);
      } else {
        final speed = job['speed'] == null ? '' : '  ${job['speed']}';
        final eta = job['eta'] == null ? '' : '  ETA ${job['eta']}';
        onStage('Server is downloading ${progress.toStringAsFixed(0)}%$speed$eta', progress > 0 ? progress / 100 : null);
      }
      if (DateTime.now().difference(began) > const Duration(minutes: 30)) {
        throw const FormatException('The server took longer than 30 minutes.');
      }
      await Future.delayed(const Duration(seconds: 2));
    }

    final size = (job['filesize'] as num?)?.toInt();
    final picked = await _copyJobFile(client, cfg, jobId, _safeName(job['filename']), size, dir, onStage, isCancelled);
    keepJob = true; // finished jobs stay on the server so they show up in "Server files"
    return (file: picked, dir: dir);
  } on FormatException {
    await _deleteDir(dir);
    rethrow;
  } catch (e) {
    await _deleteDir(dir);
    throw FormatException(_isNetworkError(e) ? unreachableText : 'Server download failed: $e');
  } finally {
    // Failed or cancelled jobs are removed from the server (this also stops a job that is still running).
    if (jobId != null && !keepJob) {
      try {
        await client.delete(Uri.parse('${cfg.base}/downloads/$jobId'), headers: cfg.headers).timeout(const Duration(seconds: 10));
      } catch (_) {}
    }
    client.close();
  }
}

Future<void> _deleteDir(Directory d) async {
  try {
    await d.delete(recursive: true);
  } catch (_) {}
}

String _safeName(Object? filename) {
  var name = (filename?.toString() ?? '').split(RegExp(r'[\\/]')).last;
  name = name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  if (name.isEmpty || !name.contains('.')) name = 'server_video.mp4';
  return name;
}

/// Streams a finished job's file from the server into [dir].
Future<PickedPath> _copyJobFile(
  http.Client client,
  ServerConfig cfg,
  String jobId,
  String name,
  int? size,
  Directory dir,
  void Function(String stage, double? fraction) onStage,
  bool Function() isCancelled,
) async {
  if (size != null && size > _maxBytes) throw const FormatException('That video is larger than 500 MB.');
  onStage('Copying the video from the server...', null);
  final res = await client
      .send(http.Request('GET', Uri.parse('${cfg.base}/downloads/$jobId/file'))..headers.addAll(cfg.headers))
      .timeout(const Duration(seconds: 30));
  if (res.statusCode == 404) {
    throw const FormatException('That file is no longer on the server.');
  }
  if (res.statusCode != 200) {
    throw FormatException('Could not fetch the finished file (error ${res.statusCode}).');
  }
  final total = res.contentLength ?? size;
  final file = File('${dir.path}/$name');
  final sink = file.openWrite();
  var got = 0;
  try {
    await for (final chunk in res.stream.timeout(const Duration(seconds: 30))) {
      if (isCancelled()) throw const FormatException('Download cancelled.');
      got += chunk.length;
      if (got > _maxBytes) throw const FormatException('That video is larger than 500 MB.');
      sink.add(chunk);
      onStage('Copying the video from the server...', total == null || total == 0 ? null : got / total);
    }
  } finally {
    await sink.close();
  }
  if (got == 0) throw const FormatException('The downloaded file was empty.');
  return PickedPath(file.path, name);
}

/// A finished download kept on the server.
class ServerJob {
  final String id;
  final String? title;
  final String? filename;
  final String? url;
  final int? filesize;
  final DateTime? created;
  const ServerJob(this.id, this.title, this.filename, this.url, this.filesize, this.created);

  String get ext {
    final n = filename ?? '';
    final dot = n.lastIndexOf('.');
    return dot < 0 ? '' : n.substring(dot + 1).toLowerCase();
  }

  bool get isAudio => const ['mp3', 'm4a', 'wav', 'flac', 'opus', 'ogg', 'aac'].contains(ext);

  String get label => (title != null && title!.trim().isNotEmpty) ? title! : (filename ?? id);

  factory ServerJob.fromJson(Map<String, dynamic> j) => ServerJob(
        j['id'].toString(),
        j['title']?.toString(),
        j['filename']?.toString(),
        j['url']?.toString(),
        (j['filesize'] as num?)?.toInt(),
        DateTime.tryParse(j['created_at']?.toString() ?? '')?.toLocal(),
      );
}

/// Finished downloads on the server, newest first.
Future<List<ServerJob>> listServerJobs(ServerConfig cfg) async {
  try {
    final r = await http.get(Uri.parse('${cfg.base}/downloads'), headers: cfg.headers).timeout(const Duration(seconds: 15));
    if (r.statusCode == 401) throw const FormatException('The server rejected the API key. Check it in Server settings.');
    if (r.statusCode != 200) throw FormatException(_detail(r));
    final list = jsonDecode(r.body) as List<dynamic>;
    return [
      for (final j in list)
        if ((j as Map<String, dynamic>)['status'] == 'completed') ServerJob.fromJson(j),
    ];
  } on FormatException {
    rethrow;
  } catch (e) {
    throw FormatException(_isNetworkError(e) ? unreachableText : 'Could not load the list: $e');
  }
}

Future<void> deleteServerJob(ServerConfig cfg, String id) async {
  try {
    final r = await http.delete(Uri.parse('${cfg.base}/downloads/$id'), headers: cfg.headers).timeout(const Duration(seconds: 20));
    if (r.statusCode != 200 && r.statusCode != 404) throw FormatException(_detail(r));
  } on FormatException {
    rethrow;
  } catch (e) {
    throw FormatException(_isNetworkError(e) ? unreachableText : 'Could not delete: $e');
  }
}

/// Copies an already finished server file into the app (the job stays on the server).
Future<({PickedPath file, Directory dir})> fetchServerFile(
  ServerConfig cfg,
  ServerJob job, {
  required void Function(String stage, double? fraction) onStage,
  required bool Function() isCancelled,
}) async {
  final root = await workRoot();
  final dir = await root.createTemp('dl_');
  final client = http.Client();
  try {
    final picked = await _copyJobFile(client, cfg, job.id, _safeName(job.filename), job.filesize, dir, onStage, isCancelled);
    return (file: picked, dir: dir);
  } on FormatException {
    await _deleteDir(dir);
    rethrow;
  } catch (e) {
    await _deleteDir(dir);
    throw FormatException(_isNetworkError(e) ? unreachableText : 'Could not copy the file: $e');
  } finally {
    client.close();
  }
}
