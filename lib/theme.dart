import 'package:material_ui/material_ui.dart';

const Color chBackground = Color(0xFF0D1117);
const Color chSurface = Color(0xFF161C24);
const Color chSurfaceHigh = Color(0xFF262A31);
const Color chPrimary = Color(0xFF003730);
const Color chSecondary = Color(0xFF9FD0C6);
const Color chAccent = Color(0xFF5EEAD4);
const Color chOnAccent = Color(0xFF0D1117);
const Color chForeground = Color(0xFFF0F6FC);
const Color chMuted = Color(0xFF8B949E);
const Color chBorder = Color(0xFF262F3D);
const Color chError = Color(0xFFFFB4AB);

const TextStyle chDisplay = TextStyle(
  fontFamily: 'Manrope',
  fontWeight: FontWeight.w700,
  color: chForeground,
  letterSpacing: -0.7,
);

/// Tema neón de siempre. Se conserva el nombre para no romper llamadas
/// existentes; ahora comparte tipografía y controles con el resto de temas.
ThemeData buildCyberHexTheme() => buildCyberHexThemed(CyberHexPalette.neon);

// ---------------------------------------------------------------------------
// Temas (fase 6): cuatro paletas y estilos de carátula
// ---------------------------------------------------------------------------

/// Los cinco temas de la app. `neon` es el de siempre.
enum CyberHexThemeId {
  neon('CyberHex Neon'),
  amoled('AMOLED Negro Puro'),
  light('Claro'),
  materialYou('Material You'),
  cyberpunk('Cyberpunk'),
  aurora('Aurora'),
  soft('Suave'),
  ocean('Océano'),
  sunset('Atardecer'),
  forest('Bosque'),
  midnight('Medianoche'),
  sakura('Sakura'),
  gold('Oro'),
  graphite('Grafito'),
  nord('Nord'),
  dracula('Drácula'),
  gruvbox('Gruvbox'),
  rosePine('Rosa Pine'),
  monokai('Monokai'),
  lavender('Lavanda'),
  mint('Menta'),
  peach('Melocotón'),
  volcano('Volcán'),
  royal('Real'),
  candy('Caramelo'),
  matrix('Matrix'),
  latte('Latte'),
  mocha('Moca'),
  ice('Hielo'),
  vaporwave('Vaporwave'),
  terminal('Terminal');

  const CyberHexThemeId(this.label);

  final String label;

  static CyberHexThemeId fromName(String? name) {
    for (final id in CyberHexThemeId.values) {
      if (id.name == name) return id;
    }
    return CyberHexThemeId.neon;
  }
}

/// Paleta completa de un tema.
///
/// Las constantes `ch*` de arriba son la paleta **neón**, que sigue siendo la de
/// por defecto: cuando una pantalla no pide la paleta del contexto, se ve igual
/// que antes. Las pantallas que ya la piden (reproductor, mini-reproductor y
/// ajustes) cambian con el tema.
/// Paleta de un tema.
///
/// Extiende [ThemeExtension] para poder viajar dentro del `ThemeData` y
/// recuperarse con `Theme.of(context).extension<CyberHexPalette>()`: sin eso,
/// `paletteOf` no encontraría nada y devolvería siempre la neón.
class CyberHexPalette extends ThemeExtension<CyberHexPalette> {
  const CyberHexPalette({
    required this.id,
    required this.background,
    required this.surface,
    required this.surfaceHigh,
    required this.primary,
    required this.secondary,
    required this.accent,
    required this.onAccent,
    required this.foreground,
    required this.muted,
    required this.border,
    required this.error,
    required this.brightness,
  });

  final CyberHexThemeId id;
  final Color background;
  final Color surface;
  final Color surfaceHigh;
  final Color primary;
  final Color secondary;
  final Color accent;
  final Color onAccent;
  final Color foreground;
  final Color muted;
  final Color border;
  final Color error;
  final Brightness brightness;

  bool get isDark => brightness == Brightness.dark;

  String get label => id.label;

  /// Copia con otro acento (el color que saca el modo dinámico de la carátula).
  ///
  /// Un color puede ser precioso y no leerse (un morado casi negro sobre fondo
  /// negro), así que se aclara —o se oscurece, en temas claros— hasta que
  /// contraste con el fondo.
  CyberHexPalette withAccent(Color color) {
    final readable = _readableAccent(color);
    return _withAccentColor(readable);
  }

  CyberHexPalette _withAccentColor(Color color) => CyberHexPalette(
    id: id,
    background: background,
    surface: surface,
    surfaceHigh: surfaceHigh,
    primary: primary,
    secondary: secondary,
    accent: color,
    onAccent: _onColor(color),
    foreground: foreground,
    muted: muted,
    border: border,
    error: error,
    brightness: brightness,
  );

