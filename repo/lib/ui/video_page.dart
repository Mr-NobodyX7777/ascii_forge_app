import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../engine/presets.dart';
import '../services/save.dart';
import '../services/server_client.dart';
import '../state/projects_store.dart';
import '../state/studio_controller.dart';
import '../state/video_controller.dart';
import 'studio_page.dart';
import 'widgets.dart';

/// Video Studio and GIF Studio share this page; [mode] only decides which output is ticked first.
class VideoPage extends StatefulWidget {
  final StudioController studio;
  final VideoController video;
  final String mode; // 'gif' or 'video'
  final ProjectsStore projects;
  const VideoPage({
    super.key,
    required this.studio,
    required this.video,
    required this.mode,
    required this.projects,
  });

  @override
  State<VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<VideoPage> {
  late final TextEditingController _maxCtl;
  late final TextEditingController _gifWCtl;

  @override
  void initState() {
    super.initState();
    _maxCtl = TextEditingController(text: widget.video.maxSecondsText);
    _gifWCtl = TextEditingController(text: widget.video.gifWidth.toString());
    widget.video.setMode(widget.mode);
    widget.video.change(() {});
  }

  @override
  void dispose() {
    _maxCtl.dispose();
    _gifWCtl.dispose();
    // The Image tab must never show the waveform strip.
    widget.studio.setWaveformRows(0);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.studio, widget.video]),
      builder: (context, _) {
        final wide = MediaQuery.sizeOf(context).width >= 900;
        final preview = _PreviewCard(
          studio: widget.studio,
          video: widget.video,
          mode: widget.mode,
          projects: widget.projects,
        );
        final controls = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _settings(context),
            StudioControls(controller: widget.studio),
          ],
        );
        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 360, child: ListView(padding: const EdgeInsets.all(12), children: [controls])),
              Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(0, 12, 12, 12), children: [preview])),
            ],
          );
        }
        return ListView(padding: const EdgeInsets.all(12), children: [preview, const SizedBox(height: 10), controls]);
      },
    );
  }

  Widget _settings(BuildContext context) {
    final v = widget.video;
    final locked = v.running;
    return Panel(
      title: 'Video export',
      children: [
        Wrap(
          spacing: 16,
          children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              Checkbox(value: v.mp4, onChanged: locked ? null : (b) => v.change(() => v.mp4 = b ?? false)),
              const Text('MP4 (with audio)'),
            ]),
            Row(mainAxisSize: MainAxisSize.min, children: [
              Checkbox(value: v.gif, onChanged: locked ? null : (b) => v.change(() => v.gif = b ?? false)),
              const Text('GIF'),
            ]),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<int>(
                isExpanded: true,
                value: v.fps,
                decoration: const InputDecoration(labelText: 'Frame rate'),
                items: [for (final f in const [10, 15, 24, 30]) DropdownMenuItem(value: f, child: Text('$f fps'))],
                onChanged: locked ? null : (f) => v.change(() => v.fps = f ?? 24),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _maxCtl,
                enabled: !locked,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Max length (s)', helperText: 'empty = whole video'),
                onChanged: (t) => v.change(() => v.maxSecondsText = t),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Audio waveform under the picture'),
          value: v.waveform,
          onChanged: locked ? null : (b) => v.change(() => v.waveform = b),
        ),
        if (v.waveform)
          SliderRow(
            label: 'Waveform rows',
            value: v.waveRows.toDouble(),
            min: 2,
            max: 16,
            divisions: 14,
            display: '${v.waveRows}',
            onChanged: locked ? (_) {} : (x) => v.change(() => v.waveRows = x.round()),
          ),
        if (v.gif) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<int>(
                  isExpanded: true,
                  value: v.gifFps,
                  decoration: const InputDecoration(labelText: 'GIF frame rate'),
                  items: [for (final f in const [6, 8, 10, 12, 15]) DropdownMenuItem(value: f, child: Text('$f fps'))],
                  onChanged: locked ? null : (f) => v.change(() => v.gifFps = f ?? 12),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _gifWCtl,
                  enabled: !locked,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'GIF max width (px)'),
                  onChanged: (t) {
                    final n = int.tryParse(t.trim());
                    if (n != null && n >= 64 && n <= 2000) v.change(() => v.gifWidth = n);
                  },
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _PreviewCard extends StatelessWidget {
  final StudioController studio;
  final VideoController video;
  final String mode;
  final ProjectsStore projects;
  const _PreviewCard({required this.studio, required this.video, required this.mode, required this.projects});

  Future<void> _saveProject(BuildContext context) async {
    final t = TextEditingController(text: 'Video - ${styleById(studio.params.style).label}');
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Save as project'),
        content: TextField(controller: t, autofocus: true, decoration: const InputDecoration(labelText: 'Name')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, t.text.trim()), child: const Text('Save')),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    await projects.add(name, studio.params);
    if (context.mounted) showMessage(context, 'Saved project "$name" (look settings only).');
  }

  // In-app playback is available where the video_player plugin has an implementation.
  static bool get _canPlay => !kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isMacOS);

  static String _clock(double sec) {
    final t = sec.round();
    return '${t ~/ 60}:${(t % 60).toString().padLeft(2, '0')}';
  }

  String _size(int bytes) {
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _openLink(BuildContext context) async {
    final t = TextEditingController(); // not disposed on purpose: the dialog is still animating out
    var quality = 'best';
    final server = await ServerConfig.load();
    if (!context.mounted) return;
    final res = await showDialog<({String link, String quality})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Open video from a link'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: t,
                autofocus: true,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(labelText: 'Video link (https://...)'),
                onSubmitted: (x) => Navigator.pop(ctx, (link: x.trim(), quality: quality)),
              ),
              const SizedBox(height: 8),
              if (server != null) ...[
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  value: quality,
                  decoration: const InputDecoration(labelText: 'Server download quality'),
                  items: [for (final q in const ['best', '360p', '480p', '720p', '1080p']) DropdownMenuItem(value: q, child: Text(q))],
                  onChanged: (q) => setS(() => quality = q ?? quality),
                ),
                const SizedBox(height: 8),
              ],
              Text(
                server != null
                    ? 'YouTube and other site links go through your download server. Direct .mp4 / .webm links are fetched directly. Max 500 MB.'
                    : 'Direct links to a video file (.mp4, .webm, .mov) only. For YouTube and other sites, set up your download server (Server button).',
                style: const TextStyle(color: kMuted, fontSize: 12),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, (link: t.text.trim(), quality: quality)),
              child: const Text('Download'),
            ),
          ],
        ),
      ),
    );
    if (res == null || res.link.isEmpty) return;
    await video.openLink(res.link, quality: res.quality);
  }

  Future<void> _openLibrary(BuildContext context) async {
    final server = await ServerConfig.load();
    if (!context.mounted) return;
    if (server == null) {
      showMessage(context, 'Set up the download server first (Server button).');
      return;
    }
    final job = await Navigator.of(context).push<ServerJob>(MaterialPageRoute(builder: (_) => _LibraryPage(server: server)));
    if (job != null) await video.openServerJob(job);
  }

  Future<void> _serverSettings(BuildContext context) async {
    final cur = await ServerConfig.load();
    if (!context.mounted) return;
    final addr = TextEditingController(text: cur?.address ?? ''); // not disposed: see _openLink
    final key = TextEditingController(text: cur?.key ?? '');
    var status = '';
    var testing = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Download server'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Your own download server (the one running on your computer). Use its address on your Wi-Fi, '
                  'for example 192.168.1.20:8765, and the API key from its .env file.',
                  style: TextStyle(color: kMuted, fontSize: 12),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: addr,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(labelText: 'Server address', hintText: '192.168.1.20:8765'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: key,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'API key'),
                ),
                if (status.isNotEmpty)
                  Padding(padding: const EdgeInsets.only(top: 10), child: Text(status)),
              ],
            ),
          ),
          actions: [
            if (cur != null)
              TextButton(
                onPressed: () async {
                  await ServerConfig.clear();
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Remove'),
              ),
            TextButton(
              onPressed: testing
                  ? null
                  : () async {
                      setS(() {
                        testing = true;
                        status = 'Testing...';
                      });
                      final r = await testServer(ServerConfig(addr.text, key.text));
                      setS(() {
                        testing = false;
                        status = r.message;
                      });
                    },
              child: const Text('Test'),
            ),
            FilledButton(
              onPressed: () async {
                if (addr.text.trim().isEmpty || key.text.trim().isEmpty) {
                  setS(() => status = 'Enter both the server address and the API key.');
                  return;
                }
                await ServerConfig.save(ServerConfig(addr.text, key.text));
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final v = video;
    final hasVideo = v.videoPath != null && studio.source != null;
    final label = mode == 'gif' ? 'Make GIF' : 'Make video';
    return Card(
      color: kPanel,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6), side: const BorderSide(color: kBorder)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: v.running ? null : v.pickVideo,
                  icon: const Icon(Icons.video_file_outlined),
                  label: Text(hasVideo ? 'Change video' : 'Open video'),
                ),
                FilledButton.tonalIcon(
                  onPressed: hasVideo && !v.running ? v.start : null,
                  icon: const Icon(Icons.play_arrow),
                  label: Text(label),
                ),
                OutlinedButton.icon(
                  onPressed: () => _serverSettings(context),
                  icon: const Icon(Icons.dns_outlined),
                  label: const Text('Server'),
                ),
                OutlinedButton.icon(
                  onPressed: v.running ? null : () => _openLibrary(context),
                  icon: const Icon(Icons.video_library_outlined),
                  label: const Text('Server files'),
                ),
                OutlinedButton.icon(
                  onPressed: v.running ? null : () => _openLink(context),
                  icon: const Icon(Icons.link),
                  label: const Text('From link'),
                ),
                OutlinedButton.icon(
                  onPressed: studio.source != null ? () => _saveProject(context) : null,
                  icon: const Icon(Icons.bookmark_add_outlined),
                  label: const Text('Save project'),
                ),
                if (v.running)
                  OutlinedButton.icon(
                    onPressed: v.cancel,
                    icon: const Icon(Icons.close),
                    label: const Text('Cancel'),
                  ),
                if (hasVideo && _canPlay)
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => _PlayerPage(path: v.videoPath!, title: v.videoName ?? 'Video'),
                    )),
                    icon: const Icon(Icons.play_circle_outline),
                    label: const Text('Play original'),
                  ),
                if (hasVideo)
                  FilterChip(
                    label: const Text('Before / after slider'),
                    selected: studio.sliderMode,
                    onSelected: studio.setSliderMode,
                  ),
                if (studio.busy) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
              ],
            ),
            if (v.videoName != null) ...[
              const SizedBox(height: 8),
              Text(
                '${v.videoName}${v.duration == null ? '' : '  -  ${v.duration!.toStringAsFixed(1)} s'}'
                '   (preview shows one frame)',
                style: const TextStyle(color: kMuted, fontSize: 12),
              ),
            ],
            if (hasVideo && v.duration != null && v.duration! > 0) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Text(_clock(v.previewAt), style: const TextStyle(color: kMuted, fontSize: 12)),
                  Expanded(
                    child: Slider(
                      value: v.previewAt.clamp(0.0, v.duration!).toDouble(),
                      min: 0,
                      max: v.duration!,
                      onChanged: v.running ? null : v.setPreviewAt,
                      onChangeEnd: v.running ? null : v.previewAtTime,
                    ),
                  ),
                  Text(_clock(v.duration!), style: const TextStyle(color: kMuted, fontSize: 12)),
                ],
              ),
              const Text(
                'Drag the slider to see the ASCII look at any moment of the video.',
                style: TextStyle(color: kMuted, fontSize: 11),
              ),
            ],
            const SizedBox(height: 12),
            PreviewBody(
              controller: studio,
              emptyText: 'Open a video to start.\nEverything runs on this device - nothing is uploaded.',
            ),
            if (v.running || v.stage.isNotEmpty) ...[
              const SizedBox(height: 12),
              if (v.running) LinearProgressIndicator(value: v.fraction),
              if (v.stage.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(v.stage, style: const TextStyle(color: kMuted, fontSize: 12)),
                ),
            ],
            if (v.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(v.error!, style: const TextStyle(color: Colors.redAccent)),
              ),
            for (final f in v.results) ...[
              const Divider(height: 24),
              Row(
                children: [
                  Expanded(
                    child: Text('${f.label}  -  ${_size(f.size)}', style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  FilledButton.icon(
                    onPressed: () async {
                      try {
                        final ok = await v.save(f);
                        if (context.mounted) showMessage(context, ok ? 'Done: ${f.label}.' : 'Save cancelled.');
                      } catch (e) {
                        if (context.mounted) showMessage(context, 'Could not save: $e');
                      }
                    },
                    icon: const Icon(Icons.download),
                    label: const Text('Save'),
                  ),
                ],
              ),
              if (f.extension == 'gif')
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Image.file(File(f.path), gaplessPlayback: true, errorBuilder: (_, __, ___) => const SizedBox()),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Full-screen player. It picks landscape or portrait from the video's shape, hides the system bars,
/// and puts the controls over the picture (tap to show/hide, double-tap left/right to skip 10 s).
class _PlayerPage extends StatefulWidget {
  final String? path; // a file on this device, or...
  final Uri? uri; // ...a link (played straight from the server, with its headers)
  final Map<String, String>? headers;
  final String title;
  const _PlayerPage({this.path, this.uri, this.headers, required this.title});

  @override
  State<_PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<_PlayerPage> {
  late final VideoPlayerController _c;
  bool _ready = false;
  bool _controls = true;
  bool _landscape = false;
  bool _fill = false; // false: whole picture with bars, true: zoom to cover the screen (crops the edges)
  String? _error;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _c = widget.path != null
        ? VideoPlayerController.file(File(widget.path!))
        : VideoPlayerController.networkUrl(widget.uri!, httpHeaders: widget.headers ?? const {});
    _c.addListener(() {
      if (mounted) setState(() {});
    });
    _c.initialize().then((_) {
      if (!mounted) return;
      _landscape = _c.value.aspectRatio > 1; // wide video -> landscape, tall video -> portrait
      _applyOrientation();
      setState(() => _ready = true);
      _c.play();
      _scheduleHide();
    }).catchError((Object e) {
      if (mounted) setState(() => _error = 'This device cannot play that file: $e');
    });
  }

  void _applyOrientation() {
    SystemChrome.setPreferredOrientations(_landscape
        ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
        : [DeviceOrientation.portraitUp, DeviceOrientation.portraitDown]);
  }

  @override
  void dispose() {
    _hide?.cancel();
    _c.dispose();
    SystemChrome.setPreferredOrientations(const []); // back to the system default
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  void _scheduleHide() {
    _hide?.cancel();
    if (_c.value.isPlaying) {
      _hide = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _controls = false);
      });
    }
  }

  void _toggleControls() {
    setState(() => _controls = !_controls);
    if (_controls) _scheduleHide();
  }

  void _togglePlay() {
    _c.value.isPlaying ? _c.pause() : _c.play();
    setState(() => _controls = true);
    _scheduleHide();
  }

  void _skip(int seconds) {
    final d = _c.value.duration;
    var t = _c.value.position + Duration(seconds: seconds);
    if (t < Duration.zero) t = Duration.zero;
    if (t > d) t = d;
    _c.seekTo(t);
    setState(() => _controls = true);
    _scheduleHide();
  }

  static String _clock(Duration d) {
    final s = d.inSeconds;
    final h = s ~/ 3600;
    final m = ((s % 3600) ~/ 60).toString().padLeft(h > 0 ? 2 : 1, '0');
    final sec = (s % 60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$sec' : '$m:$sec';
  }

  Widget _picture() {
    final size = _c.value.size;
    final player = VideoPlayer(_c);
    if (!_fill) {
      return Center(child: AspectRatio(aspectRatio: _c.value.aspectRatio, child: player));
    }
    return SizedBox.expand(
      child: ClipRect(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(width: size.width, height: size.height, child: player),
        ),
      ),
    );
  }

  Widget _overlay() {
    final v = _c.value;
    final total = v.duration.inMilliseconds;
    final pos = v.position.inMilliseconds.clamp(0, total <= 0 ? 1 : total).toDouble();
    return Column(
      children: [
        Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.black87, Colors.transparent]),
          ),
          child: SafeArea(
            bottom: false,
            child: Row(
              children: [
                IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.arrow_back, color: Colors.white)),
                Expanded(
                  child: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 16)),
                ),
                IconButton(
                  tooltip: _fill ? 'Fit to screen' : 'Fill screen (crops edges)',
                  onPressed: () {
                    setState(() => _fill = !_fill);
                    _scheduleHide();
                  },
                  icon: Icon(_fill ? Icons.fit_screen : Icons.aspect_ratio, color: Colors.white),
                ),
                IconButton(
                  tooltip: 'Rotate',
                  onPressed: () {
                    _landscape = !_landscape;
                    _applyOrientation();
                    setState(() {});
                    _scheduleHide();
                  },
                  icon: const Icon(Icons.screen_rotation, color: Colors.white),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(iconSize: 40, onPressed: () => _skip(-10), icon: const Icon(Icons.replay_10, color: Colors.white)),
                const SizedBox(width: 16),
                IconButton(
                  iconSize: 64,
                  onPressed: _togglePlay,
                  icon: Icon(v.isPlaying ? Icons.pause_circle_filled : Icons.play_circle_filled, color: Colors.white),
                ),
                const SizedBox(width: 16),
                IconButton(iconSize: 40, onPressed: () => _skip(10), icon: const Icon(Icons.forward_10, color: Colors.white)),
              ],
            ),
          ),
        ),
        Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Colors.black87, Colors.transparent]),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                children: [
                  Text(_clock(v.position), style: const TextStyle(color: Colors.white, fontSize: 12)),
                  Expanded(
                    child: Slider(
                      value: pos,
                      min: 0,
                      max: total <= 0 ? 1 : total.toDouble(),
                      onChanged: (x) {
                        _c.seekTo(Duration(milliseconds: x.round()));
                        _scheduleHide();
                      },
                    ),
                  ),
                  Text(_clock(v.duration), style: const TextStyle(color: Colors.white, fontSize: 12)),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (_error != null) {
      body = Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.redAccent)),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topLeft,
              child: IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.arrow_back, color: Colors.white)),
            ),
          ),
        ],
      );
    } else if (!_ready) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      body = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _toggleControls,
        onDoubleTapDown: (d) => _skip(d.localPosition.dx < MediaQuery.sizeOf(context).width / 2 ? -10 : 10),
        onDoubleTap: () {},
        child: Stack(
          fit: StackFit.expand,
          children: [
            _c.value.size.isEmpty ? const Center(child: Icon(Icons.headphones, size: 96, color: kAccent)) : _picture(),
            if (_c.value.isBuffering) const Center(child: CircularProgressIndicator()),
            AnimatedOpacity(
              opacity: _controls ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: IgnorePointer(ignoring: !_controls, child: _overlay()),
            ),
          ],
        ),
      );
    }
    return Scaffold(backgroundColor: Colors.black, body: body);
  }
}

