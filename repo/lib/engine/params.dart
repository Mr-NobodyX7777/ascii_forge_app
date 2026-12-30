import 'presets.dart';

/// Every user-adjustable setting. Immutable; use [copyWith].
class ForgeParams {
  final String style;
  final String charset;
  final bool sortChars;
  final bool randomChars;
  final bool invert;
  final bool bold;
  final int columns; // character density
  final double glyphScale; // character size within each cell
  final String colorMode; // rgb | mono | palette
  final int fg; // 0xRRGGBB
  final int bg;
  final List<int> palette;
  final double brightness; // -100..100
  final double contrast; // 0.3..3
  final double saturation; // 0..3
  final int width; // output width in px
  final String compare; // none | side | split

  const ForgeParams({
    this.style = 'rgb',
    this.charset = ' .:-=+*#%@',
    this.sortChars = false,
    this.randomChars = false,
    this.invert = false,
    this.bold = false,
    this.columns = 160,
    this.glyphScale = 1.0,
    this.colorMode = 'rgb',
    this.fg = 0xE6E6E6,
    this.bg = 0x000000,
    this.palette = const [0x031A0A, 0x1FA84F, 0x8DFFA8],
    this.brightness = 0,
    this.contrast = 1,
    this.saturation = 1,
    this.width = 1280,
    this.compare = 'none',
  });

  /// Keeps the sliders (density, brightness...) but swaps in a style's look.
  ForgeParams withStyle(StylePreset s) => copyWith(
        style: s.id,
        charset: s.charset,
        colorMode: s.colorMode,
        fg: s.fg,
        palette: s.palette,
        bg: s.bg,
        randomChars: s.randomChars,
        invert: false,
      );

  ForgeParams copyWith({
    String? style,
    String? charset,
    bool? sortChars,
    bool? randomChars,
    bool? invert,
    bool? bold,
    int? columns,
    double? glyphScale,
    String? colorMode,
    int? fg,
    int? bg,
    List<int>? palette,
    double? brightness,
    double? contrast,
    double? saturation,
    int? width,
    String? compare,
  }) =>
      ForgeParams(
        style: style ?? this.style,
        charset: charset ?? this.charset,
        sortChars: sortChars ?? this.sortChars,
        randomChars: randomChars ?? this.randomChars,
        invert: invert ?? this.invert,
        bold: bold ?? this.bold,
        columns: columns ?? this.columns,
        glyphScale: glyphScale ?? this.glyphScale,
        colorMode: colorMode ?? this.colorMode,
        fg: fg ?? this.fg,
        bg: bg ?? this.bg,
        palette: palette ?? this.palette,
        brightness: brightness ?? this.brightness,
        contrast: contrast ?? this.contrast,
        saturation: saturation ?? this.saturation,
        width: width ?? this.width,
        compare: compare ?? this.compare,
      );

  Map<String, dynamic> toJson() => {
        'style': style,
        'charset': charset,
        'sortChars': sortChars,
        'randomChars': randomChars,
        'invert': invert,
        'bold': bold,
        'columns': columns,
        'glyphScale': glyphScale,
        'colorMode': colorMode,
        'fg': fg,
        'bg': bg,
        'palette': palette,
        'brightness': brightness,
        'contrast': contrast,
        'saturation': saturation,
        'width': width,
        'compare': compare,
      };

  /// Tolerant of missing/odd values, so old saved projects keep loading.
  factory ForgeParams.fromJson(Map<String, dynamic> j) {
    const d = ForgeParams();
    double dbl(String k, double def, double lo, double hi) {
      final v = j[k];
      return v is num ? v.toDouble().clamp(lo, hi).toDouble() : def;
    }

    int integer(String k, int def, int lo, int hi) {
      final v = j[k];
      return v is num ? v.round().clamp(lo, hi).toInt() : def;
    }

    bool flag(String k, bool def) => j[k] is bool ? j[k] as bool : def;
    String text(String k, String def) => j[k] is String ? j[k] as String : def;

    final pal = j['palette'];
    final palette = pal is List && pal.length >= 2 && pal.length <= 6
        ? pal.whereType<num>().map((e) => e.toInt() & 0xFFFFFF).toList()
        : d.palette;
    final mode = text('colorMode', d.colorMode);
    final compare = text('compare', d.compare);
    return ForgeParams(
      style: text('style', d.style),
      charset: text('charset', d.charset).isEmpty
          ? d.charset
          : text('charset', d.charset),
      sortChars: flag('sortChars', d.sortChars),
      randomChars: flag('randomChars', d.randomChars),
      invert: flag('invert', d.invert),
      bold: flag('bold', d.bold),
      columns: integer('columns', d.columns, 30, 480),
      glyphScale: dbl('glyphScale', d.glyphScale, 0.5, 1.5),
      colorMode: const ['rgb', 'mono', 'palette'].contains(mode) ? mode : 'rgb',
      fg: integer('fg', d.fg, 0, 0xFFFFFF),
      bg: integer('bg', d.bg, 0, 0xFFFFFF),
      palette: palette.length >= 2 ? palette : d.palette,
      brightness: dbl('brightness', d.brightness, -100, 100),
      contrast: dbl('contrast', d.contrast, 0.3, 3),
      saturation: dbl('saturation', d.saturation, 0, 3),
      width: integer('width', d.width, 320, 2560),
      compare: const ['none', 'side', 'split'].contains(compare)
          ? compare
          : 'none',
    );
  }
}
