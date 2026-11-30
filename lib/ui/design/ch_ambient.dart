import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../theme.dart';
import '../hex_grid.dart';
import '../kit/ch_kit.dart';

/// Fondo atmosférico de la app.
///
/// Namida construye cada pantalla sobre un papel pintado que cambia con la
/// carátula; aquí se hace lo mismo con el acento del tema: un degradado base,
/// dos halos de color y una viñeta que hunde los bordes. La rejilla hexagonal
/// queda muy por debajo del contenido para dar textura sin competir.
///
/// Los halos derivan muy despacio para que la pantalla no se sienta congelada.
/// El movimiento está pensado para no gastar batería: solo se traslada una capa
/// ya rasterizada (`RepaintBoundary` + `Transform.translate`, sin repintar el
/// degradado), corre a ~8 fps en vez de 60 y se detiene cuando la app pasa a
/// segundo plano, cuando el sistema pide menos animación o durante las pruebas.
class ChAmbient extends StatefulWidget {
  const ChAmbient({
    super.key,
    required this.palette,
    required this.child,
    this.grid = true,
    this.intensity = 1,
  });

  final CyberHexPalette palette;
  final Widget child;
  final bool grid;

  /// 0 = fondo plano, 1 = halos a plena potencia.
  final double intensity;

  @override
  State<ChAmbient> createState() => _ChAmbientState();
}

class _ChAmbientState extends State<ChAmbient> with WidgetsBindingObserver {
  /// Un tic cada 120 ms basta para una deriva de un minuto: a 8 fps el ojo no
  /// distingue el salto y se evitan 52 vsyncs por segundo solo por el fondo.
  static const Duration _interval = Duration(milliseconds: 120);
  static const double _periodSeconds = 42;

  final ValueNotifier<double> _phase = ValueNotifier<double>(0);
  Timer? _timer;
  bool _resumed = true;
  bool _reduceMotion = false;

  /// En `flutter test` el reloj es falso y un temporizador periódico impediría
  /// que `pumpAndSettle` termine. Fuera de las pruebas el fondo sí se mueve.
  bool get _isTest {
    final value = Platform.environment['FLUTTER_TEST'];
    return value != null && value != 'false';
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    _sync();
  }

  void _sync() {
    final shouldRun = _resumed && !_reduceMotion && !_isTest;
    if (shouldRun) {
      _timer ??= Timer.periodic(_interval, (_) => _tick());
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  void _tick() {
    final step = _interval.inMilliseconds / (_periodSeconds * 1000);
    _phase.value = (_phase.value + step) % 1;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final dark = palette.isDark;
    final glow = (dark ? 0.30 : 0.16) * widget.intensity;
    final secondaryGlow = (dark ? 0.18 : 0.10) * widget.intensity;
    final accentHalo = RepaintBoundary(
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              colors: <Color>[
                palette.accent.withValues(alpha: glow),
                palette.accent.withValues(alpha: 0),
              ],
            ),
          ),
        ),
      ),
    );
    final secondaryHalo = RepaintBoundary(
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              colors: <Color>[
                palette.secondary.withValues(alpha: secondaryGlow),
                palette.secondary.withValues(alpha: 0),
              ],
            ),
          ),
        ),
      ),
    );
    final primaryHalo = RepaintBoundary(
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              colors: <Color>[
                palette.primary.withValues(alpha: glow * 0.8),
                palette.primary.withValues(alpha: 0),
              ],
            ),
          ),
        ),
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        ColoredBox(color: palette.background),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[
                Color.lerp(palette.background, palette.primary, 0.42)!,
                palette.background,
                Color.lerp(palette.background, palette.secondary, 0.10)!,
              ],
              stops: const <double>[0, 0.46, 1],
            ),
          ),
        ),
        // Halo del acento arriba a la izquierda: el foco de luz de la portada.
        Positioned(
          left: -220,
          top: -260,
          width: 720,
          height: 720,
          child: _DriftHalo(
            phase: _phase,
            amplitudeX: 38,
            amplitudeY: 30,
            child: accentHalo,
          ),
        ),
        // Segundo halo, del color secundario, abajo a la derecha.
        Positioned(
          right: -260,
          bottom: -320,
          width: 780,
          height: 780,
          child: _DriftHalo(
            phase: _phase,
            amplitudeX: 44,
            amplitudeY: 34,
            offset: 0.5,
            child: secondaryHalo,
          ),
        ),
        // Tercer halo, pequeño y alto a la derecha: da profundidad y evita que
        // el degradado se lea como un plano liso.
        Positioned(
          right: -140,
          top: -180,
          width: 460,
          height: 460,
          child: _DriftHalo(
            phase: _phase,
            amplitudeX: 26,
            amplitudeY: 22,
            offset: 0.25,
            child: primaryHalo,
          ),
        ),
        // Brillo diagonal muy sutil: simula una lámina de cristal.
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[
                  Colors.white.withValues(alpha: dark ? 0.035 : 0.05),
                  Colors.white.withValues(alpha: 0),
                ],
                stops: const <double>[0, 0.55],
              ),
            ),
          ),
        ),
        if (widget.grid) HexGridBackground(palette: palette),
        // Viñeta: oscurece los bordes para que el contenido flote.
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                radius: 1.15,
                colors: <Color>[
                  Colors.transparent,
                  palette.background.withValues(alpha: dark ? 0.55 : 0.18),
                ],
                stops: const <double>[0.55, 1],
              ),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

