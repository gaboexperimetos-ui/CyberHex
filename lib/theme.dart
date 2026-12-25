import 'package:material_ui/material_ui.dart';

const Color chBackground = Color(0xFF0F0F23);
const Color chSurface = Color(0xFF1B1B30);
const Color chSurfaceHigh = Color(0xFF27273B);
const Color chPrimary = Color(0xFF1E1B4B);
const Color chSecondary = Color(0xFF4338CA);
const Color chAccent = Color(0xFF22C55E);
const Color chOnAccent = Color(0xFF06210F);
const Color chForeground = Color(0xFFF8FAFC);
const Color chMuted = Color(0xFF94A3B8);
const Color chBorder = Color(0xFF312E81);
const Color chError = Color(0xFFEF4444);

const TextStyle chDisplay = TextStyle(
  fontFamily: 'Righteous',
  color: chForeground,
  letterSpacing: 1.5,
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
      // Se pide contraste suficiente *y* un brillo claro/oscuro de verdad: un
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

  /// Color legible sobre el acento (blanco/negro según luminosidad).
  static Color _onColor(Color color) =>
      color.computeLuminance() > 0.5 ? const Color(0xFF101010) : const Color(0xFFF2F2F2);

  @override
  CyberHexPalette copyWith({
    CyberHexThemeId? id,
    Color? background,
    Color? surface,
    Color? surfaceHigh,
    Color? primary,
    Color? secondary,
    Color? accent,
    Color? onAccent,
    Color? foreground,
    Color? muted,
    Color? border,
    Color? error,
    Brightness? brightness,
  }) => CyberHexPalette(
    id: id ?? this.id,
    background: background ?? this.background,
    surface: surface ?? this.surface,
    surfaceHigh: surfaceHigh ?? this.surfaceHigh,
    primary: primary ?? this.primary,
    secondary: secondary ?? this.secondary,
    accent: accent ?? this.accent,
    onAccent: onAccent ?? this.onAccent,
    foreground: foreground ?? this.foreground,
    muted: muted ?? this.muted,
    border: border ?? this.border,
    error: error ?? this.error,
    brightness: brightness ?? this.brightness,
  );

  @override
  CyberHexPalette lerp(ThemeExtension<CyberHexPalette>? other, double t) {
    if (other is! CyberHexPalette) return this;
    return CyberHexPalette(
      id: t < 0.5 ? id : other.id,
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
    background: Color(0xFF0D0D0D),
    surface: Color(0xFF161616),
    surfaceHigh: Color(0xFF1F1F1F),
    primary: Color(0xFF2A2A2A),
    secondary: Color(0xFF3D3D3D),
    accent: Color(0xFF888888),
    onAccent: Color(0xFF0D0D0D),
    foreground: Color(0xFFF0F0F0),
    muted: Color(0xFF9E9E9E),
    border: Color(0xFF2D2D2D),
    error: Color(0xFFFF6B6B),
    brightness: Brightness.dark,
  );

  /// Nord: azul nórdico frío.
  static const CyberHexPalette nord = CyberHexPalette(
    id: CyberHexThemeId.nord,
    background: Color(0xFF2E3440),
    surface: Color(0xFF3B4252),
    surfaceHigh: Color(0xFF434C5E),
    primary: Color(0xFF5E81AC),
    secondary: Color(0xFF81A1C1),
    accent: Color(0xFF88C0D0),
    onAccent: Color(0xFF2E3440),
    foreground: Color(0xFFECEFF4),
    muted: Color(0xFFD8DEE9),
    border: Color(0xFF4C566A),
    error: Color(0xFFBF616A),
    brightness: Brightness.dark,
  );

  /// Drácula: morado clásico.
  static const CyberHexPalette dracula = CyberHexPalette(
    id: CyberHexThemeId.dracula,
    background: Color(0xFF282A36),
    surface: Color(0xFF44475A),
    surfaceHigh: Color(0xFF6272A4),
    primary: Color(0xFFBD93F9),
    secondary: Color(0xFFFF79C6),
    accent: Color(0xFF50FA7B),
    onAccent: Color(0xFF282A36),
    foreground: Color(0xFFF8F8F2),
    muted: Color(0xFF9A9A9A),
    border: Color(0xFF5A5A5A),
    error: Color(0xFFFF5555),
    brightness: Brightness.dark,
  );

  /// Gruvbox: tierra cálida.
  static const CyberHexPalette gruvbox = CyberHexPalette(
    id: CyberHexThemeId.gruvbox,
    background: Color(0xFF1D2021),
    surface: Color(0xFF282828),
    surfaceHigh: Color(0xFF3C3836),
    primary: Color(0xFFD79921),
    secondary: Color(0xFFFE8019),
    accent: Color(0xFFB8BB26),
    onAccent: Color(0xFF1D2021),
    foreground: Color(0xFFEBDBB2),
    muted: Color(0xFF928374),
    border: Color(0xFF504945),
    error: Color(0xFFFB4934),
    brightness: Brightness.dark,
  );

  /// Rose Pine: pino y rosa.
  static const CyberHexPalette rosePine = CyberHexPalette(
    id: CyberHexThemeId.rosePine,
    background: Color(0xFF191724),
    surface: Color(0xFF1F1D2E),
    surfaceHigh: Color(0xFF26233A),
    primary: Color(0xFFEBBCBA),
    secondary: Color(0xFF31748F),
    accent: Color(0xFF9CCFD8),
    onAccent: Color(0xFF191724),
    foreground: Color(0xFFE0DEF4),
    muted: Color(0xFF6E6A86),
    border: Color(0xFF403D52),
    error: Color(0xFFEB6F92),
    brightness: Brightness.dark,
  );

  /// Monokai: clásico editor.
  static const CyberHexPalette monokai = CyberHexPalette(
    id: CyberHexThemeId.monokai,
    background: Color(0xFF272822),
    surface: Color(0xFF3E3D32),
    surfaceHigh: Color(0xFF49483E),
    primary: Color(0xFFF92672),
    secondary: Color(0xFFA6E22E),
    accent: Color(0xFF66D9EF),
    onAccent: Color(0xFF272822),
    foreground: Color(0xFFF8F8F2),
    muted: Color(0xFF75715E),
    border: Color(0xFF49483E),
    error: Color(0xFFF92672),
    brightness: Brightness.dark,
  );

  /// Lavanda: claro y floral.
  static const CyberHexPalette lavender = CyberHexPalette(
    id: CyberHexThemeId.lavender,
    background: Color(0xFFF3E8FF),
    surface: Color(0xFFFFFFFF),
    surfaceHigh: Color(0xFFE9D5FF),
    primary: Color(0xFF8B5CF6),
    secondary: Color(0xFFD946EF),
    accent: Color(0xFF8B5CF6),
    onAccent: Color(0xFFFFFFFF),
    foreground: Color(0xFF2E1065),
    muted: Color(0xFF7C3AED),
    border: Color(0xFFDDD6FE),
    error: Color(0xFFEF4444),
    brightness: Brightness.light,
  );

  /// Menta: fresco y limpio.
  static const CyberHexPalette mint = CyberHexPalette(
    id: CyberHexThemeId.mint,
    background: Color(0xFFECFDF5),
    surface: Color(0xFFFFFFFF),
    surfaceHigh: Color(0xFFD1FAE5),
    primary: Color(0xFF059669),
    secondary: Color(0xFF0D9488),
    accent: Color(0xFF10B981),
    onAccent: Color(0xFFFFFFFF),
    foreground: Color(0xFF064E3B),
    muted: Color(0xFF047857),
    border: Color(0xFFA7F3D0),
    error: Color(0xFFEF4444),
    brightness: Brightness.light,
  );

  /// Melocotón: cálido y suave.
  static const CyberHexPalette peach = CyberHexPalette(
    id: CyberHexThemeId.peach,
    background: Color(0xFFFFF1E6),
    surface: Color(0xFFFFFFFF),
    surfaceHigh: Color(0xFFFFE5D0),
    primary: Color(0xFFF97316),
    secondary: Color(0xFFFB923C),
    accent: Color(0xFFF97316),
    onAccent: Color(0xFFFFFFFF),
    foreground: Color(0xFF7C2D12),
    muted: Color(0xFFEA580C),
    border: Color(0xFFFFEDD5),
    error: Color(0xFFEF4444),
    brightness: Brightness.light,
  );

  /// Volcán: rojo oscuro intenso.
  static const CyberHexPalette volcano = CyberHexPalette(
    id: CyberHexThemeId.volcano,
    background: Color(0xFF1A0A0A),
    surface: Color(0xFF2C1111),
    surfaceHigh: Color(0xFF451A1A),
    primary: Color(0xFFB91C1C),
    secondary: Color(0xFFDC2626),
    accent: Color(0xFFEF4444),
    onAccent: Color(0xFFFFFFFF),
    foreground: Color(0xFFFEF2F2),
    muted: Color(0xFFFDAAAA),
    border: Color(0xFF7F1D1D),
    error: Color(0xFFFCA5A5),
    brightness: Brightness.dark,
  );

  /// Real: azul marino y oro.
  static const CyberHexPalette royal = CyberHexPalette(
    id: CyberHexThemeId.royal,
    background: Color(0xFF0B1020),
    surface: Color(0xFF141A30),
    surfaceHigh: Color(0xFF1E2746),
    primary: Color(0xFF1E40AF),
    secondary: Color(0xFFCA8A04),
    accent: Color(0xFFF59E0B),
    onAccent: Color(0xFF0B1020),
    foreground: Color(0xFFF1F5F9),
    muted: Color(0xFF94A3B8),
    border: Color(0xFF334155),
    error: Color(0xFFEF4444),
    brightness: Brightness.dark,
  );

  /// Caramelo: colores dulces.
  static const CyberHexPalette candy = CyberHexPalette(
    id: CyberHexThemeId.candy,
    background: Color(0xFFFCF0F5),
    surface: Color(0xFFFFFFFF),
    surfaceHigh: Color(0xFFFCE7F3),
    primary: Color(0xFFEC4899),
    secondary: Color(0xFFF472B6),
    accent: Color(0xFFF472B6),
    onAccent: Color(0xFFFFFFFF),
    foreground: Color(0xFF831843),
    muted: Color(0xFFDB2777),
    border: Color(0xFFFBCFE8),
    error: Color(0xFFEF4444),
    brightness: Brightness.light,
  );

  /// Matrix: verde terminal clásico.
  static const CyberHexPalette matrix = CyberHexPalette(
    id: CyberHexThemeId.matrix,
    background: Color(0xFF000D00),
    surface: Color(0xFF001A00),
    surfaceHigh: Color(0xFF002600),
    primary: Color(0xFF00FF41),
    secondary: Color(0xFF00CC33),
    accent: Color(0xFF00FF41),
    onAccent: Color(0xFF000D00),
    foreground: Color(0xFFB8F5B8),
    muted: Color(0xFF5FC55F),
    border: Color(0xFF003300),
    error: Color(0xFFFF3333),
    brightness: Brightness.dark,
  );

  /// Latte: café con leche (Catppuccin Latte).
  static const CyberHexPalette latte = CyberHexPalette(
    id: CyberHexThemeId.latte,
    background: Color(0xFFEFF1F5),
    surface: Color(0xFFFFFFFF),
    surfaceHigh: Color(0xFFE6E9EF),
    primary: Color(0xFFD20F39),
    secondary: Color(0xFFFE640B),
    accent: Color(0xFF40A02B),
    onAccent: Color(0xFFFFFFFF),
    foreground: Color(0xFF4C4F69),
    muted: Color(0xFF7287FD),
    border: Color(0xFFCCD0DA),
    error: Color(0xFFD20F39),
    brightness: Brightness.light,
  );

  /// Moca: café oscuro (Catppuccin Mocha).
  static const CyberHexPalette mocha = CyberHexPalette(
    id: CyberHexThemeId.mocha,
    background: Color(0xFF1E1E2E),
    surface: Color(0xFF313244),
    surfaceHigh: Color(0xFF45475A),
    primary: Color(0xFFF5E0DC),
    secondary: Color(0xFFF9E2AF),
    accent: Color(0xFFA6E3A1),
    onAccent: Color(0xFF1E1E2E),
    foreground: Color(0xFFCDD6F4),
    muted: Color(0xFF9399B2),
    border: Color(0xFF585B70),
    error: Color(0xFFF38BA8),
    brightness: Brightness.dark,
  );

  /// Hielo: azul glacial.
  static const CyberHexPalette ice = CyberHexPalette(
    id: CyberHexThemeId.ice,
    background: Color(0xFFE8F4FD),
    surface: Color(0xFFFFFFFF),
    surfaceHigh: Color(0xFFD6EAF8),
    primary: Color(0xFF0284C7),
    secondary: Color(0xFF0369A1),
    accent: Color(0xFF0EA5E9),
    onAccent: Color(0xFFFFFFFF),
    foreground: Color(0xFF0C4A6E),
    muted: Color(0xFF0369A1),
    border: Color(0xFFBAE6FD),
    error: Color(0xFFEF4444),
    brightness: Brightness.light,
  );

  /// Vaporwave: estética 80s.
  static const CyberHexPalette vaporwave = CyberHexPalette(
    id: CyberHexThemeId.vaporwave,
    background: Color(0xFF1A0A2E),
    surface: Color(0xFF2D1B4E),
    surfaceHigh: Color(0xFF422C6E),
    primary: Color(0xFFFF00FF),
    secondary: Color(0xFF00FFFF),
    accent: Color(0xFFFF6EC7),
    onAccent: Color(0xFF1A0A2E),
    foreground: Color(0xFFFFFFFF),
    muted: Color(0xFFB888D8),
    border: Color(0xFF5A3A7A),
    error: Color(0xFFFF0066),
    brightness: Brightness.dark,
  );

  /// Terminal: verde fósforo sobre negro.
  static const CyberHexPalette terminal = CyberHexPalette(
    id: CyberHexThemeId.terminal,
    background: Color(0xFF001000),
    surface: Color(0xFF002000),
    surfaceHigh: Color(0xFF003000),
    primary: Color(0xFF00FF00),
    secondary: Color(0xFF00CC00),
    accent: Color(0xFF00FF00),
    onAccent: Color(0xFF001000),
    foreground: Color(0xFF80FF80),
    muted: Color(0xFF40C040),
    border: Color(0xFF004000),
    error: Color(0xFFFF0000),
    brightness: Brightness.dark,
  );

  /// Paleta por ID de tema (compatibilidad con código previo).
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
}

/// Construye el [ThemeData] completo a partir de una [CyberHexPalette].
///
/// Mantiene la personalidad: fondo de marca, acento vivo, tipografía técnica
/// y componentes que no parecen Material genérico.
ThemeData buildCyberHexThemed(CyberHexPalette palette) {
  final isDark = palette.isDark;
  final colorScheme = ColorScheme(
    brightness: palette.brightness,
    primary: palette.accent,
    onPrimary: palette.onAccent,
    primaryContainer: palette.primary,
    onPrimaryContainer: palette.foreground,
    secondary: palette.secondary,
    onSecondary: palette.foreground,
    secondaryContainer: palette.surfaceHigh,
    onSecondaryContainer: palette.foreground,
    tertiary: palette.secondary,
    onTertiary: palette.foreground,
    tertiaryContainer: palette.surface,
    onTertiaryContainer: palette.foreground,
    error: palette.error,
    onError: palette.foreground,
    errorContainer: palette.surfaceHigh,
    onErrorContainer: palette.foreground,
    surface: palette.surface,
    onSurface: palette.foreground,
    surfaceContainerHighest: palette.surfaceHigh,
    onSurfaceVariant: palette.muted,
    outline: palette.border,
    outlineVariant: palette.border.withValues(alpha: 0.5),
    shadow: Colors.black,
    scrim: Colors.black54,
    inverseSurface: palette.foreground,
    onInverseSurface: palette.background,
    inversePrimary: palette.accent,
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: palette.background,
    canvasColor: palette.background,
    fontFamily: 'Poppins',
    extensions: <ThemeExtension<dynamic>>[palette],
    textTheme: TextTheme(
      displayLarge: TextStyle(
        fontFamily: 'Righteous',
        fontSize: 57,
        fontWeight: FontWeight.w400,
        letterSpacing: -0.25,
        color: palette.foreground,
      ),
      displayMedium: TextStyle(
        fontFamily: 'Righteous',
        fontSize: 45,
        fontWeight: FontWeight.w400,
        color: palette.foreground,
      ),
      displaySmall: TextStyle(
        fontFamily: 'Righteous',
        fontSize: 36,
        fontWeight: FontWeight.w400,
        color: palette.foreground,
      ),
      headlineLarge: TextStyle(
        fontFamily: 'Poppins',
        fontSize: 32,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
        color: palette.foreground,
      ),
      headlineMedium: TextStyle(
        fontFamily: 'Poppins',
        fontSize: 28,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
        color: palette.foreground,
      ),
      headlineSmall: TextStyle(
        fontFamily: 'Poppins',
        fontSize: 24,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
        color: palette.foreground,
      ),
      titleLarge: TextStyle(
        fontFamily: 'Poppins',
        fontSize: 22,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
        color: palette.foreground,
      ),
      titleMedium: TextStyle(
        fontFamily: 'Poppins',
        fontSize: 16,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.15,
        color: palette.foreground,
      ),
      titleSmall: TextStyle(
        fontFamily: 'Poppins',
        fontSize: 14,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.1,
        color: palette.muted,
      ),
      bodyLarge: TextStyle(
        fontFamily: 'Poppins',
        fontSize: 16,
        fontWeight: FontWeight.w400,
        letterSpacing: 0.5,
        color: palette.foreground,
      ),
      bodyMedium: TextStyle(
        fontFamily: 'Poppins',
        fontSize: 14,
        fontWeight: FontWeight.w400,
        letterSpacing: 0.25,
        color: palette.foreground,
      ),
      bodySmall: TextStyle(
        fontFamily: 'Poppins',
        fontSize: 12,
        fontWeight: FontWeight.w400,
        letterSpacing: 0.4,
        color: palette.muted,
      ),
      labelLarge: TextStyle(
        fontFamily: 'Poppins',
        fontSize: 14,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.1,
        color: palette.onAccent,
      ),
      labelMedium: TextStyle(
        fontFamily: 'Poppins',
        fontSize: 12,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.5,
        color: palette.muted,
      ),
      labelSmall: TextStyle(
        fontFamily: 'Poppins',
        fontSize: 11,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.5,
        color: palette.muted,
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: palette.surface,
      foregroundColor: palette.foreground,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: true,
      titleTextStyle: TextStyle(
        fontFamily: 'Righteous',
        fontSize: 20,
        color: palette.foreground,
        letterSpacing: 1,
      ),
    ),
    cardTheme: CardThemeData(
      color: palette.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: palette.border.withValues(alpha: 0.28)),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: palette.accent,
        foregroundColor: palette.onAccent,
        elevation: 0,
        shadowColor: Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(
          fontFamily: 'Poppins',
          fontWeight: FontWeight.w600,
          fontSize: 14,
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: palette.accent,
        foregroundColor: palette.onAccent,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(
          fontFamily: 'Poppins',
          fontWeight: FontWeight.w600,
          fontSize: 14,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: palette.accent,
        side: BorderSide(color: palette.accent, width: 1.5),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(
          fontFamily: 'Poppins',
          fontWeight: FontWeight.w600,
          fontSize: 14,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: palette.accent,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(
          fontFamily: 'Poppins',
          fontWeight: FontWeight.w500,
          fontSize: 14,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: palette.surfaceHigh,
      labelStyle: TextStyle(color: palette.muted, fontFamily: 'Poppins'),
      hintStyle: TextStyle(color: palette.muted.withValues(alpha: 0.6), fontFamily: 'Poppins'),
      prefixIconColor: palette.muted,
      suffixIconColor: palette.muted,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: palette.border.withValues(alpha: 0.28)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: palette.border.withValues(alpha: 0.28)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: palette.accent, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: palette.error, width: 1.5),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: palette.error, width: 2),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: palette.accent,
      inactiveTrackColor: palette.border.withValues(alpha: 0.28),
      thumbColor: palette.accent,
      overlayColor: palette.accent.withValues(alpha: 0.12),
      valueIndicatorColor: palette.accent,
      valueIndicatorTextStyle: TextStyle(
        color: palette.onAccent,
        fontFamily: 'monospace',
        fontSize: 11,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
      trackHeight: 4,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 10),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 24),
    ),
    dividerTheme: DividerThemeData(
      color: palette.border.withValues(alpha: 0.28),
      thickness: 1,
      space: 1,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: palette.surfaceHigh,
      labelStyle: TextStyle(color: palette.foreground, fontFamily: 'Poppins'),
      secondaryLabelStyle: TextStyle(color: palette.onAccent, fontFamily: 'Poppins'),
      selectedColor: palette.accent.withValues(alpha: 0.16),
      checkmarkColor: palette.accent,
      side: BorderSide(color: palette.border.withValues(alpha: 0.28)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: palette.border.withValues(alpha: 0.28)),
      ),
      titleTextStyle: TextStyle(
        fontFamily: 'Poppins',
        fontSize: 20,
        fontWeight: FontWeight.w600,
        color: palette.foreground,
      ),
      contentTextStyle: TextStyle(
        fontFamily: 'Poppins',
        fontSize: 14,
        color: palette.foreground,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(color: palette.border.withValues(alpha: 0.28)),
      ),
      modalBackgroundColor: palette.surface,
      modalBarrierColor: Colors.black87,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      indicatorColor: palette.accent.withValues(alpha: 0.16),
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return TextStyle(
            fontFamily: 'Poppins',
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: palette.accent,
          );
        }
        return TextStyle(
          fontFamily: 'Poppins',
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: palette.muted,
        );
      }),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: palette.accent,
      unselectedLabelColor: palette.muted,
      indicator: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: palette.accent, width: 3),
        ),
      ),
      labelStyle: const TextStyle(
        fontFamily: 'Poppins',
        fontWeight: FontWeight.w600,
        fontSize: 13,
      ),
      unselectedLabelStyle: const TextStyle(
        fontFamily: 'Poppins',
        fontWeight: FontWeight.w500,
        fontSize: 13,
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: palette.accent,
      linearTrackColor: palette.border.withValues(alpha: 0.28),
      circularTrackColor: palette.border.withValues(alpha: 0.28),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: palette.surfaceHigh,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: palette.border.withValues(alpha: 0.28)),
      ),
      textStyle: TextStyle(
        fontFamily: 'Poppins',
        fontSize: 12,
        color: palette.foreground,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: palette.surfaceHigh,
      contentTextStyle: TextStyle(fontFamily: 'Poppins', color: palette.foreground),
      actionTextColor: palette.accent,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: palette.border.withValues(alpha: 0.28)),
      ),
    ),
    listTileTheme: ListTileThemeData(
      tileColor: Colors.transparent,
      selectedTileColor: palette.accent.withValues(alpha: 0.1),
      iconColor: palette.muted,
      textColor: palette.foreground,
      titleTextStyle: TextStyle(
        fontFamily: 'Poppins',
        fontSize: 16,
        fontWeight: FontWeight.w500,
        color: palette.foreground,
      ),
      subtitleTextStyle: TextStyle(
        fontFamily: 'Poppins',
        fontSize: 13,
        color: palette.muted,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: palette.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: palette.border.withValues(alpha: 0.28)),
      ),
      textStyle: TextStyle(fontFamily: 'Poppins', color: palette.foreground),
    ),
  );
}

/// Estilo de carátula en el reproductor.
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

/// Acceso rápido a la paleta del tema actual.
CyberHexPalette paletteOf(BuildContext context) =>
    Theme.of(context).extension<CyberHexPalette>() ?? CyberHexPalette.neon;