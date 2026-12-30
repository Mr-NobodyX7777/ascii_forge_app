import 'package:flutter/material.dart';

import '../engine/params.dart';
import '../engine/presets.dart';
import '../state/projects_store.dart';
import 'widgets.dart';

class ProjectsPage extends StatefulWidget {
  final ProjectsStore store;
  final void Function(ForgeParams params) onOpen;
  const ProjectsPage({super.key, required this.store, required this.onOpen});

  @override
  State<ProjectsPage> createState() => _ProjectsPageState();
}

class _ProjectsPageState extends State<ProjectsPage> {
  late Future<List<SavedProject>> _future = widget.store.load();

  void _reload() => setState(() => _future = widget.store.load());

  String _fmt(DateTime d) {
    final l = d.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${l.year}-${two(l.month)}-${two(l.day)} ${two(l.hour)}:${two(l.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<SavedProject>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        final items = snap.data ?? const <SavedProject>[];
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('Saved projects',
                style: TextStyle(color: kAccent, fontWeight: FontWeight.w600, fontSize: 16)),
            const SizedBox(height: 4),
            const Text(
              'A project stores your settings (style, characters, colours, resolution), not the image or the output.',
              style: TextStyle(color: kMuted, fontSize: 12),
            ),
            const SizedBox(height: 12),
            if (items.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Text('No saved projects yet. Use "Save project" in the Image Studio.',
                    style: TextStyle(color: kMuted)),
              ),
            for (final p in items)
              Card(
                color: kPanel,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                  side: const BorderSide(color: kBorder),
                ),
                child: ListTile(
                  title: Text(p.name),
                  subtitle: Text(
                    '${_fmt(p.created)}  -  ${styleById(p.params.style).label}, '
                    '${p.params.columns} columns, ${p.params.width}px',
                    style: const TextStyle(color: kMuted, fontSize: 12),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(onPressed: () => widget.onOpen(p.params), child: const Text('Open')),
                      IconButton(
                        tooltip: 'Delete',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          await widget.store.remove(p);
                          _reload();
                        },
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
