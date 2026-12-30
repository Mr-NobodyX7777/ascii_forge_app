import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../engine/params.dart';
import '../engine/presets.dart';
import '../services/fetch.dart';
import '../services/save.dart';
import '../state/projects_store.dart';
import '../state/studio_controller.dart';
import 'widgets.dart';

class StudioPage extends StatelessWidget {
  final StudioController controller;
  final ProjectsStore projects;
  const StudioPage({super.key, required this.controller, required this.projects});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final controls = StudioControls(controller: controller);
        final preview = _PreviewCard(controller: controller, projects: projects);
        return LayoutBuilder(builder: (context, box) {
          if (box.maxWidth >= 900) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 400, child: ListView(padding: const EdgeInsets.all(12), children: [controls])),
                Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(0, 12, 12, 12), children: [preview])),
              ],
            );
          }
          return ListView(padding: const EdgeInsets.all(12), children: [preview, const SizedBox(height: 12), controls]);
        });
      },
    );
  }
}

// ------------------------------------------------------------------ preview

class _PreviewCard extends StatelessWidget {
  final StudioController controller;
  final ProjectsStore projects;
  const _PreviewCard({required this.controller, required this.projects});

  Future<void> _open(BuildContext context) async {
    final f = await pickImageFile();
    if (f != null) await controller.setSource(f.bytes, f.name);
  }

  Future<void> _openLink(BuildContext context) async {
    final link = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final t = TextEditingController();
        return AlertDialog(
          title: const Text('Open image from a link'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: t,
                autofocus: true,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(labelText: 'Image link (https://...)'),
                onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
              ),
              const SizedBox(height: 8),
              const Text(
                'The link must go straight to an image file (.jpg, .png, .webp), not to a web page.',
                style: TextStyle(color: kMuted, fontSize: 12),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, t.text.trim()), child: const Text('Download')),
          ],
        );
      },
    );
    if (link == null || link.isEmpty) return;
    try {
      if (context.mounted) showMessage(context, 'Downloading...');
      final f = await fetchImage(link);
      await controller.setSource(f.bytes, f.name);
      if (context.mounted) ScaffoldMessenger.of(context).hideCurrentSnackBar();
    } on FormatException catch (e) {
      if (context.mounted) showMessage(context, e.message);
    } catch (e) {
      if (context.mounted) showMessage(context, 'Download failed: $e');
    }
  }

  Future<void> _export(BuildContext context, Future<Uint8List> Function() make, String ext) async {
    try {
      showMessage(context, 'Rendering...');
      final bytes = await make();
      final ok = await saveBytes(
        fileName: '${controller.exportBaseName()}.$ext',
        bytes: bytes,
        extension: ext,
      );
      if (context.mounted) showMessage(context, ok ? 'Saved.' : 'Cancelled.');
    } catch (e) {
      if (context.mounted) showMessage(context, 'Export failed: $e');
    }
  }

  Future<void> _saveProject(BuildContext context) async {
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final t = TextEditingController(text: 'Image - ${styleById(controller.params.style).label}');
        return AlertDialog(
          title: const Text('Save as project'),
          content: TextField(controller: t, autofocus: true, decoration: const InputDecoration(labelText: 'Name')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, t.text.trim()), child: const Text('Save')),
          ],
        );
      },
    );
    if (name == null || name.isEmpty) return;
    await projects.add(name, controller.params);
    if (context.mounted) showMessage(context, 'Saved project "$name" (settings only).');
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final hasSource = c.source != null;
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
                  onPressed: () => _open(context),
                  icon: const Icon(Icons.image_outlined),
                  label: Text(hasSource ? 'Change image' : 'Open image'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _openLink(context),
                  icon: const Icon(Icons.link),
                  label: const Text('From link'),
                ),
                OutlinedButton.icon(
                  onPressed: hasSource ? () => _export(context, c.exportPng, 'png') : null,
                  icon: const Icon(Icons.download),
                  label: const Text('PNG'),
                ),
                OutlinedButton.icon(
                  onPressed: hasSource
                      ? () => _export(context, () async => Uint8List.fromList(utf8.encode(await c.exportText())), 'txt')
                      : null,
                  icon: const Icon(Icons.text_snippet_outlined),
                  label: const Text('TXT'),
                ),
                OutlinedButton.icon(
                  onPressed: hasSource ? () => _saveProject(context) : null,
                  icon: const Icon(Icons.bookmark_add_outlined),
                  label: const Text('Save project'),
                ),
                if (hasSource)
                  FilterChip(
                    label: const Text('Before / after slider'),
                    selected: c.sliderMode,
                    onSelected: c.setSliderMode,
                  ),
                if (c.busy) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
              ],
            ),
            const SizedBox(height: 12),
            PreviewBody(controller: c),
          ],
        ),
      ),
    );
  }
}