/// Finished downloads kept on the server, as cards. Preview plays straight from the server.
class _LibraryPage extends StatefulWidget {
  final ServerConfig server;
  const _LibraryPage({required this.server});

  @override
  State<_LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<_LibraryPage> {
  List<ServerJob>? _jobs;
  String? _error;
  String? _busy;
  double? _busyFraction;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _jobs = null;
      _error = null;
    });
    try {
      final jobs = await listServerJobs(widget.server);
      if (mounted) setState(() => _jobs = jobs);
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  static String _size(int? b) {
    if (b == null) return '';
    if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(1)} KB';
    return '${(b / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  static String _date(DateTime? d) {
    if (d == null) return '';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  void _preview(ServerJob j) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => _PlayerPage(
        uri: Uri.parse('${widget.server.base}/downloads/${j.id}/file'),
        headers: widget.server.headers,
        title: j.label,
      ),
    ));
  }

  Future<void> _delete(ServerJob j) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete from the server?'),
        content: Text(j.label, maxLines: 3, overflow: TextOverflow.ellipsis),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await deleteServerJob(widget.server, j.id);
      if (mounted) setState(() => _jobs = _jobs?.where((x) => x.id != j.id).toList());
    } on FormatException catch (e) {
      if (mounted) showMessage(context, e.message);
    }
  }

  Future<void> _saveToPhone(ServerJob j) async {
    setState(() {
      _busy = 'Copying from the server...';
      _busyFraction = null;
    });
    try {
      final got = await fetchServerFile(
        widget.server,
        j,
        onStage: (s, f) {
          if (mounted) {
            setState(() {
              _busy = s;
              _busyFraction = f;
            });
          }
        },
        isCancelled: () => false,
      );
      // The copy sits in the app's temp folder, which is swept after 24 h (the share sheet may still be reading it).
      await saveFileFromPath(path: got.file.path, fileName: got.file.name, extension: j.ext.isEmpty ? 'mp4' : j.ext);
    } on FormatException catch (e) {
      if (mounted) showMessage(context, e.message);
    } catch (e) {
      if (mounted) showMessage(context, 'Could not save: $e');
    }
    if (mounted) setState(() => _busy = null);
  }

  Widget _card(ServerJob j) {
    final busy = _busy != null;
    return Card(
      color: kPanel,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: kBorder)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(j.isAudio ? Icons.headphones : Icons.movie_outlined, color: kAccent),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    j.label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(left: 36),
              child: Text(
                '${_size(j.filesize)} · On server only${j.created == null ? '' : ' · ${_date(j.created)}'}',
                style: const TextStyle(color: kMuted, fontSize: 12),
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 4,
              runSpacing: 0,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: busy ? null : () => _preview(j),
                  icon: const Icon(Icons.play_circle_outline),
                  label: const Text('Preview'),
                ),
                if (!j.isAudio)
                  TextButton.icon(
                    onPressed: busy ? null : () => Navigator.pop(context, j),
                    icon: const Icon(Icons.auto_fix_high),
                    label: const Text('Use in studio'),
                  ),
                TextButton.icon(
                  onPressed: busy ? null : () => _saveToPhone(j),
                  icon: const Icon(Icons.download),
                  label: const Text('Save to phone'),
                ),
                IconButton(
                  tooltip: 'Delete from the server',
                  onPressed: busy ? null : () => _delete(j),
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (_error != null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.redAccent)),
        ),
      );
    } else if (_jobs == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_jobs!.isEmpty) {
      body = const Center(child: Text('No finished downloads on the server yet.', style: TextStyle(color: kMuted)));
    } else {
      body = ListView(padding: const EdgeInsets.all(12), children: [for (final j in _jobs!) _card(j)]);
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Files on the server'),
        actions: [IconButton(onPressed: _busy == null ? _load : null, icon: const Icon(Icons.refresh), tooltip: 'Refresh')],
      ),
      body: Column(
        children: [
          if (_busy != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LinearProgressIndicator(value: _busyFraction),
                  const SizedBox(height: 4),
                  Text(_busy!, style: const TextStyle(color: kMuted, fontSize: 12)),
                ],
              ),
            ),
          Expanded(child: body),
        ],
      ),
    );
  }
}
