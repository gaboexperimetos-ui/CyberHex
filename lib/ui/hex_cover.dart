import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Carátula de reserva con forma de hexágono.
///
/// El tono sale del propio texto que se pase como [seed] (título, álbum o
/// artista), así que dos pistas distintas no repiten color por casualidad. Es
/// la marca visual de CyberHex cuando el archivo no trae portada: en vez de un
/// cuadrado gris, un hexágono con la inicial, un halo y dos anillos que
/// evocan una señal.
class HexCover extends StatelessWidget {
  const HexCover({
    super.key,
    required this.seed,
    required this.palette,
    this.size = 112,
  });

  final String seed;
  final CyberHexPalette palette;
  final double size;

  Color _tint() {
    final hash =
        seed.codeUnits.fold<int>(0, (acc, unit) => acc * 31 + unit) &
        0x7fffffff;
    final hsl = HSLColor.fromColor(palette.accent);
    final hue = (hsl.hue + ((hash % 80) - 40) + 360) % 360;
    final lightness = palette.isDark
        ? (hsl.lightness * 0.9).clamp(0.42, 0.62)
        : (hsl.lightness * 0.82).clamp(0.36, 0.52);
    return hsl
        .withHue(hue)
        .withSaturation(hsl.saturation.clamp(0.5, 0.95))
        .withLightness(lightness)
        .toColor();
  }

  static String _initial(String text) {
    for (final rune in text.trim().runes) {
      final char = String.fromCharCode(rune).trim();
      if (char.isNotEmpty) return char.toUpperCase();
    }
    return '#';
  }

  @override
  Widget build(BuildContext context) {
    final tint = _tint();
    return SizedBox(
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * 0.18),
          color: tint.withValues(alpha: 0.14),
          border: Border.all(color: tint.withValues(alpha: 0.5), width: 1),
        ),
        child: Center(
          child: Text(
            _initial(seed),
            style: TextStyle(
              fontFamily: 'Manrope',
              fontSize: size * 0.38,
              fontWeight: FontWeight.w700,
              color: tint,
            ),
          ),
        ),
      ),
    );
  }
}

/// Recorte hexagonal (punta arriba), compartido con el resto de la UI.
class HexClipper extends CustomClipper<Path> {
  const HexClipper();

  @override
  Path getClip(Size size) => hexPath(size);

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

/// Traza el hexágono de la marca dentro de [size].
Path hexPath(Size size, {double inset = 0}) {
  final w = size.width;
  final h = size.height;
  final shoulder = h * 0.25;
  return Path()
    ..moveTo(w / 2, inset)
    ..lineTo(w - inset, shoulder)
    ..lineTo(w - inset, h - shoulder)
    ..lineTo(w / 2, h - inset)
    ..lineTo(inset, h - shoulder)
    ..lineTo(inset, shoulder)
    ..close();
}
