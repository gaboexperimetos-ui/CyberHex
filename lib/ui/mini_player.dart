import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../core/player_controller.dart';
import '../theme.dart';
import 'design/ch_ambient.dart';
import 'kit/ch_kit.dart';

/// Mini-reproductor flotante de cristal.
///
/// Se apoya encima de la navegación y no ocupa una fila entera: carátula,
/// título y transporte, con el progreso pegado al canto inferior. Tocar el
/// cuerpo abre el reproductor; deslizar a los lados cambia de pista y subir
/// abre el reproductor completo.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({
    super.key,
    required this.controller,
    required this.onOpen,
    this.bottomPadding = 0,
  });

  final PlayerController controller;

  /// Abre el reproductor completo (el llamador decide la ruta).
  final VoidCallback onOpen;

  /// Espacio inferior extra (área segura de gestos).
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final snapshot = controller.snapshot;
        if (!snapshot.hasTrack) return const SizedBox.shrink();
        final palette = paletteOf(context);
        final title = snapshot.title.isEmpty ? 'Sin título' : snapshot.title;
        final artist = snapshot.artist.trim();
        final cover = snapshot.cover;
        return Padding(
          padding: EdgeInsets.fromLTRB(12, 0, 12, 8 + bottomPadding),
          child: GestureDetector(
            behavior: HitTestBehavior.deferToChild,
            onHorizontalDragEnd: (details) {
              final velocity = details.primaryVelocity ?? 0;
              if (velocity.abs() < 220) return;
              if (velocity < 0) {
                controller.next();
              } else {
                controller.previous();
              }
            },
            onVerticalDragEnd: (details) {
              if ((details.primaryVelocity ?? 0) < -320) onOpen();
            },
            child: ChGlass(
              radius: ChRadius.lg,
              padding: EdgeInsets.zero,
              blur: 24,
              onTap: onOpen,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(ChRadius.lg),
                child: Stack(
                  children: <Widget>[
                    if (cover != null)
                      Positioned.fill(
                        child: ChBlurredCover(
                          cover: cover,
                          sigma: 30,
                          opacity: 0.42,
                        ),
                      ),
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: <Color>[
                              palette.surface.withValues(alpha: 0.42),
                              Color.lerp(
                                palette.surface,
                                palette.accent,
                                0.10,
                              )!.withValues(alpha: 0.55),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 8, 4, 8),
                          child: Row(
                            children: <Widget>[
                              ChCoverThumb(
                                seed: title,
                                palette: palette,
                                cover: cover,
                                size: 46,
                                radius: ChRadius.md,
                                hex: cover == null,
                                glow: snapshot.playing,
                              ),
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
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: -0.1,
                                        color: palette.foreground,
                                      ),
                                    ),
                                    const SizedBox(height: 1),
                                    Text(
                                      artist.isEmpty ? 'Desconocido' : artist,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        color: palette.muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              ChPlayButton(
                                playing: snapshot.playing,
                                busy: snapshot.busy,
                                onPressed: snapshot.busy
                                    ? null
                                    : () {
                                        chHaptic();
                                        controller.toggle();
                                      },
                                size: 40,
                              ),
                              IconButton(
                                tooltip: 'Siguiente',
                                onPressed: () {
                                  chHaptic();
                                  controller.next();
                                },
                                iconSize: 23,
                                visualDensity: VisualDensity.compact,
                                icon: Icon(
                                  Icons.skip_next_rounded,
                                  color: palette.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        _Progress(
                          position: controller.position,
                          duration: snapshot.duration,
                          palette: palette,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Línea de progreso pegada al borde inferior: informa sin ocupar una fila.
///
/// Escucha `position` aparte porque ese notifier cambia en cada tick sin
/// notificar al controller; si se leyera `position.value` dentro del
/// `AnimatedBuilder` del controller, la barra se quedaría congelada.
class _Progress extends StatelessWidget {
  const _Progress({
    required this.position,
    required this.duration,
    required this.palette,
  });

  final ValueListenable<double> position;
  final double duration;
  final CyberHexPalette palette;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(
        bottom: Radius.circular(ChRadius.lg),
      ),
      child: ValueListenableBuilder<double>(
        valueListenable: position,
        builder: (context, value, _) {
          final progress = duration > 0
              ? (value / duration).clamp(0.0, 1.0).toDouble()
              : 0.0;
          return LinearProgressIndicator(
            value: progress,
            minHeight: 2,
            backgroundColor: palette.background.withValues(alpha: 0.35),
            color: palette.accent,
          );
        },
      ),
    );
  }
}

/// Barra de reproducción de escritorio, siempre visible abajo.
///
/// Carátula y datos a la izquierda, transporte y barra de avance en el centro,
/// volumen a la derecha. Con ratón evita tener que abrir el reproductor
/// completo solo para buscar o cambiar el volumen. Tocar la carátula abre el
/// reproductor completo.
class DesktopPlayerBar extends StatefulWidget {
  const DesktopPlayerBar({
    super.key,
    required this.controller,
    required this.onOpen,
  });

  final PlayerController controller;
  final VoidCallback onOpen;

  @override
  State<DesktopPlayerBar> createState() => _DesktopPlayerBarState();
}

class _DesktopPlayerBarState extends State<DesktopPlayerBar> {
  /// Segundos mientras se arrastra el avance; `null` usa la posición real.
  double? _drag;

  static String _mmss(double seconds) {
    if (seconds.isNaN || seconds.isInfinite || seconds < 0) seconds = 0;
    final total = seconds.round();
    return '${total ~/ 60}:${(total % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final snapshot = widget.controller.snapshot;
        if (!snapshot.hasTrack) return const SizedBox.shrink();
        final palette = paletteOf(context);
        final title = snapshot.title.isEmpty ? 'Sin título' : snapshot.title;
        final artist = snapshot.artist.trim();
        final cover = snapshot.cover;
        final duration = snapshot.duration;
        return DecoratedBox(
          decoration: BoxDecoration(
            color: palette.surface,
            border: Border(
              top: BorderSide(
                color: palette.foreground.withValues(alpha: 0.08),
              ),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: <Widget>[
                Expanded(
                  flex: 3,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onOpen,
                    child: Row(
                      children: <Widget>[
                        ChCoverThumb(
                          seed: title,
                          palette: palette,
                          cover: cover,
                          size: 52,
                          radius: ChRadius.md,
                          hex: cover == null,
                          glow: snapshot.playing,
                        ),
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
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: palette.foreground,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                artist.isEmpty ? 'Desconocido' : artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: palette.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  flex: 5,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          IconButton(
                            tooltip: 'Anterior',
                            onPressed: () {
                              chHaptic();
                              widget.controller.previous();
                            },
                            iconSize: 22,
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.skip_previous_rounded,
                              color: palette.muted,
                            ),
                          ),
                          ChPlayButton(
                            playing: snapshot.playing,
                            busy: snapshot.busy,
                            onPressed: snapshot.busy
                                ? null
                                : () {
                                    chHaptic();
                                    widget.controller.toggle();
                                  },
                            size: 40,
                          ),
                          IconButton(
                            tooltip: 'Siguiente',
                            onPressed: () {
                              chHaptic();
                              widget.controller.next();
                            },
                            iconSize: 22,
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.skip_next_rounded,
                              color: palette.muted,
                            ),
                          ),
                        ],
                      ),
                      ValueListenableBuilder<double>(
                        valueListenable: widget.controller.position,
                        builder: (context, position, _) {
                          final progress = duration > 0
                              ? (_drag ?? position) / duration
                              : 0.0;
                          return Row(
                            children: <Widget>[
                              SizedBox(
                                width: 42,
                                child: Text(
                                  _mmss(_drag ?? position),
                                  textAlign: TextAlign.right,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: palette.muted,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Slider(
                                  value: progress.clamp(0.0, 1.0),
                                  onChanged: duration > 0
                                      ? (value) => setState(
                                          () => _drag = value * duration,
                                        )
                                      : null,
                                  onChangeEnd: duration > 0
                                      ? (value) {
                                          widget.controller.seek(
                                            value * duration,
                                          );
                                          setState(() => _drag = null);
                                        }
                                      : null,
                                ),
                              ),
                              SizedBox(
                                width: 42,
                                child: Text(
                                  _mmss(duration),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: palette.muted,
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 180,
                  child: Row(
                    children: <Widget>[
                      Icon(
                        snapshot.volume <= 0
                            ? Icons.volume_off_rounded
                            : Icons.volume_up_rounded,
                        size: 18,
                        color: palette.muted,
                      ),
                      Expanded(
                        child: Slider(
                          value: snapshot.volume.clamp(0.0, 1.0),
                          onChanged: widget.controller.setVolume,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Pantalla completa',
                  onPressed: widget.onOpen,
                  icon: Icon(
                    Icons.open_in_full_rounded,
                    size: 20,
                    color: palette.muted,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
