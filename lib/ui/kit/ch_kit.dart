import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../../theme.dart';
import '../hex_cover.dart';

/// Respuesta háptica de la casa: un clic suave al tocar un control vivo.
///
/// Se nota en el móvil (el Redmi vibra al cambiar de pista o pestaña) y en el
/// escritorio no hace nada. Nunca lanza: si la plataforma no la soporta, se
/// ignora.
void chHaptic() {
  HapticFeedback.selectionClick();
}

/// Sistema visual de CyberHex.
///
/// Las pantallas no inventan estilos: todo sale de aquí. La regla de la casa
/// es una sola: **el acento marca lo vivo** (lo que suena, lo que se toca, lo
/// que está activo); el resto se resuelve con tono, no con bordes.
abstract final class ChSpace {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 18;
  static const double xl = 26;
  static const double xxl = 38;
}

abstract final class ChRadius {
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double pill = 999;
}

/// Etiqueta pequeña de sección o de estado.
TextStyle chEyebrow(
  CyberHexPalette palette, {
  Color? color,
  double size = 10.5,
}) => TextStyle(
  fontFamily: 'Manrope',
  fontSize: size,
  fontWeight: FontWeight.w600,
  letterSpacing: 1.2,
  height: 1.2,
  color: color ?? palette.muted,
);

/// Dato técnico: tiempos, conteos, formatos y rutas.
///
/// La monoespaciada es parte de la personalidad: la app presume de motor
/// propio y de leer bytes, así que los números se leen como instrumentación.
TextStyle chMono(
  CyberHexPalette palette, {
  Color? color,
  double size = 11,
  FontWeight weight = FontWeight.w500,
  double letterSpacing = 0.3,
}) => TextStyle(
  fontFamily: 'monospace',
  fontFamilyFallback: const <String>['Roboto Mono', 'DejaVu Sans Mono'],
  fontSize: size,
  fontWeight: weight,
  letterSpacing: letterSpacing,
  height: 1.25,
  color: color ?? palette.muted,
  fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
);

/// Título de contenido (pista, álbum, pantalla).
TextStyle chTitle(
  CyberHexPalette palette, {
  double size = 22,
  FontWeight weight = FontWeight.w600,
  Color? color,
  double letterSpacing = -0.3,
}) => TextStyle(
  fontFamily: 'Manrope',
  fontSize: size,
  fontWeight: weight,
  letterSpacing: letterSpacing,
  height: 1.16,
  color: color ?? palette.foreground,
);

/// Marca de la casa: ecualizador de barras y el nombre «CyberHex».
class ChLogo extends StatelessWidget {
  const ChLogo({super.key, required this.palette, this.scale = 1});

  final CyberHexPalette palette;
  final double scale;

  static const List<double> _bars = <double>[0.38, 0.68, 1, 0.58, 0.30];

  @override
  Widget build(BuildContext context) {
    final height = 26 * scale;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SizedBox(
          height: height,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              for (var i = 0; i < _bars.length; i++) ...<Widget>[
                if (i > 0) SizedBox(width: 2.6 * scale),
                Container(
                  width: 3.2 * scale,
                  height: height * _bars[i],
                  decoration: BoxDecoration(
                    color: palette.accent,
                    borderRadius: BorderRadius.circular(2 * scale),
                  ),
                ),
              ],
            ],
          ),
        ),
        SizedBox(width: 9 * scale),
        Text(
          'CyberHex',
          style: TextStyle(
            fontFamily: 'Manrope',
            fontSize: 24 * scale,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.6,
            height: 1,
            color: palette.foreground,
          ),
        ),
      ],
    );
  }
}

/// Superficie base: un solo tono con una luz superior y un borde apenas
/// insinuado. Evita el patrón «tarjeta con tarjeta dentro».
class ChSurface extends StatelessWidget {
  const ChSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(ChSpace.lg),
    this.radius = ChRadius.lg,
    this.color,
    this.gradient,
    this.onTap,
    this.elevated = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? color;
  final Gradient? gradient;
  final VoidCallback? onTap;
  final bool elevated;