/// The error line plus the preview itself (plain, zoomable, or before/after slider).
class PreviewBody extends StatelessWidget {
  final StudioController controller;
  final String emptyText;
  const PreviewBody({
    super.key,
    required this.controller,
    this.emptyText = 'Open an image to start.\nEverything runs on this device - nothing is uploaded.',
  });

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (c.error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(c.error!, style: const TextStyle(color: Color(0xFFD9634A))),
          ),
        if (c.source == null)
          _EmptyState(text: emptyText)
        else if (c.preview == null)
          const SizedBox(height: 240, child: Center(child: CircularProgressIndicator()))
        else if (c.sliderMode)
          _BeforeAfter(before: c.source!.image, after: c.preview!)
        else
          _ZoomView(image: c.preview!),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  final String text;
  const _EmptyState({required this.text});
  @override
  Widget build(BuildContext context) => SizedBox(
        height: 260,
        child: Center(
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: kMuted),
          ),
        ),
      );
}

class _ZoomView extends StatelessWidget {
  final ui.Image image;
  const _ZoomView({required this.image});
  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: InteractiveViewer(
        maxScale: 8,
        child: AspectRatio(
          aspectRatio: image.width / image.height,
          child: RawImage(image: image, fit: BoxFit.fill, filterQuality: FilterQuality.medium),
        ),
      ),
    );
  }
}

class _BeforeAfter extends StatefulWidget {
  final ui.Image before, after;
  const _BeforeAfter({required this.before, required this.after});
  @override
  State<_BeforeAfter> createState() => _BeforeAfterState();
}

class _BeforeAfterState extends State<_BeforeAfter> {
  double split = 0.5;

  @override
  Widget build(BuildContext context) {
    final a = widget.after;
    return Column(
      children: [
        const Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('original', style: TextStyle(color: kMuted, fontSize: 12)),
            Text('ASCII', style: TextStyle(color: kMuted, fontSize: 12)),
          ],
        ),
        AspectRatio(
          aspectRatio: a.width / a.height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              RawImage(image: a, fit: BoxFit.fill, filterQuality: FilterQuality.medium),
              ClipRect(
                clipper: _SplitClipper(split),
                child: RawImage(image: widget.before, fit: BoxFit.fill, filterQuality: FilterQuality.medium),
              ),
              Align(
                alignment: Alignment(split * 2 - 1, 0),
                child: Container(width: 2, color: kAccent),
              ),
            ],
          ),
        ),
        Slider(value: split, onChanged: (v) => setState(() => split = v)),
      ],
    );
  }
}

class _SplitClipper extends CustomClipper<Rect> {
  final double split;
  _SplitClipper(this.split);
  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * split, size.height);
  @override
  bool shouldReclip(covariant _SplitClipper old) => old.split != split;
}

// ----------------------------------------------------------------- controls

class StudioControls extends StatelessWidget {
  final StudioController controller;
  const StudioControls({super.key, required this.controller});

  ForgeParams get p => controller.params;
  void apply(ForgeParams next) => controller.update(next);

  String _rampFor(String charset) {
    for (final e in kRamps.entries) {
      if (e.value == charset) return e.key;
    }
    return 'custom';
  }