/// Traslada un halo ya pintado sobre una órbita mínima.
///
/// `Transform.translate` mueve la capa en la GPU: no vuelve a rasterizar el
/// degradado ni marca el resto de la pantalla para repintar.
class _DriftHalo extends StatelessWidget {
  const _DriftHalo({
    required this.phase,
    required this.child,
    this.amplitudeX = 20,
    this.amplitudeY = 16,
    this.offset = 0,
  });

  final ValueNotifier<double> phase;
  final Widget child;
  final double amplitudeX;
  final double amplitudeY;
  final double offset;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: phase,
      child: child,
      builder: (context, child) {
        final angle = (phase.value + offset) * 2 * math.pi;
        return Transform.translate(
          offset: Offset(
            math.sin(angle) * amplitudeX,
            (math.cos(angle) - 1) * amplitudeY,
          ),
          child: child,
        );
      },
    );
  }
}

/// Panel de cristal: desenfoca lo que hay detrás y lo tiñe con la superficie.
///
/// Se usa para el mini-reproductor y para las piezas que deben leerse como
/// «encima» del fondo (hero, rail). El borde superior claro simula el canto de
/// una lámina de vidrio; el resto es sombra, no una caja gris.
class ChGlass extends StatelessWidget {
  const ChGlass({
    super.key,
    required this.child,
    this.radius = ChRadius.lg,
    this.padding = EdgeInsets.zero,
    this.blur = 18,
    this.tint,
    this.onTap,
    this.borderOpacity = 0.5,
    this.elevated = true,
    this.clip = true,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final double blur;
  final Color? tint;
  final VoidCallback? onTap;
  final double borderOpacity;
  final bool elevated;
  final bool clip;

  @override
  Widget build(BuildContext context) {
    final palette = paletteOf(context);
    final base = tint ?? palette.surface;
    final decoration = BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[
          Color.lerp(base, palette.surfaceHigh, 0.55)!.withValues(alpha: 0.88),
          base.withValues(alpha: 0.78),
          Color.lerp(base, palette.primary, 0.25)!.withValues(alpha: 0.82),
        ],
      ),
      border: Border.all(
        color: palette.foreground.withValues(alpha: 0.07 * borderOpacity * 2),
      ),
      boxShadow: elevated
          ? <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(
                  alpha: palette.isDark ? 0.34 : 0.08,
                ),
                blurRadius: 30,
                offset: const Offset(0, 14),
              ),
            ]
          : null,
    );
    final content = Padding(padding: padding, child: child);
    final glass = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: DecoratedBox(decoration: decoration, child: content),
      ),
    );
    if (onTap == null) return glass;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        child: glass,
      ),
    );
  }
}

/// Cabecera editorial: ceja, titular grande y línea de contexto.
///
/// Es el patrón de Namida para abrir una pantalla: una etiqueta pequeña en
/// mayúsculas, un titular que ocupa el ancho y una línea de datos en
/// monoespaciada. Nada de barras de aplicación con el título centrado.
class ChEditorialHeader extends StatelessWidget {
  const ChEditorialHeader({
    super.key,
    required this.eyebrow,
    required this.title,
    required this.palette,
    this.subtitle,
    this.trailing,
    this.titleSize = 34,
    this.gradientTitle = true,
  });

  final String eyebrow;
  final String title;
  final CyberHexPalette palette;
  final String? subtitle;
  final Widget? trailing;
  final double titleSize;
  final bool gradientTitle;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontFamily: 'Righteous',
      fontSize: titleSize,
      letterSpacing: 0.2,
      height: 1.02,
      color: palette.foreground,
    );
    Widget heading = Text(
      title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    if (gradientTitle) {
      heading = ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (Rect bounds) => LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            palette.foreground,
            Color.lerp(palette.foreground, palette.accent, 0.55)!,
            palette.accent,
          ],
          stops: const <double>[0, 0.62, 1],
        ).createShader(bounds),
        child: heading,
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(width: 18, height: 2, color: palette.accent),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      eyebrow.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: chEyebrow(
                        palette,
                        size: 9.5,
                        color: palette.accent,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              heading,
              if (subtitle != null && subtitle!.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: chMono(palette, size: 10.5),
                ),
              ],
            ],
          ),
        ),
        if (trailing != null) ...<Widget>[
          const SizedBox(width: ChSpace.md),
          trailing!,
        ],
      ],
    );
  }
}

/// Armazón de una página de primer nivel: fondo atmosférico, cabecera
/// editorial y cuerpo, con el ancho máximo opcional.
class ChPageScaffold extends StatelessWidget {
  const ChPageScaffold({
    super.key,
    required this.title,
    required this.body,
    this.eyebrow = 'CyberHex',
    this.subtitle,
    this.actions = const <Widget>[],
    this.leading,
    this.maxWidth,
    this.titleSize = 30,
  });

  final String title;
  final Widget body;
  final String eyebrow;
  final String? subtitle;
  final List<Widget> actions;
  final Widget? leading;
  final double? maxWidth;
  final double titleSize;

  @override
  Widget build(BuildContext context) {
    final palette = paletteOf(context);
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final pad = wide ? 28.0 : 16.0;
    final trailing = actions.isEmpty
        ? null
        : Row(mainAxisSize: MainAxisSize.min, children: actions);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ChAmbient(
        palette: palette,
        child: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: EdgeInsets.fromLTRB(pad, 14, pad, 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    if (leading != null) ...<Widget>[
                      leading!,
                      const SizedBox(width: ChSpace.md),
                    ],
                    Expanded(
                      child: ChEditorialHeader(
                        eyebrow: eyebrow,
                        title: title,
                        palette: palette,
                        subtitle: subtitle,
                        trailing: trailing,
                        titleSize: titleSize,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: maxWidth == null
                    ? body
                    : ChContent(maxWidth: maxWidth!, child: body),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