  /// Sube o baja la luminosidad del acento hasta que se lea sobre el fondo.
  Color _readableAccent(Color color) {
    final dark = brightness == Brightness.dark;
    var hsl = HSLColor.fromColor(color);
    for (var i = 0; i < 24; i++) {
      final candidate = hsl.toColor();
      final luminance = candidate.computeLuminance();
      final ratio = _contrastRatio(candidate, background);
      // Se pide contraste suficiente *y* un brillo claro/oscurio de verdad: un
      // gris medio sobre negro cumple la ratio pero cansa la vista.
      final readable =
          ratio >= 3.0 && (dark ? luminance >= 0.25 : luminance <= 0.45);
      if (readable) return candidate;
      hsl = hsl.withLightness(
        (hsl.lightness + (dark ? 0.05 : -0.05)).clamp(0.0, 1.0),
      );
    }
    return dark ? const Color(0xFFF2F2F2) : const Color(0xFF101010);
  }

  /// Ratio de contraste WCAG entre dos colores (1 = iguales, 21 = blanco/negro).
  static double _contrastRatio(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    final hi = la > lb ? la : lb;
    final lo = la > lb ? lb : la;
    return (hi + 0.05) / (lo + 0.05);
  }

  static const CyberHexPalette neon = CyberHexPalette(
    id: CyberHexThemeId.neon,
    background: chBackground,
    surface: chSurface,
    surfaceHigh: chSurfaceHigh,
    primary: chPrimary,
    secondary: chSecondary,
    accent: chAccent,
    onAccent: chOnAccent,
    foreground: chForeground,
    muted: chMuted,
    border: chBorder,
    error: chError,
    brightness: Brightness.dark,
  );

  static const CyberHexPalette amoled = CyberHexPalette(
    id: CyberHexThemeId.amoled,
    background: Color(0xFF000000),
    surface: Color(0xFF0A0A0C),
    surfaceHigh: Color(0xFF16161A),
    primary: Color(0xFF101014),
    secondary: Color(0xFF1F2937),
    accent: Color(0xFF22C55E),
    onAccent: Color(0xFF04170C),
    foreground: Color(0xFFF4F6FA),
    muted: Color(0xFF8C93A6),
    border: Color(0xFF232329),
    error: Color(0xFFFF5566),
    brightness: Brightness.dark,
  );

  static const CyberHexPalette light = CyberHexPalette(
    id: CyberHexThemeId.light,
    background: Color(0xFFF7F7FB),
    surface: Color(0xFFFFFFFF),
    surfaceHigh: Color(0xFFEDEDF4),
    primary: Color(0xFF4338CA),
    secondary: Color(0xFF6D28D9),
    accent: Color(0xFF0E9F6E),
    onAccent: Color(0xFFFFFFFF),
    foreground: Color(0xFF14142B),
    muted: Color(0xFF5A5A75),
    border: Color(0xFFD7D7E5),
    error: Color(0xFFD93025),
    brightness: Brightness.light,
  );

  static const CyberHexPalette materialYou = CyberHexPalette(
    id: CyberHexThemeId.materialYou,
    background: Color(0xFF14121A),
    surface: Color(0xFF1E1A26),
    surfaceHigh: Color(0xFF2A2434),
    primary: Color(0xFF6750A4),
    secondary: Color(0xFF7D5260),
    accent: Color(0xFFD0BCFF),
    onAccent: Color(0xFF1C1B1F),
    foreground: Color(0xFFE7E0EC),
    muted: Color(0xFFA9A2B8),
    border: Color(0xFF3B3450),
    error: Color(0xFFF2B8B5),
    brightness: Brightness.dark,
  );

  /// Neón rosa sobre azul noche: la veta más «cyberpunk» de la marca, con el
  /// acento cálido para que las carátulas y la barra no se confundan con el neón
  /// verde de siempre.
  static const CyberHexPalette cyberpunk = CyberHexPalette(
    id: CyberHexThemeId.cyberpunk,
    background: Color(0xFF0B0713),
    surface: Color(0xFF171024),
    surfaceHigh: Color(0xFF241735),
    primary: Color(0xFF2B1050),
    secondary: Color(0xFF0EA5E9),
    accent: Color(0xFFF472B6),
    onAccent: Color(0xFF2A0717),
    foreground: Color(0xFFF5F0FA),
    muted: Color(0xFFA99BBE),
    border: Color(0xFF3B2456),
    error: Color(0xFFFF6B81),
    brightness: Brightness.dark,
  );

  /// Aurora (dirección C): cristal sobre malla violeta–rosa–cian. Fondo
  /// índigo profundo, acento cian y superficies violáceas.
  static const CyberHexPalette aurora = CyberHexPalette(
    id: CyberHexThemeId.aurora,
    background: Color(0xFF140B2B),
    surface: Color(0xFF1E1440),
    surfaceHigh: Color(0xFF2A1B5E),
    primary: Color(0xFF7C3AED),
    secondary: Color(0xFFEC4899),
    accent: Color(0xFF22D3EE),
    onAccent: Color(0xFF06212B),
    foreground: Color(0xFFFFFFFF),
    muted: Color(0xFFC9B8E8),
    border: Color(0xFF3A2A6B),
    error: Color(0xFFFF6B81),
    brightness: Brightness.dark,
  );

