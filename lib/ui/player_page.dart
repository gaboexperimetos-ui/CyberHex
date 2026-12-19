import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/automix_engine.dart';
import '../core/lyrics_parser.dart';
import '../core/player_api.dart';
import '../core/player_controller.dart';
import '../core/playlist_store.dart';
import '../core/sleep_timer.dart';
import '../core/stats_store.dart';
import '../core/theme_controller.dart';
import '../platform/connections.dart';
import '../platform/desktop_channel.dart';
import '../theme.dart';
import 'settings_page.dart';
import 'audio_lab_sheet.dart';
import 'library_page.dart';
import 'lyrics_page.dart';
import 'platforms_page.dart';
import 'queue_sheet.dart';
import 'eq_sheet.dart';
import 'share_card_sheet.dart';
import 'sleep_timer_sheet.dart';
import 'speed_sheet.dart';
import 'tag_editor_sheet.dart';
import 'visualizer_widget.dart';
import 'kit/ch_kit.dart';

class PlayerPage extends StatefulWidget {
  const PlayerPage({
    super.key,
    required this.controller,
    this.theme,
    this.desktop,
    this.connections,
    this.sleepTimer,
  });

  final PlayerController controller;

  /// Ajustes visuales compartidos con el resto de la app. Si falta (pruebas),
  /// la página usa uno en memoria.
  final ThemeController? theme;

  /// Puente de escritorio (Linux): MPRIS y drag & drop. En el móvil es `null`.
  final DesktopChannel? desktop;

  /// API local y conexiones MCP. `null` en pruebas o si no se montaron.
  final CyberHexConnections? connections;

  /// Temporizador para dormir compartido con el armazón. `null` en pruebas.
  final SleepTimer? sleepTimer;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage>
    with SingleTickerProviderStateMixin {
  double _dragPosition = 0;
  bool _dragging = false;

  /// La carátula se encoge mientras se mantiene pulsada (selector de estilos).
  bool _coverPressed = false;

  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  );

  late final ThemeController _theme = widget.theme ?? ThemeController.memory();

  /// Atajo: el motor llega por constructor y no cambia en toda la página.
  PlayerController get _controller => widget.controller;

  /// Modo bolsillo activo (bloquea los toques de esta pantalla).
  /// El bloqueo vive en el tema: así el interruptor de Ajustes y el botón de la
  /// cabecera son lo mismo, y sobrevive al reinicio.
  bool get _pocket => _theme.pocketMode;

  /// Posición de la búsqueda fina mientras se arrastra en vertical.
  double? _fineSeek;

  /// Cola como panel derecho fijo (solo en ventanas anchas). En escritorio
  /// arranca visible para no tener que abrirla en cada pista.
  bool _showQueue = true;

  Offset? _doubleTapAt;

  StreamSubscription<List<String>>? _dropsSubscription;

  /// Volumen previo al silencio, para restaurarlo con otra pulsación.
  double _volumeBeforeMute = 0.8;

  /// Las cinco colas y el automix viven en la página: así sobreviven a abrir y
  /// cerrar la hoja de la cola.
  late final MultiQueueStore _queues = MultiQueueStore();
  late final AutomixEngine _automix = AutomixEngine(controller: _controller);

  /// Almacenes compartidos: listas, estadísticas y posición de pistas largas.
  /// Viven en la página para que biblioteca, listas y estadísticas usen los
  /// mismos objetos (y el mismo archivo) en toda la app.
  late final PlaylistStore _playlists = PlaylistStore();
  late final StatsStore _stats = StatsStore();
  late final LongTrackMemory _longTracks = LongTrackMemory();