  @override
  Widget build(BuildContext context) {
    final palette = paletteOf(context);
    final base = color ?? palette.surface;
    final decoration = BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      color: base,
      border: Border.all(color: palette.border),
    );
    final content = Padding(
      padding: padding,
      child: Material(type: MaterialType.transparency, child: child),
    );
    if (onTap == null) {
      return DecoratedBox(decoration: decoration, child: content);
    }
    return Material(
      type: MaterialType.transparency,
      child: Ink(
        decoration: decoration,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(radius),
          child: content,
        ),
      ),
    );
  }
}

/// Zona tocable que se encoge un 3 % al pulsarla.
///
/// Es el único «efecto» de la app además del resaltado de Material: suficiente
/// para que el dedo sienta la pieza, corto para no estorbar.
class ChPressable extends StatefulWidget {
  const ChPressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.radius = ChRadius.md,
    this.semanticLabel,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double radius;
  final String? semanticLabel;

  @override
  State<ChPressable> createState() => _ChPressableState();
}

class _ChPressableState extends State<ChPressable> {
  bool _pressed = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final scale = _pressed ? 0.97 : (_hovered && enabled ? 1.012 : 1.0);
    return Semantics(
      button: enabled,
      label: widget.semanticLabel,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) {
          if (enabled && !reduceMotion && mounted) {
            setState(() => _hovered = true);
          }
        },
        onExit: (_) {
          if (_hovered && mounted) setState(() => _hovered = false);
        },
        child: AnimatedScale(
          scale: scale,
          duration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: widget.onTap,
              onLongPress: widget.onLongPress,
              onHighlightChanged: enabled
                  ? (value) {
                      if (mounted) setState(() => _pressed = value);
                    }
                  : null,
              borderRadius: BorderRadius.circular(widget.radius),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Centra el contenido y le pone un ancho máximo legible en pantallas anchas.
///
/// En móvil no cambia nada (el máximo es mayor que la pantalla); en escritorio
/// evita que las filas y los interruptores se separen a lo largo de un metro de
/// cristal.
class ChContent extends StatelessWidget {
  const ChContent({
    super.key,
    required this.child,
    this.maxWidth = 920,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final double maxWidth;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Encabezado de sección: pestaña de acento, título y acción opcional.
class ChSectionHeader extends StatelessWidget {
  const ChSectionHeader(
    this.label, {
    super.key,
    required this.palette,
    this.onAction,
    this.actionLabel = 'Ver todo',
    this.count,
  });

  final String label;
  final CyberHexPalette palette;
  final VoidCallback? onAction;
  final String actionLabel;
  final int? count;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: Row(
            children: <Widget>[
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: chTitle(
                    palette,
                    size: 16.5,
                    weight: FontWeight.w700,
                    letterSpacing: -0.35,
                  ),
                ),
              ),
              if (count != null) ...<Widget>[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: palette.surfaceHigh,
                    borderRadius: BorderRadius.circular(ChRadius.pill),
                  ),
                  child: Text(
                    count.toString(),
                    style: chMono(
                      palette,
                      size: 9.5,
                      weight: FontWeight.w600,
                      color: palette.muted,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (onAction != null)
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              foregroundColor: palette.accent,
              padding: const EdgeInsets.symmetric(horizontal: ChSpace.sm),
              minimumSize: const Size(0, 30),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  actionLabel,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: palette.accent,
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 16,
                  color: palette.accent,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Cabecera de hoja inferior: sello hexagonal, título, subtítulo y una acción
/// opcional. Todas las hojas que se abren desde abajo la usan para que el
/// mismo gesto se vea igual en toda la app.
class ChSheetHeader extends StatelessWidget {
  const ChSheetHeader({
    super.key,
    required this.icon,
    required this.title,
    required this.palette,
    this.subtitle,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final CyberHexPalette palette;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final hint = subtitle;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        ChHexBadge(icon: icon, palette: palette, size: 40),
        const SizedBox(width: ChSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: chTitle(palette, size: 16.5),
              ),
              if (hint != null && hint.isNotEmpty) ...<Widget>[
                const SizedBox(height: 2),
                Text(
                  hint,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.35,
                    color: palette.muted,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (trailing != null) ...<Widget>[
          const SizedBox(width: ChSpace.sm),
          trailing!,
        ],
      ],
    );
  }
}

/// Línea de 1 px para separar sin dibujar cajas.
class ChHairline extends StatelessWidget {
  const ChHairline({
    super.key,
    required this.palette,
    this.indent = 0,
    this.opacity = 0.35,
  });

  final CyberHexPalette palette;
  final double indent;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 1,
      margin: EdgeInsets.only(left: indent),
      color: palette.border,
    );
  }
}

/// Icono simple de la marca: sin fondo ni borde, acento cuando está vivo.
class ChHexBadge extends StatelessWidget {
  const ChHexBadge({
    super.key,
    required this.icon,
    required this.palette,
    this.size = 44,
    this.color,
    this.muted = false,
  });

  final IconData icon;
  final CyberHexPalette palette;
  final double size;
  final Color? color;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final tint = color ?? (muted ? palette.muted : palette.accent);
    return SizedBox(
      width: size,
      height: size,
      child: Center(
        child: Icon(icon, size: size * 0.5, color: tint),
      ),
    );
  }
}

/// Sello de la marca CyberHex: cuadrado plano con borde de acento y el
/// triángulo de reproducción. Sin cristal, degradados ni anillos.
class CyberHexMark extends StatelessWidget {
  const CyberHexMark({super.key, required this.palette, this.size = 44});

  final CyberHexPalette palette;
  final double size;

  @override
  Widget build(BuildContext context) {
    final accent = palette.accent;
    return SizedBox(
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * 0.22),
          color: palette.surfaceHigh,
          border: Border.all(color: accent, width: 1.5),
        ),
        child: Center(
          child: Icon(
            Icons.play_arrow_rounded,
            size: size * 0.5,
            color: accent,
          ),
        ),
      ),
    );
  }
}

/// Botón de icono con estado: el acento sólo aparece cuando está encendido.
class ChToggleIcon extends StatelessWidget {
  const ChToggleIcon({
    super.key,
    required this.icon,
    required this.active,
    required this.tooltip,
    required this.onPressed,
    this.size = 21,
  });

  final IconData icon;
  final bool active;
  final String tooltip;
  final VoidCallback onPressed;
  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = paletteOf(context);
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: onPressed,
        radius: 24,
        child: SizedBox(
          width: 42,
          height: 42,
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              Icon(
                icon,
                size: size,
                color: active ? palette.accent : palette.muted,
              ),
              if (active)
                Positioned(
                  bottom: 6,
                  child: Container(
                    width: 4,
                    height: 4,
                    decoration: BoxDecoration(
                      color: palette.accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Botón principal de reproducción, con halo del acento.
class ChPlayButton extends StatelessWidget {
  const ChPlayButton({
    super.key,
    required this.playing,
    required this.busy,
    required this.onPressed,
    this.size = 72,
  });

  final bool playing;
  final bool busy;
  final VoidCallback? onPressed;
  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = paletteOf(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Tooltip(
      message: playing ? 'Pausa' : 'Reproducir',
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            SizedBox(
              width: size,
              height: size,
              child: FilledButton(
                onPressed: onPressed,
                style: FilledButton.styleFrom(
                  shape: const CircleBorder(),
                  backgroundColor: palette.accent,
                  foregroundColor: palette.onAccent,
                  disabledBackgroundColor: palette.surfaceHigh,
                  disabledForegroundColor: palette.muted,
                  padding: EdgeInsets.zero,
                ),
                child: busy
                    ? SizedBox(
                        width: size * 0.32,
                        height: size * 0.32,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: palette.onAccent,
                        ),
                      )
                    : AnimatedSwitcher(
                        duration: reduceMotion
                            ? Duration.zero
                            : const Duration(milliseconds: 160),
                        transitionBuilder: (child, animation) =>
                            ScaleTransition(
                              scale: Tween<double>(begin: 0.72, end: 1).animate(
                                CurvedAnimation(
                                  parent: animation,
                                  curve: Curves.easeOutBack,
                                ),
                              ),
                              child: FadeTransition(
                                opacity: animation,
                                child: child,
                              ),
                            ),
                        child: Icon(
                          playing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          key: ValueKey<bool>(playing),
                          size: size * 0.52,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Carátula de una pista: bytes reales, o el hexágono generado de la marca.
class ChCoverThumb extends StatelessWidget {
  const ChCoverThumb({
    super.key,
    required this.seed,
    required this.palette,
    this.cover,
    this.coverPath,
    this.size = 48,
    this.radius = ChRadius.sm,
  });

  final String seed;
  final CyberHexPalette palette;
  final Uint8List? cover;

  /// Portada ya descargada en disco (se usa si [cover] es null).
  final String? coverPath;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final image = cover;
    Widget art;
    if (image != null && image.isNotEmpty) {
      art = ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.memory(
          image,
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          cacheWidth: (size * 2.4).round(),
          errorBuilder: (_, _, _) => _fallback(),
        ),
      );
    } else if (coverPath != null && coverPath!.isNotEmpty) {
      art = ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.file(
          File(coverPath!),
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          cacheWidth: (size * 2.4).round(),
          errorBuilder: (_, _, _) => _fallback(),
        ),
      );
    } else {
      art = HexCover(seed: seed, palette: palette, size: size);
    }
    return SizedBox(
      width: size,
      height: size,
      child: ClipRRect(borderRadius: BorderRadius.circular(radius), child: art),
    );
  }

  Widget _fallback() {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        color: palette.surfaceHigh,
        border: Border.all(color: palette.border),
      ),
      child: Icon(
        Icons.album_rounded,
        size: size * 0.42,
        color: palette.accent,
      ),
    );
  }
}

/// Tres barras que respiran mientras suena la pista.
class ChPlayingBars extends StatefulWidget {
  const ChPlayingBars({super.key, required this.color, this.size = 14});

  final Color color;
  final double size;

  @override
  State<ChPlayingBars> createState() => _ChPlayingBarsState();
}

class _ChPlayingBarsState extends State<ChPlayingBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  bool _reduce = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduce = MediaQuery.disableAnimationsOf(context);
    if (_reduce) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => SizedBox(
        width: widget.size,
        height: widget.size,
        child: CustomPaint(
          painter: _BarsPainter(
            t: _reduce ? 0.25 : _controller.value,
            color: widget.color,
          ),
        ),
      ),
    );
  }
}

class _BarsPainter extends CustomPainter {
  const _BarsPainter({required this.t, required this.color});

  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const bars = 3;
    final width = size.width * 0.16;
    final gap = size.width * 0.14;
    final total = bars * width + (bars - 1) * gap;
    final paint = Paint()..color = color;
    for (var i = 0; i < bars; i++) {
      final phase = 2 * math.pi * (t + i * 0.22);
      final level = 0.30 + 0.62 * (0.5 + 0.5 * math.sin(phase));
      final height = size.height * level;
      final left = (size.width - total) / 2 + i * (width + gap);
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(left, size.height - height, width, height),
        Radius.circular(width / 2),
      );
      canvas.drawRRect(rect, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _BarsPainter oldDelegate) =>
      oldDelegate.t != t || oldDelegate.color != color;
}

/// Estado vacío con el sello hexagonal y una salida clara.
class ChEmptyState extends StatelessWidget {
  const ChEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    required this.palette,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final CyberHexPalette palette;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(ChSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ChHexBadge(icon: icon, palette: palette, size: 78),
            const SizedBox(height: ChSpace.lg),
            Text(
              title,
              textAlign: TextAlign.center,
              style: chTitle(palette, size: 18),
            ),
            const SizedBox(height: ChSpace.sm),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.55,
                  color: palette.muted,
                ),
              ),
            ),
            if (action != null) ...<Widget>[
              const SizedBox(height: ChSpace.lg),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

/// Arrastrar con el ratón también desplaza: en PC las filas horizontales
/// serían inalcanzables con la rueda vertical.
class ChScrollBehavior extends MaterialScrollBehavior {
  const ChScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => <PointerDeviceKind>{
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
    PointerDeviceKind.trackpad,
  };
}