  /// Suave (dirección E): claro, pastel y redondo. Fondo lavanda, superficies
  /// blancas y acento violeta.
  static const CyberHexPalette soft = CyberHexPalette(
    id: CyberHexThemeId.soft,
    background: Color(0xFFF6F2FA),
    surface: Color(0xFFFFFFFF),
    surfaceHigh: Color(0xFFEDE7F6),
    primary: Color(0xFF6750A4),
    secondary: Color(0xFFB69DFB),
    accent: Color(0xFF6750A4),
    onAccent: Color(0xFFFFFFFF),
    foreground: Color(0xFF1B1B21),
    muted: Color(0xFF7A6F8C),
    border: Color(0xFFE0D6F0),
    error: Color(0xFFD93025),
    brightness: Brightness.light,
  );

  /// Océano: azul profundo con acento cian. Frío, limpio y muy legible de noche.
  static const CyberHexPalette ocean = CyberHexPalette(
    id: CyberHexThemeId.ocean,
    background: Color(0xFF071A2B),
    surface: Color(0xFF0E2438),
    surfaceHigh: Color(0xFF173449),
    primary: Color(0xFF0C4A6E),
    secondary: Color(0xFF0891B2),
    accent: Color(0xFF38BDF8),
    onAccent: Color(0xFF04141F),
    foreground: Color(0xFFE6F3FB),
    muted: Color(0xFF93B4C7),
    border: Color(0xFF1E4A63),
    error: Color(0xFFFF7A8A),
    brightness: Brightness.dark,
  );

  /// Atardecer: marrón cálido con naranja de brasa. Para escuchar de tarde.
  static const CyberHexPalette sunset = CyberHexPalette(
    id: CyberHexThemeId.sunset,
    background: Color(0xFF1A0E12),
    surface: Color(0xFF26141A),
    surfaceHigh: Color(0xFF36202A),
    primary: Color(0xFF4A1D2B),
    secondary: Color(0xFF9A3412),
    accent: Color(0xFFFB923C),
    onAccent: Color(0xFF2A1204),
    foreground: Color(0xFFFFF1E8),
    muted: Color(0xFFD3A99B),
    border: Color(0xFF4A2A32),
    error: Color(0xFFFF6B6B),
    brightness: Brightness.dark,
  );

  /// Bosque: verde natural y tierra, más sobrio que el neón de la marca.
  static const CyberHexPalette forest = CyberHexPalette(
    id: CyberHexThemeId.forest,
    background: Color(0xFF07140E),
    surface: Color(0xFF0E1F16),
    surfaceHigh: Color(0xFF17301F),
    primary: Color(0xFF14532D),
    secondary: Color(0xFF15803D),
    accent: Color(0xFF4ADE80),
    onAccent: Color(0xFF04170C),
    foreground: Color(0xFFEAF7EE),
    muted: Color(0xFF9BBFAA),
    border: Color(0xFF1F3D2B),
    error: Color(0xFFFF6B6B),
    brightness: Brightness.dark,
  );

  /// Medianoche: azul violáceo tranquilo, sin el neón de Cyberpunk/Aurora.
  static const CyberHexPalette midnight = CyberHexPalette(
    id: CyberHexThemeId.midnight,
    background: Color(0xFF0A0E1A),
    surface: Color(0xFF121829),
    surfaceHigh: Color(0xFF1C2438),
    primary: Color(0xFF1E2A4A),
    secondary: Color(0xFF3B5BDB),
    accent: Color(0xFF818CF8),
    onAccent: Color(0xFF0A0E1A),
    foreground: Color(0xFFEDF1FA),
    muted: Color(0xFF9AA6C2),
    border: Color(0xFF28324A),
    error: Color(0xFFFF7A8A),
    brightness: Brightness.dark,
  );

  /// Sakura: claro, rosa pálido y limpio. El equivalente suave de Atardecer.
  static const CyberHexPalette sakura = CyberHexPalette(
    id: CyberHexThemeId.sakura,
    background: Color(0xFFFFF5F7),
    surface: Color(0xFFFFFFFF),
    surfaceHigh: Color(0xFFFBE8EE),
    primary: Color(0xFF9D174D),
    secondary: Color(0xFFDB2777),
    accent: Color(0xFFDB2777),
    onAccent: Color(0xFFFFFFFF),
    foreground: Color(0xFF2A121C),
    muted: Color(0xFF8A6270),
    border: Color(0xFFF0D3DD),
    error: Color(0xFFD93025),
    brightness: Brightness.light,
  );