  /// Última pista apuntada en las estadísticas (evita contar dos veces).
  String _recordedPath = '';

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onSnapshot);
    _dropsSubscription = widget.desktop?.drops.listen(_onDroppedPaths);
    _controller.position.addListener(_rememberPosition);
    _queues.load();
    _playlists.load();
    _stats.load();
    _longTracks.load();
  }

  @override
  void dispose() {
    _controller.removeListener(_onSnapshot);
    _controller.position.removeListener(_rememberPosition);
    _automix.dispose();
    _queues.dispose();
    _playlists.dispose();
    _stats.dispose();
    _longTracks.dispose();
    unawaited(_dropsSubscription?.cancel());
    if (widget.theme == null) _theme.dispose();
    _spin.dispose();
    super.dispose();
  }

  /// Gira el disco y apunta la reproducción en las estadísticas al empezar una
  /// pista nueva.
  void _onSnapshot() {
    _syncSpin();
    if (!mounted) return;
    // El color dinámico sale de la carátula de lo que suena.
    unawaited(_theme.updateCover(_controller.snapshot.cover));
    final snapshot = _controller.snapshot;
    if (!snapshot.playing) return;
    final path = _currentPath();
    if (path.isEmpty || path == _recordedPath) return;
    _recordedPath = path;
    _stats.record(
      path: path,
      title: snapshot.title,
      artist: snapshot.artist,
      seconds: snapshot.duration,
    );
  }

  /// Solo las pistas largas guardan posición, y como mucho cada 10 s.
  double _lastRemembered = 0;

  void _rememberPosition() {
    final snapshot = _controller.snapshot;
    final path = _currentPath();
    if (path.isEmpty || !snapshot.hasTrack) return;
    final position = _controller.position.value;
    if ((position - _lastRemembered).abs() < 10) return;
    _lastRemembered = position;
    _longTracks.remember(path, position, snapshot.duration);
  }

  /// El disco solo gira con audio sonando y sin carátula (arte estático).
  void _syncSpin() {
    final snapshot = _controller.snapshot;
    final shouldSpin =
        snapshot.playing && snapshot.cover == null && !snapshot.busy;
    if (shouldSpin && !_spin.isAnimating) {
      _spin.repeat();
    } else if (!shouldSpin && _spin.isAnimating) {
      _spin.stop();
    }
  }

  void _openQueue() {
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= 760 && size.width > size.height;
    if (!wide) {
      QueueSheet.show(context, _controller, queues: _queues, automix: _automix);
      return;
    }
    setState(() => _showQueue = !_showQueue);
  }

  void _openLab() => AudioLabSheet.show(context, _controller);

  void _openLyrics() => LyricsPage.show(context, _controller);

  /// Selector de estilos del reproductor (como en Mochy: se abre manteniendo
  /// pulsado el reproductor).
  void _openStylePicker() {
    chHaptic();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: _theme.palette.surface,
      builder: (_) => _StylePickerSheet(theme: _theme),
    );
  }

  void _openTags() => TagEditorSheet.show(context, _controller);

  /// La tarjeta necesita la letra para proponer un verso: se carga antes de
  /// abrir la hoja (si no hay, la hoja deja escribir uno).
  Future<void> _openShare() async {
    final path = _currentPath();
    final lyrics = path.isEmpty
        ? Lyrics.empty
        : await LyricsParser.loadForAudio(path);
    if (!mounted) return;
    await ShareCardSheet.show(context, _controller, lyrics: lyrics);
  }

  String _currentPath() {
    final snapshot = _controller.snapshot;
    final index = snapshot.queueIndex;
    if (index < 0 || index >= snapshot.queue.length) return '';
    return snapshot.queue[index].path;
  }

  void _openLibrary() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LibraryPage(
          controller: _controller,
          playlists: _playlists,
          stats: _stats,
          longTracks: _longTracks,
          onOpenPlayer: () => Navigator.of(context).pop(),
        ),
      ),
    );
  }

  Future<void> _openFile() async {
    if (_controller.snapshot.busy) {
      return;
    }
    const group = XTypeGroup(
      label: 'Audio',
      extensions: ['mp3', 'flac', 'wav', 'ogg', 'opus', 'm4a', 'aac', 'aiff', 'dts'],
    );
    final file = await openFile(acceptedTypeGroups: const [group]);
    if (file == null || !mounted) {
      return;
    }
    final error = await _controller.openFile(file.path);
    if (!mounted || error == null) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
  }

  void _toggle() {
    final snapshot = _controller.snapshot;
    if (snapshot.busy || !snapshot.hasTrack) {
      return;
    }
    chHaptic();
    _controller.toggle();
  }

  void _previous() {
    chHaptic();
    _controller.previous();
  }

  void _next() {
    chHaptic();
    _controller.next();
  }

  void _shuffle() {
    chHaptic();
    _controller.toggleShuffle();
  }

  void _repeat() {
    chHaptic();
    _controller.cycleRepeat();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[_controller, _theme]),
      builder: (context, _) {
        final snapshot = _controller.snapshot;
        final palette = _theme.palette;
        final size = MediaQuery.sizeOf(context);
        final wide = size.width >= 760 && size.width > size.height;
        return Shortcuts(
          shortcuts: const <ShortcutActivator, Intent>{
            SingleActivator(LogicalKeyboardKey.space): _PlayerIntent(
              _PlayerCommand.toggle,
            ),
            SingleActivator(LogicalKeyboardKey.arrowLeft): _PlayerIntent(
              _PlayerCommand.seekBack,
            ),
            SingleActivator(LogicalKeyboardKey.arrowRight): _PlayerIntent(
              _PlayerCommand.seekForward,
            ),
            SingleActivator(LogicalKeyboardKey.arrowLeft, shift: true):
                _PlayerIntent(_PlayerCommand.previous),
            SingleActivator(LogicalKeyboardKey.arrowRight, shift: true):
                _PlayerIntent(_PlayerCommand.next),
            SingleActivator(LogicalKeyboardKey.arrowUp): _PlayerIntent(
              _PlayerCommand.volumeUp,
            ),
            SingleActivator(LogicalKeyboardKey.arrowDown): _PlayerIntent(
              _PlayerCommand.volumeDown,
            ),
            SingleActivator(LogicalKeyboardKey.keyM): _PlayerIntent(
              _PlayerCommand.mute,
            ),
            SingleActivator(LogicalKeyboardKey.keyL): _PlayerIntent(
              _PlayerCommand.repeat,
            ),
            SingleActivator(LogicalKeyboardKey.keyS): _PlayerIntent(
              _PlayerCommand.shuffle,
            ),
          },
          child: Actions(
            actions: <Type, Action<Intent>>{
              _PlayerIntent: CallbackAction<_PlayerIntent>(
                onInvoke: (intent) {
                  _runCommand(intent.command);
                  return null;
                },
              ),
            },
            // Foco en la página para que los atajos lleguen sin tocar nada
            // (no hay campos de texto aquí que se lo puedan quedar).
            child: Focus(
              autofocus: true,
              child: Scaffold(
                backgroundColor: Colors.transparent,
                body: Stack(
                  children: <Widget>[
                    Positioned.fill(child: _background(snapshot, palette)),
                    SafeArea(
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onDoubleTapDown: (details) =>
                            _doubleTapAt = details.localPosition,
                        onDoubleTap: () =>
                            _handleDoubleTap(context, snapshot, palette),
                        child: Center(
                          child: SingleChildScrollView(
                            padding: EdgeInsets.fromLTRB(
                              wide ? 34 : 22,
                              wide ? 14 : 4,
                              wide ? 34 : 22,
                              wide ? 26 : 14,
                            ),
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: wide ? 1060 : 480,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  _Header(
                                    palette: palette,
                                    onQueue: _openQueue,
                                    onLibrary: _openLibrary,
                                    onSettings: _openSettings,
                                    onPocket: _enterPocket,
                                    onOpen: _openFile,
                                    onOpenIn: _openPlatforms,
                                    onSpeed: _openSpeed,
                                    sleepTimer: widget.sleepTimer,
                                    onSleep: _openSleep,
                                  ),
                                  SizedBox(height: wide ? 12 : 4),
                                  if (wide)
                                    Row(
                                      key: const ValueKey<String>(
                                        'player-panes',
                                      ),
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Expanded(
                                          flex: 5,
                                          child: _coverArea(snapshot, palette),
                                        ),
                                        const SizedBox(width: 44),
                                        Expanded(
                                          flex: 6,
                                          child: _controls(
                                            context,
                                            snapshot,
                                            palette,
                                          ),
                                        ),
                                        if (_showQueue) ...<Widget>[
                                          const SizedBox(width: 18),
                                          Expanded(
                                            flex: 4,
                                            // La cola usa Expanded en su lista:
                                            // dentro del scroll vertical necesita
                                            // un alto máximo acotado (0,78 como la
                                            // hoja móvil) o revienta el layout.
                                            child: ConstrainedBox(
                                              constraints: BoxConstraints(
                                                maxHeight: size.height * 0.78,
                                              ),
                                              child: QueueSheet(
                                                controller: _controller,
                                                queues: _queues,
                                                automix: _automix,
                                                onClose: () => setState(
                                                  () => _showQueue = false,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    )
                                  else ...<Widget>[
                                    _coverArea(snapshot, palette),
                                    const SizedBox(height: 14),
                                    _controls(context, snapshot, palette),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (_pocket)
                      Positioned.fill(child: _pocketOverlay(snapshot, palette)),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  // -----------------------------------------------------------------------
  // Capas visuales
  // -----------------------------------------------------------------------

  /// Fondo: degradado del tema o, en estilo «a sangre», la carátula.
  Widget _background(PlayerSnapshot snapshot, CyberHexPalette palette) {
    final cover = snapshot.cover;
    final bleed =
        (_theme.coverStyle == CoverStyle.fullBleed ||
            _theme.playerLayout == PlayerLayout.flagship ||
            _theme.playerLayout == PlayerLayout.cinema ||
            _theme.playerLayout == PlayerLayout.video) &&
        cover != null;
    final flagship =
        _theme.playerLayout == PlayerLayout.flagship ||
        _theme.playerLayout == PlayerLayout.cinema;
    final top = Color.lerp(palette.background, palette.primary, 0.42)!;
    final bottom = palette.isDark
        ? Color.lerp(palette.background, Colors.black, 0.30)!
        : palette.background;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        // El estilo insignia usa un fondo limpio de la paleta, sin la carátula
        // desenfocada a pantalla completa (pesada y recargada).
        if (cover != null && !flagship && !bleed)
          Positioned.fill(
            child: ChBlurredCover(cover: cover, sigma: 42, opacity: 0.55),
          ),
        if (bleed && !flagship)
          Image.memory(
            cover,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            cacheWidth: 720,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        // Sin carátula (o en el estilo insignia), el fondo se construye con la
        // paleta: dos halos y un brillo diagonal para que no quede un plano liso.
        if (cover == null || flagship) ...<Widget>[
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  radius: 0.9,
                  colors: <Color>[
                    palette.accent.withValues(
                      alpha: palette.isDark ? 0.20 : 0.12,
                    ),
                    palette.accent.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  radius: 1.1,
                  center: const Alignment(0.9, 0.9),
                  colors: <Color>[
                    palette.secondary.withValues(
                      alpha: palette.isDark ? 0.22 : 0.12,
                    ),
                    palette.secondary.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
        ],
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                top.withValues(alpha: bleed && !flagship ? 0.62 : 1),
                palette.background.withValues(
                  alpha: bleed && !flagship ? 0.86 : 1,
                ),
                bottom,
              ],
              stops: const <double>[0, 0.42, 1],
            ),
          ),
        ),
      ],
    );
  }

  /// Carátula según el estilo elegido, con los gestos de deslizamiento.
  ///
  /// Mantener pulsada la carátula abre el selector de estilos, como en Mochy.
  Widget _coverArea(PlayerSnapshot snapshot, CyberHexPalette palette) {
    if (!snapshot.hasTrack) return const SizedBox(height: 108);
    final layout = _theme.playerLayout;
    // Nocturno y letras: sin carátula, para no quitar espacio a lo importante.
    if (layout == PlayerLayout.bedside) return const SizedBox(height: 10);
    if (layout == PlayerLayout.lyrics) return const SizedBox(height: 6);
    final child = switch (layout) {
      PlayerLayout.flagship => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: palette.accent.withValues(alpha: 0.28),
              blurRadius: 46,
              spreadRadius: -8,
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 24,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        child: _CoverFrame(snapshot: snapshot, radius: 28),
      ),
      PlayerLayout.poster => _CoverFrame(snapshot: snapshot, radius: 10),
      PlayerLayout.cinema => _CoverFrame(snapshot: snapshot, radius: 22),
      PlayerLayout.minimal => _CoverFrame(snapshot: snapshot, radius: 20),
      PlayerLayout.neon => _Disc(spin: _spin, snapshot: snapshot),
      PlayerLayout.video => _CoverFrame(snapshot: snapshot, radius: 0),
      PlayerLayout.turntable => _Turntable(spin: _spin, snapshot: snapshot),
      PlayerLayout.ipod => _CoverFrame(snapshot: snapshot, radius: 16),
      PlayerLayout.timeline => _CoverFrame(snapshot: snapshot, radius: 14),
      _ => switch (_theme.coverStyle) {
        CoverStyle.spinningDisc => _Disc(spin: _spin, snapshot: snapshot),
        CoverStyle.square => _CoverFrame(snapshot: snapshot, radius: 14),
        CoverStyle.rounded => _CoverFrame(snapshot: snapshot, radius: 34),
        CoverStyle.fullBleed => _CoverFrame(snapshot: snapshot, radius: 0),
      },
    };
    final maxSide = switch (layout) {
      PlayerLayout.flagship => 400.0,
      PlayerLayout.poster => 400.0,
      PlayerLayout.video => 300.0,
      PlayerLayout.turntable => 350.0,
      PlayerLayout.ipod => 210.0,
      PlayerLayout.timeline => 150.0,
      PlayerLayout.minimal => 180.0,
      PlayerLayout.neon => 340.0,
      PlayerLayout.cinema => 420.0,
      _ => 360.0,
    };
    final minSide = switch (layout) {
      PlayerLayout.timeline => 110.0,
      PlayerLayout.ipod => 140.0,
      PlayerLayout.minimal => 120.0,
      _ => 150.0,
    };
    return GestureDetector(
      key: const ValueKey<String>('player-cover'),
      behavior: HitTestBehavior.opaque,
      onLongPress: _openStylePicker,
      onLongPressStart: (_) => setState(() => _coverPressed = true),
      onLongPressEnd: (_) {
        if (mounted) setState(() => _coverPressed = false);
      },
      onHorizontalDragEnd: _handleHorizontalDrag,
      onVerticalDragUpdate: _handleVerticalDrag,
      onVerticalDragEnd: _handleCoverDragEnd,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : 320.0;
          final height = constraints.maxHeight.isFinite
              ? constraints.maxHeight
              : width;
          final side = math.min(width, height * 0.94).clamp(minSide, maxSide);
          return Center(
            child: SizedBox(
              width: side,
              height: side,
              child: AnimatedScale(
                scale: _coverPressed ? 0.94 : 1,
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOut,
                child: RepaintBoundary(child: child),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Todo lo que va debajo de la carátula, según el estilo elegido.
  Widget _controls(
    BuildContext context,
    PlayerSnapshot snapshot,
    CyberHexPalette palette,
  ) {
    if (!snapshot.hasTrack) {
      return _EmptyPlayer(palette: palette, onOpen: _openFile);
    }
    return switch (_theme.playerLayout) {
      PlayerLayout.flagship => _glassPanel(
        palette,
        _standardControls(
          context,
          snapshot,
          palette,
          showVisualizer: false,
        ),
      ),
      PlayerLayout.ipod => _ipodControls(snapshot, palette),
      PlayerLayout.timeline => _timelineControls(snapshot, palette),
      PlayerLayout.lyrics => _lyricsControls(snapshot, palette),
      PlayerLayout.bedside => _bedsideControls(snapshot, palette),
      PlayerLayout.turntable => _standardControls(
        context,
        snapshot,
        palette,
        compact: true,
      ),
      PlayerLayout.minimal => _standardControls(
        context,
        snapshot,
        palette,
        compact: true,
        showVisualizer: false,
      ),
      PlayerLayout.neon => _glassPanel(
        palette,
        _standardControls(
          context,
          snapshot,
          palette,
          showVisualizer: false,
        ),
      ),
      _ => _standardControls(context, snapshot, palette),
    };
  }

  /// Columna estándar: título, barra, espectro, transporte, volumen y
  /// herramientas. Una sola columna, sin tarjetas anidadas.
  Widget _standardControls(
    BuildContext context,
    PlayerSnapshot snapshot,
    CyberHexPalette palette, {
    bool showVisualizer = true,
    bool compact = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _TrackInfo(snapshot: snapshot),
        const SizedBox(height: 8),
        _seekBlock(snapshot, palette),
        if (showVisualizer) ...<Widget>[
          const SizedBox(height: 2),
          // El espectro es la firma del motor: una franja fina, sin vúmetros.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: VisualizerWidget(
              controller: _controller,
              bands: compact ? 40 : 48,
              height: compact ? 34 : 44,
              showMeters: false,
              color: _theme.coverAccent,
            ),
          ),
          const SizedBox(height: 6),
        ] else
          const SizedBox(height: 8),
        _transportRow(snapshot),
        const SizedBox(height: 2),
        _volumeRow(snapshot),
        const SizedBox(height: 12),
        _toolStrip(context, palette),
      ],
    );
  }

  /// Barra de posición con búsqueda fina al arrastrar en vertical.
  Widget _seekBlock(PlayerSnapshot snapshot, CyberHexPalette palette) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragUpdate: _handleFineSeek,
          onVerticalDragEnd: (_) => _commitFineSeek(),
          onVerticalDragCancel: _commitFineSeek,
          child: _SeekBar(
            position: _controller.position,
            snapshot: snapshot,
            dragging: _dragging || _fineSeek != null,
            dragPosition: _fineSeek ?? _dragPosition,
            onChangeStart: (value) => setState(() {
              _dragging = true;
              _dragPosition = value;
            }),
            onChanged: (value) => setState(() => _dragPosition = value),
            onChangeEnd: (value) {
              _controller.seek(value);
              setState(() => _dragging = false);
            },
          ),
        ),
        if (_fineSeek != null)
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Text(
              'Búsqueda fina: ${_fineLabel(_fineSeek!)} · 1 px = 50 ms',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 10, color: palette.accent),
            ),
          ),
      ],
    );
  }

  Widget _transportRow(PlayerSnapshot snapshot) {
    return _Transport(
      snapshot: snapshot,
      onToggle: _toggle,
      onPrevious: _previous,
      onNext: _next,
      onShuffle: _shuffle,
      onRepeat: _repeat,
    );
  }

  Widget _volumeRow(PlayerSnapshot snapshot) {
    return _VolumeRow(
      volume: snapshot.volume,
      boost: _controller.volumeBoost,
      onVolume: _setVolume,
      onMute: _toggleMute,
      onBoost: _cycleBoost,
    );
  }

  Widget _toolStrip(BuildContext context, CyberHexPalette palette) {
    return _ToolStrip(
      actions: _theme.actions,
      palette: palette,
      hasTrack: _controller.snapshot.hasTrack,
      onAction: _runAction,
      onEq: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => EqualizerSheet(controller: _controller),
      ),
      soundscape: _controller.soundscape,
      onSoundscape: _controller.cycleSoundscape,
    );
  }

  /// Panel translúcido del estilo Flagship. Sin desenfoque de fondo: sobre un
  /// fondo liso no se nota y en render por software cuesta caro.
  Widget _glassPanel(CyberHexPalette palette, Widget child) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Colors.white.withValues(alpha: palette.isDark ? 0.13 : 0.50),
            Colors.white.withValues(alpha: palette.isDark ? 0.04 : 0.30),
          ],
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: palette.isDark ? 0.20 : 0.60),
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 30,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: child,
    );
  }

  /// iPod: rueda clásica con el play en el centro.
  Widget _ipodControls(PlayerSnapshot snapshot, CyberHexPalette palette) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _TrackInfo(snapshot: snapshot),
        const SizedBox(height: 12),
        _ClickWheel(
          palette: palette,
          playing: snapshot.playing,
          busy: snapshot.busy,
          onToggle: _toggle,
          onPrevious: _previous,
          onNext: _next,
          onBack: () => _controller.seek(
            math.max(0, _controller.position.value - 10),
          ),
          onForward: () => _controller.seek(
            math.min(snapshot.duration, _controller.position.value + 10),
          ),
        ),
        const SizedBox(height: 12),
        _volumeRow(snapshot),
      ],
    );
  }

  /// Línea de tiempo: la barra y los tiempos mandan.
  Widget _timelineControls(PlayerSnapshot snapshot, CyberHexPalette palette) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _TrackInfo(snapshot: snapshot),
        const SizedBox(height: 14),
        _seekBlock(snapshot, palette),
        const SizedBox(height: 10),
        _transportRow(snapshot),
        const SizedBox(height: 2),
        _volumeRow(snapshot),
      ],
    );
  }

  /// Letras: la línea que suena, grande, y acceso a la letra completa.
  Widget _lyricsControls(PlayerSnapshot snapshot, CyberHexPalette palette) {
    final line = _controller.currentLyricLine;
    final hasLine = line.trim().isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _TrackInfo(snapshot: snapshot),
        const SizedBox(height: 16),
        GestureDetector(
          onTap: _openLyrics,
          child: Container(
            constraints: const BoxConstraints(minHeight: 150),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: palette.surfaceHigh.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: palette.foreground.withValues(alpha: 0.07),
              ),
            ),
            child: Center(
              child: Text(
                hasLine ? line : 'Toca para abrir la letra',
                textAlign: TextAlign.center,
                maxLines: 5,
                overflow: TextOverflow.ellipsis,
                style: chTitle(
                  palette,
                  size: hasLine ? 22 : 16,
                  color: hasLine ? palette.accent : palette.muted,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        _transportRow(snapshot),
        const SizedBox(height: 2),
        _volumeRow(snapshot),
      ],
    );
  }

  /// Nocturno: reloj, pista y transporte, sin nada que deslumbre.
  Widget _bedsideControls(PlayerSnapshot snapshot, CyberHexPalette palette) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _BedsideClock(palette: palette),
        const SizedBox(height: 12),
        _TrackInfo(snapshot: snapshot),
        const SizedBox(height: 18),
        _transportRow(snapshot),
        const SizedBox(height: 6),
        _volumeRow(snapshot),
      ],
    );
  }

  /// Bloqueo táctil: se sale manteniendo pulsado (nunca con un toque suelto).
  Widget _pocketOverlay(PlayerSnapshot snapshot, CyberHexPalette palette) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: _leavePocket,
      child: Container(
        color: palette.background.withValues(alpha: 0.98),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ChHexBadge(icon: Icons.lock_rounded, palette: palette, size: 76),
              const SizedBox(height: ChSpace.lg),
              Text('Modo bolsillo', style: chTitle(palette, size: 19)),
              const SizedBox(height: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 300),
                child: Text(
                  'Pantalla bloqueada: los toques no hacen nada.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: palette.muted,
                  ),
                ),
              ),
              const SizedBox(height: ChSpace.lg),
              Text(
                'Mantén pulsado para salir',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.3,
                  color: palette.accent,
                ),
              ),
              if (snapshot.hasTrack) ...<Widget>[
                const SizedBox(height: ChSpace.xl),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: Text(
                    snapshot.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: chMono(palette, size: 10.5),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
  // -----------------------------------------------------------------------
  // Gestos
  // -----------------------------------------------------------------------

  void _handleDoubleTap(
    BuildContext context,
    PlayerSnapshot snapshot,
    CyberHexPalette palette,
  ) {
    if (_pocket) return;
    final width = MediaQuery.sizeOf(context).width;
    final dx = _doubleTapAt?.dx ?? width / 2;
    if (dx < width / 3) {
      _seekBy(-10);
    } else if (dx > width * 2 / 3) {
      _seekBy(10);
    } else {
      _toggle();
    }
  }

  void _seekBy(double delta) {
    final duration = _controller.snapshot.duration;
    final base = _controller.position.value;
    final target = base + delta;
    if (target <= 0) {
      _controller.seek(0);
      return;
    }
    _controller.seek(duration > 0 && target > duration ? duration : target);
  }

  void _handleHorizontalDrag(DragEndDetails details) {
    if (_pocket) return;
    final velocity = details.primaryVelocity ?? 0;
    if (velocity.abs() < 250) return;
    if (velocity < 0) {
      chHaptic();
      _controller.next();
    } else {
      chHaptic();
      _controller.previous();
    }
  }

  /// Subir en la carátula da volumen; bajar no toca nada (el gesto de bajar
  /// cierra la pantalla, como en Namida).
  void _handleVerticalDrag(DragUpdateDetails details) {
    if (_pocket || details.delta.dy > 0) return;
    final volume = (_controller.snapshot.volume - details.delta.dy / 240)
        .clamp(0.0, 1.0)
        .toDouble();
    _controller.setVolume(volume);
  }

  /// Soltar hacia abajo con impulso cierra el reproductor.
  void _handleCoverDragEnd(DragEndDetails details) {
    if (_pocket) return;
    if ((details.primaryVelocity ?? 0) < 320) return;
    if (Navigator.of(context).canPop()) Navigator.of(context).maybePop();
  }

  void _handleFineSeek(DragUpdateDetails details) {
    if (_pocket) return;
    if (!_controller.snapshot.hasTrack) return;
    final base = _fineSeek ?? _controller.position.value;
    final duration = _controller.snapshot.duration;
    var next = base - details.delta.dy * 0.05; // 20 px = 1 s, 1 px = 50 ms
    if (next < 0) next = 0;
    if (duration > 0 && next > duration) next = duration;
    setState(() => _fineSeek = next);
  }

  void _commitFineSeek() {
    final value = _fineSeek;
    if (value == null) return;
    _controller.seek(value);
    setState(() => _fineSeek = null);
  }

  static String _fineLabel(double seconds) {
    final total = seconds.floor();
    final millis = ((seconds - total) * 1000).round();
    return '${(total ~/ 60).toString().padLeft(2, '0')}:'
        '${(total % 60).toString().padLeft(2, '0')}.'
        '${millis.toString().padLeft(3, '0')}';
  }

  void _enterPocket() => _theme.setPocketMode(true);

  void _leavePocket() => _theme.setPocketMode(false);

  void _runAction(PlayerAction action) {
    switch (action) {
      case PlayerAction.lyrics:
        _openLyrics();
      case PlayerAction.tags:
        _openTags();
      case PlayerAction.share:
        unawaited(_openShare());
      case PlayerAction.lab:
        _openLab();
    }
  }

  // -----------------------------------------------------------------------
  // Teclado
  // -----------------------------------------------------------------------

  /// Atajos del reproductor: espacio, flechas, M (silencio), L (repetición) y
  /// S (aleatorio). Las teclas multimedia del sistema llegan por MPRIS, no por
  /// aquí: las captura el entorno de escritorio, que es lo correcto.
  void _runCommand(_PlayerCommand command) {
    final snapshot = _controller.snapshot;
    switch (command) {
      case _PlayerCommand.toggle:
        _toggle();
      case _PlayerCommand.seekBack:
        _seekBy(-5);
      case _PlayerCommand.seekForward:
        _seekBy(5);
      case _PlayerCommand.next:
        _controller.next();
      case _PlayerCommand.previous:
        _controller.previous();
      case _PlayerCommand.volumeUp:
        _setVolume(snapshot.volume + 0.05);
      case _PlayerCommand.volumeDown:
        _setVolume(snapshot.volume - 0.05);
      case _PlayerCommand.mute:
        if (snapshot.volume > 0.001) {
          _volumeBeforeMute = snapshot.volume;
          _setVolume(0);
        } else {
          _setVolume(_volumeBeforeMute <= 0.001 ? 0.8 : _volumeBeforeMute);
        }
      case _PlayerCommand.repeat:
        _controller.cycleRepeat();
      case _PlayerCommand.shuffle:
        _controller.toggleShuffle();
    }
  }

  void _setVolume(double value) {
    _controller.setVolume(value.clamp(0.0, 1.0).toDouble());
  }

  static const List<double> _boostSteps = <double>[1, 1.5, 2, 2.5, 3, 4, 5];

  /// Cicla el refuerzo 100 → 150 → 200 → 250 → 300 → 400 → 500 → 100 %.
  void _cycleBoost() {
    final current = _controller.volumeBoost;
    final next = _boostSteps.firstWhere(
      (step) => step > current + 0.01,
      orElse: () => _boostSteps.first,
    );
    _controller.setVolumeBoost(next);
  }

  /// Silencia y restaura el volumen previo (botón del altavoz).
  void _toggleMute() {
    final snapshot = _controller.snapshot;
    if (snapshot.volume > 0.001) {
      _volumeBeforeMute = snapshot.volume;
      _setVolume(0);
      return;
    }
    _setVolume(_volumeBeforeMute <= 0.001 ? 0.8 : _volumeBeforeMute);
  }

  // -----------------------------------------------------------------------
  // Drag & drop (lo captura GTK y llega por `cyberhex/desktop`)
  // -----------------------------------------------------------------------

  /// Abre el primer archivo (o la primera pista de la primera carpeta) y encola
  /// el resto. Las carpetas se escanean con el motor, no con `dart:io`.
  Future<void> _onDroppedPaths(List<String> paths) async {
    if (paths.isEmpty || !mounted) return;

    var opened = 0;
    var enqueued = 0;
    var scanned = 0;
    var failed = 0;

    for (final path in paths) {
      final type = FileSystemEntity.typeSync(path);
      if (type == FileSystemEntityType.directory) {
        final tracks = await _controller.scanDirectory(path);
        scanned += tracks.length;
        for (final track in tracks) {
          if (opened == 0) {
            final error = await _controller.openFile(track.path);
            if (error == null) {
              opened += 1;
              _controller.play();
            } else {
              failed += 1;
            }
          } else if (_controller.enqueue(track.path)) {
            enqueued += 1;
          }
        }
        continue;
      }
      if (type != FileSystemEntityType.file) {
        failed += 1;
        continue;
      }
      if (opened == 0) {
        final error = await _controller.openFile(path);
        if (error == null) {
          opened += 1;
          _controller.play();
        } else {
          failed += 1;
        }
      } else if (_controller.enqueue(path)) {
        enqueued += 1;
      }
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          opened == 0
              ? 'No se pudo abrir nada de lo que soltaste ($failed fallo(s)).'
              : 'Soltado: $opened en reproducción, $enqueued en cola'
                    '${scanned > 0 ? ', $scanned pista(s) escaneadas' : ''}'
                    '${failed > 0 ? ', $failed fallo(s)' : ''}.',
        ),
      ),
    );
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsPage(
          theme: _theme,
          player: _controller,
          desktop: widget.desktop,
          connections: widget.connections,
        ),
      ),
    );
  }

  /// Abre la pista actual en Spotify, YouTube Music y demás plataformas.
  Future<void> _openPlatforms() async {
    final snapshot = _controller.snapshot;
    final query = <String>[
      if (snapshot.title.trim().isNotEmpty) snapshot.title.trim(),
      if (snapshot.artist.trim().isNotEmpty) snapshot.artist.trim(),
    ].join(' ');
    await PlatformsPage.show(context, initialQuery: query);
  }

  /// Abre el panel del temporizador para dormir.
  void _openSleep() {
    final timer = widget.sleepTimer;
    if (timer == null) return;
    SleepTimerSheet.show(context, timer);
  }

  /// Abre el selector rápido de velocidad.
  void _openSpeed() {
    SpeedSheet.show(context, _controller);
  }
}