  @override
  Widget build(BuildContext context) {
    final mode = p.colorMode;
    final paletteName = kPalettes.entries
        .where((e) => _sameList(e.value, p.palette))
        .map((e) => e.key)
        .firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Panel(title: 'Character Studio', children: [
          DropdownButtonFormField<String>(
            isExpanded: true,
            value: p.style,
            decoration: const InputDecoration(labelText: 'Style'),
            items: [for (final s in kStyles) DropdownMenuItem(value: s.id, child: Text(s.label))],
            onChanged: (v) => v == null ? null : apply(p.withStyle(styleById(v))),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            isExpanded: true,
            value: _rampFor(p.charset),
            decoration: const InputDecoration(labelText: 'Character ramp'),
            items: [
              for (final k in [...kRamps.keys, 'custom']) DropdownMenuItem(value: k, child: Text(k)),
            ],
            onChanged: (v) {
              if (v != null && v != 'custom') apply(p.copyWith(charset: kRamps[v]));
            },
          ),
          const SizedBox(height: 10),
          _CharsetField(
            charset: p.charset,
            onChanged: (t) => apply(p.copyWith(charset: t)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Sort by ink density'),
            value: p.sortChars,
            onChanged: (v) => apply(p.copyWith(sortChars: v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Matrix-style random characters'),
            value: p.randomChars,
            onChanged: (v) => apply(p.copyWith(randomChars: v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Invert (dark text on light)'),
            value: p.invert,
            onChanged: (v) => apply(p.copyWith(invert: v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Bold glyphs'),
            value: p.bold,
            onChanged: (v) => apply(p.copyWith(bold: v)),
          ),
          SliderRow(
            label: 'Character density',
            display: '${p.columns} columns',
            value: p.columns.toDouble(),
            min: 30,
            max: 480,
            divisions: 45,
            onChanged: (v) => apply(p.copyWith(columns: v.round())),
          ),
          SliderRow(
            label: 'Character size',
            display: p.glyphScale.toStringAsFixed(2),
            value: p.glyphScale,
            min: 0.5,
            max: 1.5,
            divisions: 20,
            onChanged: (v) => apply(p.copyWith(glyphScale: v)),
          ),
        ]),
        Panel(title: 'Colour Studio', children: [
          DropdownButtonFormField<String>(
            isExpanded: true,
            value: mode,
            decoration: const InputDecoration(labelText: 'Colour mode'),
            items: const [
              DropdownMenuItem(value: 'rgb', child: Text('Full RGB (from the picture)')),
              DropdownMenuItem(value: 'mono', child: Text('Monochrome (one colour)')),
              DropdownMenuItem(value: 'palette', child: Text('Palette (gradient)')),
            ],
            onChanged: (v) => v == null ? null : apply(p.copyWith(colorMode: v)),
          ),
          const SizedBox(height: 6),
          Wrap(spacing: 16, children: [
            ColorTile(label: 'Background', rgb: p.bg, onChanged: (v) => apply(p.copyWith(bg: v))),
            if (mode == 'mono') ColorTile(label: 'Text', rgb: p.fg, onChanged: (v) => apply(p.copyWith(fg: v))),
          ]),
          if (mode == 'palette') ...[
            DropdownButtonFormField<String>(
            isExpanded: true,
              value: paletteName,
              hint: const Text('Custom palette'),
              decoration: const InputDecoration(labelText: 'Palette preset'),
              items: [for (final k in kPalettes.keys) DropdownMenuItem(value: k, child: Text(k))],
              onChanged: (v) => v == null ? null : apply(p.copyWith(palette: kPalettes[v])),
            ),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(
                child: Wrap(spacing: 10, children: [
                  for (var i = 0; i < p.palette.length; i++)
                    ColorTile(
                      label: '${i + 1}',
                      rgb: p.palette[i],
                      onChanged: (v) {
                        final next = [...p.palette];
                        next[i] = v;
                        apply(p.copyWith(palette: next));
                      },
                    ),
                ]),
              ),
              IconButton(
                tooltip: 'Add colour stop',
                onPressed: p.palette.length >= 6 ? null : () => apply(p.copyWith(palette: [...p.palette, p.palette.last])),
                icon: const Icon(Icons.add),
              ),
              IconButton(
                tooltip: 'Remove colour stop',
                onPressed: p.palette.length <= 2
                    ? null
                    : () => apply(p.copyWith(palette: p.palette.sublist(0, p.palette.length - 1))),
                icon: const Icon(Icons.remove),
              ),
            ]),
            Container(
              height: 10,
              margin: const EdgeInsets.only(top: 4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(3),
                border: Border.all(color: kBorder),
                gradient: LinearGradient(colors: [for (final c in p.palette) rgbColor(c)]),
              ),
            ),
          ],
          SliderRow(
            label: 'Brightness',
            display: p.brightness.round().toString(),
            value: p.brightness,
            min: -100,
            max: 100,
            divisions: 40,
            onChanged: (v) => apply(p.copyWith(brightness: v)),
          ),
          SliderRow(
            label: 'Contrast',
            display: p.contrast.toStringAsFixed(2),
            value: p.contrast,
            min: 0.3,
            max: 3,
            divisions: 54,
            onChanged: (v) => apply(p.copyWith(contrast: v)),
          ),
          SliderRow(
            label: 'Saturation',
            display: p.saturation.toStringAsFixed(2),
            value: p.saturation,
            min: 0,
            max: 3,
            divisions: 60,
            onChanged: (v) => apply(p.copyWith(saturation: v)),
          ),
        ]),
        Panel(title: 'Export Studio', children: [
          DropdownButtonFormField<int>(
            isExpanded: true,
            value: const [640, 960, 1280, 1920, 2560].contains(p.width) ? p.width : 1280,
            decoration: const InputDecoration(labelText: 'Output resolution (width)'),
            items: const [
              DropdownMenuItem(value: 640, child: Text('640 px')),
              DropdownMenuItem(value: 960, child: Text('960 px')),
              DropdownMenuItem(value: 1280, child: Text('1280 px (HD)')),
              DropdownMenuItem(value: 1920, child: Text('1920 px (Full HD)')),
              DropdownMenuItem(value: 2560, child: Text('2560 px (QHD)')),
            ],
            onChanged: (v) => v == null ? null : apply(p.copyWith(width: v)),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            isExpanded: true,
            value: p.compare,
            decoration: const InputDecoration(labelText: 'Before / after in export'),
            items: const [
              DropdownMenuItem(value: 'none', child: Text('Off')),
              DropdownMenuItem(value: 'side', child: Text('Side by side')),
              DropdownMenuItem(value: 'split', child: Text('Split (original | ASCII)', overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => v == null ? null : apply(p.copyWith(compare: v)),
          ),
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'The preview is capped at 1280 px wide; exports use the full resolution.',
              style: TextStyle(color: kMuted, fontSize: 12),
            ),
          ),
        ]),
      ],
    );
  }

  static bool _sameList(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Text field that keeps its own cursor while the parent rebuilds.
class _CharsetField extends StatefulWidget {
  final String charset;
  final ValueChanged<String> onChanged;
  const _CharsetField({required this.charset, required this.onChanged});
  @override
  State<_CharsetField> createState() => _CharsetFieldState();
}

class _CharsetFieldState extends State<_CharsetField> {
  late final TextEditingController _c = TextEditingController(text: widget.charset);

  @override
  void didUpdateWidget(covariant _CharsetField old) {
    super.didUpdateWidget(old);
    if (widget.charset != _c.text && widget.charset != old.charset) {
      _c.text = widget.charset; // changed from outside (style or ramp picker)
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _c,
      style: const TextStyle(fontFamily: 'monospace', letterSpacing: 1.5),
      decoration: const InputDecoration(
        labelText: 'Characters (dark → light, up to 64)',
        helperText: 'Include a space if you want the darkest areas empty.',
      ),
      onChanged: (t) {
        if (t.isNotEmpty) widget.onChanged(t);
      },
    );
  }
}