  /// Oro: negro cálido con dorado. Discreto y con aire de edición limitada.
  static const CyberHexPalette gold = CyberHexPalette(
    id: CyberHexThemeId.gold,
    background: Color(0xFF12100A),
    surface: Color(0xFF1C1910),
    surfaceHigh: Color(0xFF282416),
    primary: Color(0xFF3D2F0E),
    secondary: Color(0xFF7C5A12),
    accent: Color(0xFFFBBF24),
    onAccent: Color(0xFF1A1404),
    foreground: Color(0xFFFBF6E9),
    muted: Color(0xFFC4B58C),
    border: Color(0xFF3A3218),
    error: Color(0xFFFF6B6B),
    brightness: Brightness.dark,
  );

  /// Grafito: gris neutro oscuro, sin color de marca. Para quien quiere que
  /// manden las carátulas.
  static const CyberHexPalette graphite = CyberHexPalette(
    id: CyberHexThemeId.graphite,
    background: Color(0xFF121316),
    surface: Color(0xFF1A1C20),
    surfaceHigh: Color(0xFF24272D),
    primary: Color(0xFF2B2F36),
    secondary: Color(0xFF6B7280),
    accent: Color(0xFFE5E7EB),
    onAccent: Color(0xFF14161A),
    foreground: Color(0xFFF3F4F6),
    muted: Color(0xFF9CA3AF),
    border: Color(0xFF34383F),
    error: Color(0xFFEF4444),
    brightness: Brightness.dark,
  );

  /// Nord: azul ártico apagado, muy cómodo de noche.
  static const CyberHexPalette nord = CyberHexPalette(
    id: CyberHexThemeId.nord,
    background: Color(0xFF2E3440),
    surface: Color(0xFF3B4252),
    surfaceHigh: Color(0xFF434C5E),
    primary: Color(0xFF4C566A),
    secondary: Color(0xFF5E81AC),
    accent: Color(0xFF88C0D0),
    onAccent: Color(0xFF10222B),
    foreground: Color(0xFFECEFF4),
    muted: Color(0xFFAEB8C9),
    border: Color(0xFF4C566A),
    error: Color(0xFFBF616A),
    brightness: Brightness.dark,
  );

  /// Drácula: violeta oscuro con rosa y cian.
  static const CyberHexPalette dracula = CyberHexPalette(
    id: CyberHexThemeId.dracula,
    background: Color(0xFF282A36),
    surface: Color(0xFF343746),
    surfaceHigh: Color(0xFF44475A),
    primary: Color(0xFF44475A),
    secondary: Color(0xFF6272A4),
    accent: Color(0xFFFF79C6),
    onAccent: Color(0xFF2A0A1E),
    foreground: Color(0xFFF8F8F2),
    muted: Color(0xFFBFC2D0),
    border: Color(0xFF44475A),
    error: Color(0xFFFF5555),
    brightness: Brightness.dark,
  );

  /// Gruvbox: retro cálido, papel viejo y amarillo mostaza.
  static const CyberHexPalette gruvbox = CyberHexPalette(
    id: CyberHexThemeId.gruvbox,
    background: Color(0xFF1D2021),
    surface: Color(0xFF282828),
    surfaceHigh: Color(0xFF3C3836),
    primary: Color(0xFF3C3836),
    secondary: Color(0xFFB8BB26),
    accent: Color(0xFFFABD2F),
    onAccent: Color(0xFF2A1C04),
    foreground: Color(0xFFEBDBB2),
    muted: Color(0xFFA89984),
    border: Color(0xFF504945),
    error: Color(0xFFFB4934),
    brightness: Brightness.dark,
  );

  /// Rosa Pine: malva apagado con rosa viejo.
  static const CyberHexPalette rosePine = CyberHexPalette(
    id: CyberHexThemeId.rosePine,
    background: Color(0xFF191724),
    surface: Color(0xFF1F1D2E),
    surfaceHigh: Color(0xFF26233A),
    primary: Color(0xFF26233A),
    secondary: Color(0xFF31748F),
    accent: Color(0xFFEBBCBA),
    onAccent: Color(0xFF2A1720),
    foreground: Color(0xFFE0DEF4),
    muted: Color(0xFF908CAA),
    border: Color(0xFF403D52),
    error: Color(0xFFEB6F92),
    brightness: Brightness.dark,
  );

  /// Monokai: oscuro clásico con verde lima y magenta.
  static const CyberHexPalette monokai = CyberHexPalette(
    id: CyberHexThemeId.monokai,
    background: Color(0xFF1E1F1C),
    surface: Color(0xFF272822),
    surfaceHigh: Color(0xFF3E3D32),
    primary: Color(0xFF3E3D32),
    secondary: Color(0xFF75715E),
    accent: Color(0xFFA6E22E),
    onAccent: Color(0xFF141A05),
    foreground: Color(0xFFF8F8F2),
    muted: Color(0xFFB9BDB0),
    border: Color(0xFF49483E),
    error: Color(0xFFF92672),
    brightness: Brightness.dark,
  );