/// Comandos de teclado del reproductor (ver `_runCommand`).
enum _PlayerCommand {
  toggle,
  seekBack,
  seekForward,
  next,
  previous,
  volumeUp,
  volumeDown,
  mute,
  repeat,
  shuffle,
}

class _PlayerIntent extends Intent {
  const _PlayerIntent(this.command);

  final _PlayerCommand command;
}

/// Cabecera mínima: cerrar, palabra, bolsillo y un menú con lo demás.
class _Header extends StatelessWidget {
  const _Header({
    required this.palette,
    required this.onQueue,
    required this.onLibrary,
    required this.onSettings,
    required this.onPocket,
    required this.onOpen,
    required this.onOpenIn,
    required this.onSpeed,
    required this.sleepTimer,
    required this.onSleep,
  });

  final CyberHexPalette palette;
  final VoidCallback onQueue;
  final VoidCallback onLibrary;
  final VoidCallback onSettings;
  final VoidCallback onPocket;
  final VoidCallback onOpen;

  /// Abre la pista actual en una plataforma externa.
  final VoidCallback onOpenIn;

  /// Abre el selector rápido de velocidad.
  final VoidCallback onSpeed;

  /// Temporizador para dormir; la cabecera muestra si está activo.
  final SleepTimer? sleepTimer;
  final VoidCallback onSleep;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        if (Navigator.of(context).canPop())
          IconButton(
            onPressed: () => Navigator.of(context).maybePop(),
            tooltip: 'Cerrar reproductor',
            icon: Icon(Icons.keyboard_arrow_down_rounded, color: palette.muted),
          ),
        Text(
          'CYBERHEX',
          style: TextStyle(
            fontFamily: 'Righteous',
            fontSize: 13,
            letterSpacing: 2.8,
            color: palette.foreground.withValues(alpha: 0.92),
          ),
        ),
        const Spacer(),
        if (sleepTimer != null)
          ListenableBuilder(
            listenable: sleepTimer!,
            builder: (context, _) {
              final active = sleepTimer!.active;
              return IconButton(
                onPressed: onSleep,
                tooltip: active
                    ? 'Temporizador activo'
                    : 'Temporizador para dormir',
                icon: Icon(
                  active ? Icons.bedtime_rounded : Icons.bedtime_outlined,
                  size: 20,
                  color: active ? palette.accent : palette.muted,
                ),
              );
            },
          ),
        IconButton(
          onPressed: onPocket,
          tooltip: 'Modo bolsillo',
          icon: Icon(
            Icons.lock_outline_rounded,
            size: 20,
            color: palette.muted,
          ),
        ),
        PopupMenuButton<_PlayerMenu>(
          tooltip: 'Más',
          icon: Icon(Icons.more_horiz_rounded, color: palette.muted),
          onSelected: (value) => switch (value) {
            _PlayerMenu.queue => onQueue(),
            _PlayerMenu.library => onLibrary(),
            _PlayerMenu.settings => onSettings(),
            _PlayerMenu.open => onOpen(),
            _PlayerMenu.openIn => onOpenIn(),
            _PlayerMenu.speed => onSpeed(),
          },
          itemBuilder: (context) => <PopupMenuEntry<_PlayerMenu>>[
            const PopupMenuItem<_PlayerMenu>(
              value: _PlayerMenu.queue,
              child: Text('Cola de reproducción'),
            ),
            const PopupMenuItem<_PlayerMenu>(
              value: _PlayerMenu.library,
              child: Text('Biblioteca'),
            ),
            const PopupMenuItem<_PlayerMenu>(
              value: _PlayerMenu.settings,
              child: Text('Ajustes'),
            ),
            const PopupMenuDivider(),
            const PopupMenuItem<_PlayerMenu>(
              value: _PlayerMenu.open,
              child: Text('Abrir audio'),
            ),
            const PopupMenuItem<_PlayerMenu>(
              value: _PlayerMenu.openIn,
              child: Text('Abrir en otra plataforma'),
            ),
            const PopupMenuItem<_PlayerMenu>(
              value: _PlayerMenu.speed,
              child: Text('Velocidad de reproducción'),
            ),
          ],
        ),
      ],
    );
  }
}

