import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const Color kAccent = Color(0xFF3DDC84);
const Color kPanel = Color(0xFF122016);
const Color kBorder = Color(0xFF22392A);
const Color kMuted = Color(0xFF7FA08A);

Color rgbColor(int rgb) => Color(0xFF000000 | rgb);

class SliderRow extends StatelessWidget {
  final String label;
  final double value;
  final double min, max;
  final int? divisions;
  final String display;
  final ValueChanged<double> onChanged;

  const SliderRow({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.display,
    required this.onChanged,
    this.divisions,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('$label: $display', style: const TextStyle(color: kMuted, fontSize: 12)),
        ),
        Slider(
          value: value.clamp(min, max).toDouble(),
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

/// Small colour swatch; tap to pick.
class ColorTile extends StatelessWidget {
  final String label;
  final int rgb;
  final ValueChanged<int> onChanged;

  const ColorTile({super.key, required this.label, required this.rgb, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () async {
        final picked = await showColorPicker(context, rgb);
        if (picked != null) onChanged(picked);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: rgbColor(rgb),
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: kBorder),
              ),
            ),
            const SizedBox(width: 8),
            Text(label, style: const TextStyle(fontSize: 13)),
          ],
        ),
      ),
    );
  }
}

/// Minimal RGB picker: three sliders and a hex field. No extra packages needed.
Future<int?> showColorPicker(BuildContext context, int initial) {
  return showDialog<int>(
    context: context,
    builder: (ctx) {
      var r = (initial >> 16) & 0xFF, g = (initial >> 8) & 0xFF, b = initial & 0xFF;
      final hex = TextEditingController(text: _hex(initial));
      return StatefulBuilder(builder: (ctx, setState) {
        int current() => (r << 16) | (g << 8) | b;
        void sync() => hex.text = _hex(current());
        Widget channel(String name, int v, Color tint, ValueChanged<int> set) => Row(
              children: [
                SizedBox(width: 18, child: Text(name)),
                Expanded(
                  child: Slider(
                    value: v.toDouble(),
                    min: 0,
                    max: 255,
                    activeColor: tint,
                    onChanged: (x) => setState(() {
                      set(x.round());
                      sync();
                    }),
                  ),
                ),
                SizedBox(width: 30, child: Text('$v', textAlign: TextAlign.right)),
              ],
            );
        return AlertDialog(
          title: const Text('Pick a colour'),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  height: 46,
                  decoration: BoxDecoration(
                    color: rgbColor(current()),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: kBorder),
                  ),
                ),
                channel('R', r, Colors.redAccent, (v) => r = v),
                channel('G', g, Colors.greenAccent, (v) => g = v),
                channel('B', b, Colors.lightBlueAccent, (v) => b = v),
                TextField(
                  controller: hex,
                  decoration: const InputDecoration(prefixText: '#', labelText: 'hex'),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp('[0-9a-fA-F]')),
                    LengthLimitingTextInputFormatter(6),
                  ],
                  onChanged: (t) {
                    if (t.length == 6) {
                      final v = int.parse(t, radix: 16);
                      setState(() {
                        r = (v >> 16) & 0xFF;
                        g = (v >> 8) & 0xFF;
                        b = v & 0xFF;
                      });
                    }
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, current()), child: const Text('OK')),
          ],
        );
      });
    },
  );
}

String _hex(int rgb) => rgb.toRadixString(16).padLeft(6, '0').toUpperCase();

class Panel extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const Panel({super.key, required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: kPanel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(6),
        side: const BorderSide(color: kBorder),
      ),
      child: ExpansionTile(
        initiallyExpanded: true,
        shape: const Border(),
        collapsedShape: const Border(),
        title: Text(title, style: const TextStyle(color: kAccent, fontWeight: FontWeight.w600, fontSize: 14)),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }
}

void showMessage(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}