  /// Lavanda: claro, floral y tranquilo.
  static const CyberHexPalette lavender = CyberHexPalette(
    id: CyberHexThemeId.lavender,
    background: Color(0xFFF3F0FF),
    surface: Color(0xFFFFFFFF),
    surfaceHigh: Color(0xFFE6DFFB),
    primary: Color(0xFF7C6FD6),
    secondary: Color(0xFF9F8FEF),
    accent: Color(0xFF6D5BD0),
    onAccent: Color(0xFFFFFFFF),
    foreground: Color(0xFF211B33),
    muted: Color(0xFF6F6790),
    border: Color(0xFFD7CEF5),
    error: Color(0xFFD93025),
    brightness: Brightness.light,
  );

  /// Menta: claro y fresco, verde agua.
  static const CyberHexPalette mint = CyberHexPalette(
    id: CyberHexThemeId.mint,
    background: Color(0xFFF0FBF5),
    surface: Color(0xFFFFFFFF),
    surfaceHigh: Color(0xFFDDF4E7),
    primary: Color(0xFF0F766E),
    secondary: Color(0xFF14B8A6),
    accent: Color(0xFF0D9488),
    onAccent: Color(0xFFFFFFFF),
    foreground: Color(0xFF10241E),
    muted: Color(0xFF5E7F73),
    border: Color(0xFFC7E9DA),
    error: Color(0xFFD93025),
    brightness: Brightness.light,
  );

  /// Melocotón: claro y cálido, naranja suave.
  static const CyberHexPalette peach = CyberHexPalette(
    id: CyberHexThemeId.peach,
    background: Color(0xFFFFF5EF),
    surface: Color(0xFFFFFFFF),
    surfaceHigh: Color(0xFFFFE4D6),
    primary: Color(0xFFC2410C),
    secondary: Color(0xFFF97316),
    accent: Color(0xFFEA580C),
    onAccent: Color(0xFFFFFFFF),
    foreground: Color(0xFF2A160E),
    muted: Color(0xFF8C6A58),
    border: Color(0xFFF6D6C4),
    error: Color(0xFFD93025),
    brightness: Brightness.light,
  );

  /// Volcán: rojo de lava sobre casi negro.
  static const CyberHexPalette volcano = CyberHexPalette(
    id: CyberHexThemeId.volcano,
    background: Color(0xFF140A0A),
    surface: Color(0xFF1F0E0E),
    surfaceHigh: Color(0xFF2E1414),
    primary: Color(0xFF450A0A),
    secondary: Color(0xFFB91C1C),
    accent: Color(0xFFF87171),
    onAccent: Color(0xFF2A0606),
    foreground: Color(0xFFFFEDED),
    muted: Color(0xFFD1A3A3),
    border: Color(0xFF3F1D1D),
    error: Color(0xFFFF6B6B),
    brightness: Brightness.dark,
  );

  /// Real: azul marino profundo con dorado.
  static const CyberHexPalette royal = CyberHexPalette(
    id: CyberHexThemeId.royal,
    background: Color(0xFF0A1128),
    surface: Color(0xFF111B3A),
    surfaceHigh: Color(0xFF1B2A52),
    primary: Color(0xFF1E3A8A),
    secondary: Color(0xFF2563EB),
    accent: Color(0xFFF5C542),
    onAccent: Color(0xFF231A00),
    foreground: Color(0xFFF2F5FF),
    muted: Color(0xFF9AA8CC),
    border: Color(0xFF24365F),
    error: Color(0xFFFF6B81),
    brightness: Brightness.dark,
  );

  /// Caramelo: claro, rosa chicle y cian.
  static const CyberHexPalette candy = CyberHexPalette(
    id: CyberHexThemeId.candy,
    background: Color(0xFFFFF4FA),
    surface: Color(0xFFFFFFFF),
    surfaceHigh: Color(0xFFFFE1F1),
    primary: Color(0xFFDB2777),
    secondary: Color(0xFF06B6D4),
    accent: Color(0xFFEC4899),
    onAccent: Color(0xFFFFFFFF),
    foreground: Color(0xFF2A1020),
    muted: Color(0xFF8E5E77),
    border: Color(0xFFF7CBE4),
    error: Color(0xFFD93025),
    brightness: Brightness.light,
  );

  /// Matrix: negro absoluto y verde fósforo.
  static const CyberHexPalette matrix = CyberHexPalette(
    id: CyberHexThemeId.matrix,
    background: Color(0xFF000000),
    surface: Color(0xFF06110A),
    surfaceHigh: Color(0xFF0B1F12),
    primary: Color(0xFF0A2E16),
    secondary: Color(0xFF15803D),
    accent: Color(0xFF22FF88),
    onAccent: Color(0xFF001A0A),
    foreground: Color(0xFFD8FFE6),
    muted: Color(0xFF7FB894),
    border: Color(0xFF133A20),
    error: Color(0xFFFF5555),
    brightness: Brightness.dark,
  );

