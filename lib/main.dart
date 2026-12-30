import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import 'services/ffmpeg_service.dart';
import 'services/video_pipeline.dart';
import 'state/projects_store.dart';
import 'state/studio_controller.dart';
import 'state/video_controller.dart';
import 'ui/projects_page.dart';
import 'ui/studio_page.dart';
import 'ui/video_page.dart';
import 'ui/widgets.dart';

void main() => runApp(const ForgeApp());

class ForgeApp extends StatelessWidget {
  const ForgeApp({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: kAccent,
      brightness: Brightness.dark,
    ).copyWith(primary: kAccent, onPrimary: const Color(0xFF06140B), surface: const Color(0xFF0D1710));
    return MaterialApp(
      title: 'ASCII Forge',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: const Color(0xFF0D1710),
        appBarTheme: const AppBarTheme(backgroundColor: Color(0xFF0D1710), foregroundColor: kAccent),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
          isDense: true,
        ),
      ),
      home: const HomeShell(),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final controller = StudioController();
  final projects = ProjectsStore();
  late final VideoController video = VideoController(controller);
  int index = 0;

  static const _noVideoText =
      'Video and GIF conversion needs ffmpeg, which is bundled in the Android, Windows, macOS and Linux apps '
      'but is not available in the browser version.';

  static const _titles = ['Image Studio', 'GIF Studio', 'Video Studio', 'Projects'];
  static const _icons = [
    Icons.image_outlined,
    Icons.gif_box_outlined,
    Icons.movie_outlined,
    Icons.folder_open_outlined,
  ];

  bool get _hasVideo => !kIsWeb && FfmpegService.available;

  @override
  void initState() {
    super.initState();
    if (_hasVideo) cleanOldWork();
  }

  @override
  void dispose() {
    video.dispose();
    controller.dispose();
    super.dispose();
  }

  Widget _page() {
    switch (index) {
      case 0:
        return StudioPage(controller: controller, projects: projects);
      case 1:
        return _hasVideo
            ? VideoPage(key: const ValueKey('gif'), studio: controller, video: video, mode: 'gif', projects: projects)
            : const _ComingSoon(title: 'GIF Studio', text: _noVideoText);
      case 2:
        return _hasVideo
            ? VideoPage(key: const ValueKey('video'), studio: controller, video: video, mode: 'video', projects: projects)
            : const _ComingSoon(title: 'Video Studio', text: _noVideoText);
      default:
        return ProjectsPage(
          store: projects,
          onOpen: (params) {
            controller.update(params);
            setState(() => index = 0);
          },
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 800;
    final body = _page();
    return Scaffold(
      appBar: AppBar(
        title: const Text('ascii forge', style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: 0.5)),
      ),
      body: wide
          ? Row(
              children: [
                NavigationRail(
                  selectedIndex: index,
                  onDestinationSelected: (i) => setState(() => index = i),
                  labelType: NavigationRailLabelType.all,
                  destinations: [
                    for (var i = 0; i < _titles.length; i++)
                      NavigationRailDestination(icon: Icon(_icons[i]), label: Text(_titles[i])),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: body),
              ],
            )
          : body,
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: index,
              onDestinationSelected: (i) => setState(() => index = i),
              destinations: [
                for (var i = 0; i < _titles.length; i++)
                  NavigationDestination(icon: Icon(_icons[i]), label: _titles[i]),
              ],
            ),
    );
  }
}

class _ComingSoon extends StatelessWidget {
  final String title, text;
  const _ComingSoon({required this.title, required this.text});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: const TextStyle(color: kAccent, fontSize: 20, fontWeight: FontWeight.w600)),
              const SizedBox(height: 10),
              Text(text, textAlign: TextAlign.center, style: const TextStyle(color: kMuted)),
            ],
          ),
        ),
      ),
    );
  }
}