/// Opciones del menú de la cabecera.
enum _PlayerMenu { queue, library, settings, open, openIn, speed }

/// Pantalla sin pista: la bienvenida y la puerta de entrada.
class _EmptyPlayer extends StatelessWidget {
  const _EmptyPlayer({required this.palette, required this.onOpen});

  final CyberHexPalette palette;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 26),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          CyberHexMark(palette: palette, size: 92),
          const SizedBox(height: ChSpace.lg),
          Text(
            'Tu música, en tu máquina',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'Righteous',
              fontSize: 21,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: ChSpace.sm),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Text(
              'Abre un archivo y CyberHex lo decodifica con su propio motor en '
              'Zig y C23. Nada sale de tu equipo.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                height: 1.55,
                color: palette.muted,
              ),
            ),
          ),
          const SizedBox(height: ChSpace.lg),
          FilledButton.icon(
            onPressed: onOpen,
            icon: const Icon(Icons.folder_open_rounded, size: 18),
            label: const Text('Abrir audio'),
          ),
        ],
      ),
    );
  }
}

/// Carátula en los estilos que no giran: cuadrada, redondeada y a sangre.
class _CoverFrame extends StatelessWidget {
  const _CoverFrame({required this.snapshot, required this.radius});

  final PlayerSnapshot snapshot;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final image = snapshot.cover;
    final palette = paletteOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = constraints.biggest.shortestSide;
        return SizedBox(
          width: side,
          height: side,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(radius),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: <Color>[
                      Color.lerp(palette.surfaceHigh, palette.accent, 0.22)!,
                      palette.surface,
                    ],
                  ),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: palette.accent.withValues(
                        alpha: snapshot.playing ? 0.30 : 0.14,
                      ),
                      blurRadius: snapshot.playing ? 64 : 30,
                      spreadRadius: snapshot.playing ? 6 : 1,
                    ),
                  ],
                ),
              ),
              if (image != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(radius),
                  child: Image.memory(
                    image,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    cacheWidth: 640,
                    errorBuilder: (_, _, _) => _fallback(side, palette),
                  ),
                )
              else
                _fallback(side, palette),
              if (snapshot.busy)
                ClipRRect(
                  borderRadius: BorderRadius.circular(radius),
                  child: ColoredBox(
                    color: palette.background.withValues(alpha: 0.55),
                    child: Center(
                      child: SizedBox(
                        width: 30,
                        height: 30,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.6,
                          color: palette.accent,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _fallback(double side, CyberHexPalette palette) {
    return Center(
      child: Icon(
        Icons.album_rounded,
        size: side * 0.32,
        color: palette.foreground.withValues(alpha: 0.55),
      ),
    );
  }
}

/// Disco de vinilo: gira mientras suena y no hay carátula.
class _Disc extends StatelessWidget {
  const _Disc({required this.spin, required this.snapshot});

  final AnimationController spin;
  final PlayerSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final palette = paletteOf(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final image = snapshot.cover;
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = constraints.biggest.shortestSide;
        final label = side * 0.30;
        return SizedBox(
          width: side,
          height: side,
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: palette.accent.withValues(
                        alpha: snapshot.playing ? 0.26 : 0.12,
                      ),
                      blurRadius: snapshot.playing ? 68 : 34,
                      spreadRadius: snapshot.playing ? 10 : 2,
                    ),
                  ],
                ),
              ),
              if (image != null)
                ClipOval(
                  child: Image.memory(
                    image,
                    width: side,
                    height: side,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    cacheWidth: 640,
                    errorBuilder: (_, _, _) =>
                        _vinyl(side, label, reduceMotion, palette),
                  ),
                )
              else
                _vinyl(side, label, reduceMotion, palette),
              if (snapshot.busy)
                Container(
                  width: side,
                  height: side,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: palette.background.withValues(alpha: 0.62),
                  ),
                  child: Center(
                    child: SizedBox(
                      width: 30,
                      height: 30,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.6,
                        color: palette.accent,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _vinyl(
    double side,
    double label,
    bool reduceMotion,
    CyberHexPalette palette,
  ) {
    return RotationTransition(
      turns: reduceMotion ? const AlwaysStoppedAnimation(0.08) : spin,
      child: Container(
        width: side,
        height: side,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: SweepGradient(
            colors: <Color>[
              palette.surfaceHigh,
              palette.surface,
              Color.lerp(palette.surface, palette.accent, 0.30)!,
              palette.surface,
              palette.surfaceHigh,
            ],
            stops: const <double>[0, 0.28, 0.5, 0.74, 1],
          ),
          border: Border.all(
            color: palette.border.withValues(alpha: 0.8),
            width: 1,
          ),
        ),
        child: Center(
          child: Container(
            width: label,
            height: label,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: palette.background,
              border: Border.all(color: palette.border.withValues(alpha: 0.7)),
            ),
            child: Icon(
              snapshot.hasTrack
                  ? Icons.graphic_eq_rounded
                  : Icons.music_note_rounded,
              size: label * 0.46,
              color: snapshot.hasTrack ? palette.accent : palette.muted,
            ),
          ),
        ),
      ),
    );
  }
}

/// Título, artista y sello técnico: la única cabecera de texto de la pantalla.
class _TrackInfo extends StatelessWidget {
  const _TrackInfo({required this.snapshot});

  final PlayerSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final palette = paletteOf(context);
    final subtitle = <String>[
      snapshot.artist,
      snapshot.album,
    ].where((part) => part.isNotEmpty).join(' · ');
    final format = _formatOf(snapshot);
    return Column(
      children: <Widget>[
        Text(
          snapshot.title,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: chTitle(palette, size: 21),
        ),
        if (subtitle.isNotEmpty) ...<Widget>[
          const SizedBox(height: 3),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: palette.muted),
          ),
        ],
        const SizedBox(height: 5),
        Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            if (format != null) ...<Widget>[
              _FormatPill(palette: palette, label: format),
              const SizedBox(width: 6),
            ],
            Text(
              '${_clock(snapshot.duration)} · motor nativo 48 kHz',
              style: chMono(palette, size: 10),
            ),
          ],
        ),
      ],
    );
  }

  /// Formato real del archivo que suena (FLAC, MP3, OPUS…), si se conoce.
  static String? _formatOf(PlayerSnapshot snapshot) {
    final index = snapshot.queueIndex;
    if (index < 0 || index >= snapshot.queue.length) return null;
    final path = snapshot.queue[index].path;
    final dot = path.lastIndexOf('.');
    if (dot < 0 || dot >= path.length - 1) return null;
    final ext = path.substring(dot + 1).toLowerCase();
    if (ext.length > 5) return null;
    return ext.toUpperCase();
  }
}