  /// Latte: claro, café con leche.
  static const CyberHexPalette latte = CyberHexPalette(
    id: CyberHexThemeId.latte,
    background: Color(0xFFF7F1E8),
    surface: Color(0xFFFFFCF7),
    surfaceHigh: Color(0xFFEFE3D2),
    primary: Color(0xFF8A5A2B),
    secondary: Color(0xFFA9743F),
    accent: Color(0xFF9C5A1E),
    onAccent: Color(0xFFFFFFFF),
    foreground: Color(0xFF2B2118),
    muted: Color(0xFF7C6753),
    border: Color(0xFFE3D2BC),
    error: Color(0xFFD93025),
    brightness: Brightness.light,
  );

  /// Moca: oscuro, café tostado y caramelo.
  static const CyberHexPalette mocha = CyberHexPalette(
    id: CyberHexThemeId.mocha,
    background: Color(0xFF1B1410),
    surface: Color(0xFF261C16),
    surfaceHigh: Color(0xFF35261D),
    primary: Color(0xFF4A3326),
    secondary: Color(0xFF8A5A3B),
    accent: Color(0xFFD9A066),
    onAccent: Color(0xFF241505),
    foreground: Color(0xFFF4E8DC),
    muted: Color(0xFFB9A08A),
    border: Color(0xFF3E2C21),
    error: Color(0xFFFF7A6B),
    brightness: Brightness.dark,
  );

  /// Hielo: claro, azul glacial.
  static const CyberHexPalette ice = CyberHexPalette(
    id: CyberHexThemeId.ice,
    background: Color(0xFFF0F7FF),
    surface: Color(0xFFFFFFFF),
    surfaceHigh: Color(0xFFDCEEFF),
    primary: Color(0xFF0369A1),
    secondary: Color(0xFF0891B2),
    accent: Color(0xFF0284C7),
    onAccent: Color(0xFFFFFFFF),
    foreground: Color(0xFF0C2233),
    muted: Color(0xFF5C7A8E),
    border: Color(0xFFC9E4F7),
    error: Color(0xFFD93025),
    brightness: Brightness.light,
  );

  /// Vaporwave: violeta, cian y rosa neón.
  static const CyberHexPalette vaporwave = CyberHexPalette(
    id: CyberHexThemeId.vaporwave,
    background: Color(0xFF1A0B2E),
    surface: Color(0xFF251242),
    surfaceHigh: Color(0xFF351A5C),
    primary: Color(0xFF4C1D95),
    secondary: Color(0xFF06B6D4),
    accent: Color(0xFFFF71CE),
    onAccent: Color(0xFF2A0620),
    foreground: Color(0xFFF5EBFF),
    muted: Color(0xFFB49AD6),
    border: Color(0xFF3D2168),
    error: Color(0xFFFF6B81),
    brightness: Brightness.dark,
  );

  /// Terminal: negro y ámbar de fósforo, como un monitor viejo.
  static const CyberHexPalette terminal = CyberHexPalette(
    id: CyberHexThemeId.terminal,
    background: Color(0xFF0A0906),
    surface: Color(0xFF12100A),
    surfaceHigh: Color(0xFF1C1810),
    primary: Color(0xFF2A2314),
    secondary: Color(0xFF8A6A1F),
    accent: Color(0xFFFFB000),
    onAccent: Color(0xFF1A1200),
    foreground: Color(0xFFFFE9C2),
    muted: Color(0xFFBFA97A),
    border: Color(0xFF352C18),
    error: Color(0xFFFF5555),
    brightness: Brightness.dark,
  );

  /// Paleta de un tema.
  static CyberHexPalette of(CyberHexThemeId id) => switch (id) {
    CyberHexThemeId.neon => neon,
    CyberHexThemeId.amoled => amoled,
    CyberHexThemeId.light => light,
    CyberHexThemeId.materialYou => materialYou,
    CyberHexThemeId.cyberpunk => cyberpunk,
    CyberHexThemeId.aurora => aurora,
    CyberHexThemeId.soft => soft,
    CyberHexThemeId.ocean => ocean,
    CyberHexThemeId.sunset => sunset,
    CyberHexThemeId.forest => forest,
    CyberHexThemeId.midnight => midnight,
    CyberHexThemeId.sakura => sakura,
    CyberHexThemeId.gold => gold,
    CyberHexThemeId.graphite => graphite,
    CyberHexThemeId.nord => nord,
    CyberHexThemeId.dracula => dracula,
    CyberHexThemeId.gruvbox => gruvbox,
    CyberHexThemeId.rosePine => rosePine,
    CyberHexThemeId.monokai => monokai,
    CyberHexThemeId.lavender => lavender,
    CyberHexThemeId.mint => mint,
    CyberHexThemeId.peach => peach,
    CyberHexThemeId.volcano => volcano,
    CyberHexThemeId.royal => royal,
    CyberHexThemeId.candy => candy,
    CyberHexThemeId.matrix => matrix,
    CyberHexThemeId.latte => latte,
    CyberHexThemeId.mocha => mocha,
    CyberHexThemeId.ice => ice,
    CyberHexThemeId.vaporwave => vaporwave,
    CyberHexThemeId.terminal => terminal,
  };

