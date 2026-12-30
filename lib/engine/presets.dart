/// Character ramps, styles and palettes. Colours are 0xRRGGBB ints.
library;

const Map<String, String> kRamps = {
  'standard': ' .:-=+*#%@',
  'dense':
      " .'`^\",:;Il!i><~+_-?][}{1)(|\\/tfjrxnuvczXYUJCLQ0OZmwqpdbkhao*#MW&8%B@\$",
  'blocks': ' ░▒▓█',
  'minimal': ' .:+#',
  'binary': ' 01',
};

const String kMatrixChars = ' 0123456789:.=*+-<>|ZXYWVTHEMAC';

class StylePreset {
  final String id;
  final String label;
  final String charset;
  final String ramp; // key in kRamps, or 'custom'
  final String colorMode; // rgb | mono | palette
  final int fg;
  final List<int> palette;
  final int bg;
  final bool randomChars;

  const StylePreset({
    required this.id,
    required this.label,
    required this.charset,
    required this.ramp,
    required this.colorMode,
    this.fg = 0xE6E6E6,
    this.palette = const [0x031A0A, 0x1FA84F, 0x8DFFA8],
    this.bg = 0x000000,
    this.randomChars = false,
  });
}

const List<StylePreset> kStyles = [
  StylePreset(
    id: 'classic',
    label: 'Classic monochrome',
    charset: ' .:-=+*#%@',
    ramp: 'standard',
    colorMode: 'mono',
  ),
  StylePreset(
    id: 'rgb',
    label: 'Full RGB',
    charset: ' .:-=+*#%@',
    ramp: 'standard',
    colorMode: 'rgb',
  ),
  StylePreset(
    id: 'terminal',
    label: 'Green terminal',
    charset: ' .:-=+*#%@',
    ramp: 'standard',
    colorMode: 'palette',
    palette: [0x031A0A, 0x1FA84F, 0x8DFFA8],
    bg: 0x020D05,
  ),
  StylePreset(
    id: 'matrix',
    label: 'Matrix',
    charset: kMatrixChars,
    ramp: 'custom',
    colorMode: 'palette',
    palette: [0x002B0C, 0x00B83F, 0xD2FFDC],
    randomChars: true,
  ),
  StylePreset(
    id: 'custom',
    label: 'Custom character set',
    charset: ' .oO0@',
    ramp: 'custom',
    colorMode: 'rgb',
  ),
];

const Map<String, List<int>> kPalettes = {
  'Green phosphor': [0x031A0A, 0x1FA84F, 0x8DFFA8],
  'Amber CRT': [0x1A0F00, 0xFF9D00, 0xFFE6A8],
  'Cyberpunk': [0x0D0221, 0xFF2A6D, 0x05D9E8],
  'Sunset': [0x1B0B3A, 0xD1345B, 0xF7B267, 0xFFF3C4],
  'Ice': [0x03111F, 0x1B6CA8, 0x9AD1FF, 0xFFFFFF],
  'Game Boy': [0x0F380F, 0x306230, 0x8BAC0F, 0x9BBC0F],
  'Paper & ink': [0xF4EFE6, 0x8A7F72, 0x1C1B1A],
};

StylePreset styleById(String id) =>
    kStyles.firstWhere((s) => s.id == id, orElse: () => kStyles[1]);