/// Sello del formato de audio junto a la duración.
class _FormatPill extends StatelessWidget {
  const _FormatPill({required this.palette, required this.label});

  final CyberHexPalette palette;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: palette.accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(ChRadius.pill),
        border: Border.all(color: palette.accent.withValues(alpha: 0.30)),
      ),
      child: Text(
        label,
        style: chMono(
          palette,
          size: 8.5,
          weight: FontWeight.w700,
          color: palette.accent,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

/// Barra de posición con los tiempos en monoespaciada.
class _SeekBar extends StatelessWidget {
  const _SeekBar({
    required this.position,
    required this.snapshot,
    required this.dragging,
    required this.dragPosition,
    required this.onChangeStart,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final ValueListenable<double> position;
  final PlayerSnapshot snapshot;
  final bool dragging;
  final double dragPosition;
  final ValueChanged<double> onChangeStart;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final palette = paletteOf(context);
    final duration = math.max(snapshot.duration, 0.001);
    final enabled = snapshot.hasTrack && !snapshot.busy;
    return ValueListenableBuilder<double>(
      valueListenable: position,
      builder: (context, value, _) {
        final current = (dragging ? dragPosition : value).clamp(0.0, duration);
        return Column(
          children: <Widget>[
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 4,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
              ),
              child: Slider(
                value: current.toDouble(),
                max: duration,
                onChangeStart: enabled ? onChangeStart : null,
                onChanged: enabled ? onChanged : null,
                onChangeEnd: enabled ? onChangeEnd : null,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text(
                    _clock(current.toDouble()),
                    style: chMono(
                      palette,
                      size: 10,
                      color: dragging ? palette.accent : palette.muted,
                    ),
                  ),
                  Text(
                    snapshot.hasTrack ? _clock(snapshot.duration) : '--:--',
                    style: chMono(palette, size: 10),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Transporte estándar: aleatorio · anterior · play · siguiente · repetir.
class _Transport extends StatelessWidget {
  const _Transport({
    required this.snapshot,
    required this.onToggle,
    required this.onPrevious,
    required this.onNext,
    required this.onShuffle,
    required this.onRepeat,
  });

  final PlayerSnapshot snapshot;
  final VoidCallback onToggle;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onShuffle;
  final VoidCallback onRepeat;

  @override
  Widget build(BuildContext context) {
    final palette = paletteOf(context);
    final enabled = snapshot.hasTrack && !snapshot.busy;
    final repeat = snapshot.repeatMode;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        ChToggleIcon(
          icon: Icons.shuffle_rounded,
          active: snapshot.shuffle,
          tooltip: snapshot.shuffle
              ? 'Aleatorio activado · quitar'
              : 'Aleatorio desactivado · activar',
          onPressed: onShuffle,
        ),
        const SizedBox(width: 2),
        IconButton(
          onPressed: enabled ? onPrevious : null,
          tooltip: 'Anterior',
          iconSize: 27,
          icon: Icon(Icons.skip_previous_rounded, color: palette.foreground),
        ),
        const SizedBox(width: 4),
        ChPlayButton(
          playing: snapshot.playing,
          busy: snapshot.busy,
          onPressed: enabled ? onToggle : null,
          size: 68,
        ),
        const SizedBox(width: 4),
        IconButton(
          onPressed: enabled ? onNext : null,
          tooltip: 'Siguiente',
          iconSize: 27,
          icon: Icon(Icons.skip_next_rounded, color: palette.foreground),
        ),
        const SizedBox(width: 2),
        ChToggleIcon(
          icon: repeat == 2 ? Icons.repeat_one_rounded : Icons.repeat_rounded,
          active: repeat != 0,
          tooltip: switch (repeat) {
            1 => 'Repetir todo · una sola',
            2 => 'Repetir una · apagar',
            _ => 'Repetición apagada · repetir todo',
          },
          onPressed: onRepeat,
        ),
      ],
    );
  }
}

/// Volumen en una línea: icono de silencio, deslizador y porcentaje.
class _VolumeRow extends StatelessWidget {
  const _VolumeRow({
    required this.volume,
    required this.boost,
    required this.onVolume,
    required this.onMute,
    required this.onBoost,
  });

  final double volume;
  final double boost;
  final ValueChanged<double> onVolume;
  final VoidCallback onMute;
  final VoidCallback onBoost;

  @override
  Widget build(BuildContext context) {
    final palette = paletteOf(context);
    final muted = volume <= 0.001;
    final boosted = boost > 1.0001;
    final effective = (volume * boost * 100).round();
    return Row(
      children: <Widget>[
        IconButton(
          onPressed: onMute,
          tooltip: muted ? 'Activar sonido' : 'Silenciar',
          icon: Icon(
            muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
            size: 20,
            color: muted ? palette.accent : palette.muted,
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
            ),
            child: Slider(
              value: volume.clamp(0.0, 1.0).toDouble(),
              onChanged: onVolume,
            ),
          ),
        ),
        IconButton(
          onPressed: onBoost,
          tooltip: boosted
              ? 'Refuerzo de volumen: ${(boost * 100).round()} %'
              : 'Refuerzo de volumen',
          icon: Icon(
            Icons.bolt_rounded,
            size: 20,
            color: boosted ? palette.accent : palette.muted,
          ),
        ),
        SizedBox(
          width: 40,
          child: Text(
            '$effective%',
            textAlign: TextAlign.end,
            style: chMono(
              palette,
              size: 9.5,
              color: boosted ? palette.accent : null,
            ),
          ),
        ),
      ],
    );
  }
}

/// Herramientas secundarias: ecualizador, acciones configurables y ambiente.
class _ToolStrip extends StatelessWidget {
  const _ToolStrip({
    required this.actions,
    required this.palette,
    required this.hasTrack,
    required this.onAction,
    required this.onEq,
    required this.soundscape,
    required this.onSoundscape,
  });

  final Set<PlayerAction> actions;
  final CyberHexPalette palette;
  final bool hasTrack;
  final void Function(PlayerAction action) onAction;
  final VoidCallback onEq;
  final SoundscapePreset soundscape;
  final VoidCallback onSoundscape;

  @override
  Widget build(BuildContext context) {
    final soundOn = soundscape != SoundscapePreset.off;
    final tools = <_Tool>[
      _Tool(
        icon: Icons.equalizer_rounded,
        label: 'Ecualizador',
        onTap: onEq,
        enabled: true,
        active: false,
      ),
      for (final action in PlayerAction.values)
        if (actions.contains(action))
          _Tool(
            icon: action.icon,
            label: action.label,
            onTap: () => onAction(action),
            enabled: hasTrack || action == PlayerAction.share,
            active: false,
          ),
      _Tool(
        icon: soundOn ? Icons.water_drop_rounded : Icons.nights_stay_outlined,
        label: switch (soundscape) {
          SoundscapePreset.off => 'Ambiente',
          SoundscapePreset.rain => 'Lluvia',
          SoundscapePreset.brown => 'Marrón',
          SoundscapePreset.vinyl => 'Vinilo',
        },
        onTap: onSoundscape,
        enabled: true,
        active: soundOn,
      ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth / tools.length;
        return Row(
          children: <Widget>[
            for (var i = 0; i < tools.length; i++)
              SizedBox(
                width: width,
                child: _ToolButton(tool: tools[i], palette: palette),
              ),
          ],
        );
      },
    );
  }
}

class _Tool {
  const _Tool({
    required this.icon,
    required this.label,
    required this.onTap,
    required this.enabled,
    required this.active,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool enabled;
  final bool active;
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({required this.tool, required this.palette});

  final _Tool tool;
  final CyberHexPalette palette;

  @override
  Widget build(BuildContext context) {
    final color = !tool.enabled
        ? palette.muted.withValues(alpha: 0.55)
        : tool.active
        ? palette.accent
        : palette.foreground.withValues(alpha: 0.86);
    return Tooltip(
      message: tool.label,
      child: InkWell(
        onTap: tool.enabled ? tool.onTap : null,
        borderRadius: BorderRadius.circular(ChRadius.md),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(tool.icon, size: 19, color: color),
              const SizedBox(height: 3),
              Text(
                tool.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 8.5, color: color, height: 1.2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tocadiscos: el vinilo gira sobre el plato y un brazo lo acompaña.
class _Turntable extends StatelessWidget {
  const _Turntable({required this.spin, required this.snapshot});

  final AnimationController spin;
  final PlayerSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final palette = paletteOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = constraints.biggest.shortestSide;
        return SizedBox(
          width: side,
          height: side,
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              Container(
                width: side,
                height: side,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: <Color>[palette.surfaceHigh, palette.surface],
                  ),
                  border: Border.all(
                    color: palette.foreground.withValues(alpha: 0.08),
                    width: 2,
                  ),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.35),
                      blurRadius: 24,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: side * 0.92,
                height: side * 0.92,
                child: _Disc(spin: spin, snapshot: snapshot),
              ),
              Positioned(
                top: side * 0.02,
                right: side * 0.06,
                child: Transform.rotate(
                  angle: 0.35,
                  child: Container(
                    width: side * 0.055,
                    height: side * 0.46,
                    decoration: BoxDecoration(
                      color: palette.muted,
                      borderRadius: BorderRadius.circular(6),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.30),
                          blurRadius: 6,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Rueda de iPod: arriba/anterior, abajo/siguiente, lados ±10 s, centro play.
class _ClickWheel extends StatelessWidget {
  const _ClickWheel({
    required this.palette,
    required this.playing,
    required this.busy,
    required this.onToggle,
    required this.onPrevious,
    required this.onNext,
    required this.onBack,
    required this.onForward,
  });

  final CyberHexPalette palette;
  final bool playing;
  final bool busy;
  final VoidCallback onToggle;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onBack;
  final VoidCallback onForward;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SizedBox(
        width: 220,
        height: 220,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[palette.surfaceHigh, palette.surface],
            ),
            border: Border.all(
              color: palette.foreground.withValues(alpha: 0.10),
              width: 2,
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.28),
                blurRadius: 20,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              Positioned(
                top: 4,
                child: IconButton(
                  tooltip: 'Anterior',
                  onPressed: onPrevious,
                  icon: Icon(
                    Icons.keyboard_arrow_up_rounded,
                    size: 30,
                    color: palette.muted,
                  ),
                ),
              ),
              Positioned(
                bottom: 4,
                child: IconButton(
                  tooltip: 'Siguiente',
                  onPressed: onNext,
                  icon: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 30,
                    color: palette.muted,
                  ),
                ),
              ),
              Positioned(
                left: 4,
                child: IconButton(
                  tooltip: 'Retroceder 10 s',
                  onPressed: onBack,
                  icon: Icon(
                    Icons.replay_10_rounded,
                    size: 26,
                    color: palette.muted,
                  ),
                ),
              ),
              Positioned(
                right: 4,
                child: IconButton(
                  tooltip: 'Avanzar 10 s',
                  onPressed: onForward,
                  icon: Icon(
                    Icons.forward_10_rounded,
                    size: 26,
                    color: palette.muted,
                  ),
                ),
              ),
              ChPlayButton(
                playing: playing,
                busy: busy,
                onPressed: onToggle,
                size: 64,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Reloj del estilo Nocturno; se actualiza solo cada 20 s.
class _BedsideClock extends StatefulWidget {
  const _BedsideClock({required this.palette});

  final CyberHexPalette palette;

  @override
  State<_BedsideClock> createState() => _BedsideClockState();
}

class _BedsideClockState extends State<_BedsideClock> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final h = now.hour.toString().padLeft(2, '0');
    final m = now.minute.toString().padLeft(2, '0');
    return Text(
      '$h:$m',
      textAlign: TextAlign.center,
      style: chMono(
        widget.palette,
        size: 52,
        weight: FontWeight.w300,
        color: widget.palette.foreground.withValues(alpha: 0.85),
      ),
    );
  }
}

/// Selector de estilos del reproductor, al estilo de Mochy.
class _StylePickerSheet extends StatelessWidget {
  const _StylePickerSheet({required this.theme});

  final ThemeController theme;

  static IconData _icon(PlayerLayout layout) => switch (layout) {
    PlayerLayout.flagship => Icons.blur_on_rounded,
    PlayerLayout.classic => Icons.album_rounded,
    PlayerLayout.turntable => Icons.radio_rounded,
    PlayerLayout.ipod => Icons.radio_button_checked_rounded,
    PlayerLayout.poster => Icons.image_rounded,
    PlayerLayout.timeline => Icons.timeline_rounded,
    PlayerLayout.lyrics => Icons.lyrics_rounded,
    PlayerLayout.bedside => Icons.bedtime_rounded,
    PlayerLayout.video => Icons.play_circle_outline_rounded,
    PlayerLayout.minimal => Icons.crop_square_rounded,
    PlayerLayout.neon => Icons.blur_circular_rounded,
    PlayerLayout.cinema => Icons.theaters_rounded,
  };

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: theme,
      builder: (context, _) {
        final palette = theme.palette;
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text('Estilo del reproductor', style: chTitle(palette, size: 18)),
                const SizedBox(height: 3),
                Text(
                  'Mantén pulsado el reproductor para volver a abrirlo.',
                  style: TextStyle(fontSize: 11.5, color: palette.muted),
                ),
                const SizedBox(height: 12),
                GridView.count(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: 3,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 1.02,
                  children: <Widget>[
                    for (final layout in PlayerLayout.values)
                      _StyleCard(
                        palette: palette,
                        layout: layout,
                        icon: _icon(layout),
                        selected: theme.playerLayout == layout,
                        onTap: () {
                          chHaptic();
                          theme.setPlayerLayout(layout);
                          Navigator.of(context).maybePop();
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _StyleCard extends StatelessWidget {
  const _StyleCard({
    required this.palette,
    required this.layout,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final CyberHexPalette palette;
  final PlayerLayout layout;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? palette.accent.withValues(alpha: 0.16)
          : palette.surfaceHigh,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected
                  ? palette.accent
                  : palette.foreground.withValues(alpha: 0.07),
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(
                icon,
                size: 25,
                color: selected ? palette.accent : palette.muted,
              ),
              const SizedBox(height: 5),
              Text(
                layout.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: selected ? palette.accent : palette.foreground,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                layout.hint,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 8.5,
                  height: 1.15,
                  color: palette.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _clock(double seconds) {
  final total = seconds.isFinite ? seconds.floor() : 0;
  final minutes = total ~/ 60;
  final rest = total % 60;
  return '$minutes:${rest.toString().padLeft(2, '0')}';
}