  /// Negro o blanco según el brillo del acento (contraste legible).
  static Color _onColor(Color color) =>
      color.computeLuminance() > 0.55 ? const Color(0xFF101018) : Colors.white;

  @override
  String toString() => 'CyberHexPalette($label)';

  /// Las paletas no se interpolan: cambiar de tema es instantáneo, así que
  /// `lerp` devuelve una u otra según el lado del ecuador de la animación.
  @override
  CyberHexPalette copyWith() => this;

  @override
  CyberHexPalette lerp(covariant CyberHexPalette? other, double t) {
    // Cambiar de tema (o de claro a oscuro) es un salto: mezclar dos paletas
    // distintas daría colores turbios a mitad de la animación. En cambio, dentro
    // del mismo tema solo cambia el acento (el color que saca la carátula), y
    // ahí sí conviene interpolar para que el fondo no dé un salto de color.
    if (other == null || other.id != id) {
      return t < 0.5 ? this : (other ?? this);
    }
    return CyberHexPalette(
      id: id,
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceHigh: Color.lerp(surfaceHigh, other.surfaceHigh, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      secondary: Color.lerp(secondary, other.secondary, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      foreground: Color.lerp(foreground, other.foreground, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      border: Color.lerp(border, other.border, t)!,
      error: Color.lerp(error, other.error, t)!,
      brightness: t < 0.5 ? brightness : other.brightness,
    );
  }
}

/// Cómo se pinta la carátula en el reproductor.
enum CoverStyle {
  square('Cuadrada'),
  rounded('Redondeada'),
  spinningDisc('Disco giratorio'),
  fullBleed('A sangre');

  const CoverStyle(this.label);

  final String label;

  static CoverStyle fromName(String? name) {
    for (final style in CoverStyle.values) {
      if (style.name == name) return style;
    }
    return CoverStyle.spinningDisc;
  }
}

/// Estilo del reproductor, al estilo de Mochy («player styles»).
///
/// No cambia el motor ni los controles, solo cómo se reparten en pantalla:
/// la carátula puede reducirse, desaparecer o mandar en el fondo. Se cambia
/// manteniendo pulsado el reproductor (selector de estilos) o en Ajustes.
enum PlayerLayout {
  flagship('Flagship', 'Vidrio líquido y portada a sangre'),
  classic('Clásico', 'Portada y controles'),
  turntable('Tocadiscos', 'Vinilo girando'),
  ipod('iPod', 'Rueda clásica'),
  poster('Póster', 'Portada grande'),
  timeline('Línea de tiempo', 'Recorrido y tiempos'),
  lyrics('Letras', 'La letra al frente'),
  bedside('Nocturno', 'Reloj y mínimo'),
  video('Vídeo', 'Portada a pantalla'),
  minimal('Minimal', 'Carátula pequeña y controles compactos'),
  neon('Neón', 'Disco girando sobre cristal'),
  cinema('Cine', 'Portada amplia con espectro');

  const PlayerLayout(this.label, this.hint);

  final String label;
  final String hint;

  static PlayerLayout fromName(String? name) {
    for (final layout in PlayerLayout.values) {
      if (layout.name == name) return layout;
    }
    return PlayerLayout.flagship;
  }
}

/// Paleta del contexto, con la neón como red de seguridad.
///
/// Se resuelve por `Theme.of(context).extension<CyberHexPalette>()`, así que una
/// pantalla que no la consulte no se rompe: simplemente se ve neón.
CyberHexPalette paletteOf(BuildContext context) =>
    Theme.of(context).extension<CyberHexPalette>() ?? CyberHexPalette.neon;

/// Tema de Material construido a partir de una paleta.
///
/// Aquí vive la tipografía y el acabado común de los controles; el color de
/// cada pantalla sale de `paletteOf(context)`. Una pantalla nueva que use
/// `Text`/`FilledButton`/`TextField` ya se ve de la casa sin estilos propios.
ThemeData buildCyberHexThemed(CyberHexPalette palette) {
  final scheme = ColorScheme(
    brightness: palette.brightness,
    primary: palette.accent,
    onPrimary: palette.onAccent,
    secondary: palette.secondary,
    onSecondary: Colors.white,
    surface: palette.surface,
    onSurface: palette.foreground,
    error: palette.error,
    onError: Colors.white,
    outline: palette.border,
  );

  final base = ThemeData(
    useMaterial3: true,
    brightness: palette.brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: palette.background,
    fontFamily: 'Manrope',
  );

  final radius = BorderRadius.circular(8);
  final text = base.textTheme
      .copyWith(
        displayLarge: const TextStyle(
          fontFamily: 'Manrope',
          fontSize: 36,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.7,
          height: 1.15,
        ),
        displayMedium: const TextStyle(
          fontFamily: 'Manrope',
          fontSize: 28,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.5,
          height: 1.15,
        ),
        displaySmall: const TextStyle(
          fontFamily: 'Manrope',
          fontSize: 24,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
          height: 1.2,
        ),
        headlineMedium: const TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
          height: 1.25,
        ),
        headlineSmall: const TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
          height: 1.3,
        ),
        titleLarge: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
        titleMedium: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
        ),
        titleSmall: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        bodyLarge: const TextStyle(fontSize: 16, height: 1.5),
        bodyMedium: const TextStyle(fontSize: 14, height: 1.45),
        bodySmall: const TextStyle(fontSize: 12, height: 1.45),
        labelLarge: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.1,
        ),
        labelMedium: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.2,
        ),
        labelSmall: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.3,
        ),
      )
      .apply(bodyColor: palette.foreground, displayColor: palette.foreground);

  return base.copyWith(
    extensions: <ThemeExtension<dynamic>>[palette],
    textTheme: text,
    appBarTheme: AppBarTheme(
      backgroundColor: palette.background,
      surfaceTintColor: Colors.transparent,
      foregroundColor: palette.foreground,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: 'Manrope',
        fontSize: 18,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: palette.foreground,
      ),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: palette.accent,
      unselectedLabelColor: palette.muted,
      indicatorColor: palette.accent,
      indicatorSize: TabBarIndicatorSize.label,
      dividerColor: palette.border,
      labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      unselectedLabelStyle: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w500,
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: palette.surface,
      hintStyle: TextStyle(fontSize: 13, color: palette.muted),
      prefixIconColor: palette.muted,
      suffixIconColor: palette.muted,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: palette.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: palette.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: palette.accent, width: 1),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: palette.surface,
      selectedColor: palette.accent,
      disabledColor: palette.surfaceHigh,
      checkmarkColor: palette.onAccent,
      side: BorderSide(color: palette.border),
      shape: const StadiumBorder(),
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: palette.foreground,
      ),
      secondaryLabelStyle: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: palette.onAccent,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
    ),
    dividerTheme: DividerThemeData(
      color: palette.border,
      thickness: 1,
      space: 1,
    ),
    sliderTheme: base.sliderTheme.copyWith(
      activeTrackColor: palette.accent,
      inactiveTrackColor: palette.surfaceHigh,
      thumbColor: palette.accent,
      overlayColor: palette.accent.withValues(alpha: 0.14),
      trackHeight: 4,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
      valueIndicatorColor: palette.surfaceHigh,
      valueIndicatorTextStyle: TextStyle(
        color: palette.foreground,
        fontSize: 11,
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: palette.accent,
      linearTrackColor: palette.surfaceHigh,
      circularTrackColor: palette.surfaceHigh,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: palette.accent,
        foregroundColor: palette.onAccent,
        disabledBackgroundColor: palette.surfaceHigh,
        disabledForegroundColor: palette.muted,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.1,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: palette.foreground,
        side: BorderSide(color: palette.border),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: radius),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: palette.foreground,
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    ),
    listTileTheme: ListTileThemeData(
      textColor: palette.foreground,
      iconColor: palette.muted,
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: palette.foreground),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: palette.surfaceHigh,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: palette.border),
      ),
      textStyle: TextStyle(fontSize: 11, color: palette.foreground),
      waitDuration: const Duration(milliseconds: 450),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: palette.surfaceHigh,
      contentTextStyle: TextStyle(fontSize: 13, color: palette.foreground),
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: palette.border),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      dragHandleColor: palette.border,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: palette.border),
      ),
      titleTextStyle: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w700,
        color: palette.foreground,
      ),
      contentTextStyle: TextStyle(
        fontSize: 13,
        height: 1.45,
        color: palette.muted,
      ),
    ),
    cardTheme: CardThemeData(
      color: palette.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: palette.border),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? palette.onAccent
            : palette.muted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? palette.accent
            : palette.surfaceHigh,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? palette.accent
            : palette.border,
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? palette.accent
            : Colors.transparent,
      ),
      checkColor: WidgetStatePropertyAll(palette.onAccent),
      side: BorderSide(color: palette.border, width: 1.5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? palette.accent
            : palette.border,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? palette.accent
              : palette.surface,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? palette.onAccent
              : palette.foreground,
        ),
        side: WidgetStatePropertyAll(BorderSide(color: palette.border)),
        shape: const WidgetStatePropertyAll(StadiumBorder()),
      ),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStatePropertyAll(palette.border),
      radius: const Radius.circular(999),
      thickness: const WidgetStatePropertyAll(6),
    ),
  );
}
