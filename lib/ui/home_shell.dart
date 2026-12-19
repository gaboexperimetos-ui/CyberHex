import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/favorites_store.dart';
import '../core/home_tab_store.dart';
import '../core/player_controller.dart';
import '../core/playlist_store.dart';
import '../core/radio_store.dart';
import '../core/services/streaming_sources.dart';
import '../core/sleep_timer.dart';
import '../core/stats_store.dart';
import '../core/theme_controller.dart';
import '../platform/connections.dart';
import '../platform/desktop_channel.dart';
import '../theme.dart';
import 'home_page.dart';
import 'kit/ch_kit.dart';
import 'library_page.dart';
import 'mini_player.dart';
import 'now_playing_route.dart';
import 'playlists_page.dart';
import 'profile_page.dart';
import 'radio_page.dart';
import 'search_sheet.dart';
import 'settings_page.dart';
import 'stats_page.dart';
import 'streaming_page.dart';

/// Armazón de la app: cuatro pestañas, barra inferior y mini-reproductor.
///
/// Cada pestaña conserva su estado (se apilan en un [IndexedStack]) y los
/// almacenes viven aquí para que biblioteca, listas, estadísticas e inicio
/// compartan la misma instancia. El reproductor completo se abre encima,
/// deslizando desde abajo, y vuelve a la pestaña que estuviera activa.
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.controller,
    required this.theme,
    this.desktop,
    this.connections,
    this.tabs,
  });

  final PlayerController controller;
  final ThemeController theme;
  final DesktopChannel? desktop;
  final CyberHexConnections? connections;

  /// Se inyecta en las pruebas; en producción el armazón crea el suyo.
  final HomeTabStore? tabs;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  late final HomeTabStore _tabs = widget.tabs ?? HomeTabStore();
  late final bool _ownsTabs = widget.tabs == null;

  late final PlaylistStore _playlists = PlaylistStore();
  late final StatsStore _stats = StatsStore();
  late final FavoritesStore _favorites = FavoritesStore();
  late final LongTrackMemory _longTracks = LongTrackMemory();
  late final RadioStore _radio = RadioStore();
  late final StreamingStore _streaming = StreamingStore();

  /// Temporizador para dormir: vive aquí para sobrevivir al cierre del
  /// reproductor a pantalla completa.
  late final SleepTimer _sleep = SleepTimer(widget.controller);

  int get _index => _tabs.tab;

  String? _albumFocus;
  String? _artistFocus;
  int _libraryFocus = 0;

  void _openAlbum(String album) {
    setState(() {
      _albumFocus = album;
      _artistFocus = null;
      _libraryFocus++;
    });
    _tabs.setTab(2);
  }

  void _openArtist(String artist) {
    setState(() {
      _artistFocus = artist;
      _albumFocus = null;
      _libraryFocus++;
    });
    _tabs.setTab(2);
  }

  @override
  void initState() {
    super.initState();
    _tabs.addListener(_onTabChanged);
    unawaited(_tabs.load());
    // Si se inyectan, las páginas no cargan los almacenes por su cuenta: lo
    // hace el armazón, una sola vez, sin bloquear el primer frame.
    unawaited(_playlists.load());
    unawaited(_stats.load());
    unawaited(_favorites.load());
    unawaited(_longTracks.load());
  }

  void _onTabChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _tabs.removeListener(_onTabChanged);
    if (_ownsTabs) _tabs.dispose();
    _playlists.dispose();
    _stats.dispose();
    _favorites.dispose();
    _longTracks.dispose();
    _radio.dispose();
    _streaming.dispose();
    _sleep.dispose();
    super.dispose();
  }

  void _select(int index) {
    if (index == _index) return;
    chHaptic();
    _tabs.setTab(index);
  }

  void _openPlayer() {
    openNowPlaying(
      context,
      controller: widget.controller,
      theme: widget.theme,
      desktop: widget.desktop,
      connections: widget.connections,
      sleepTimer: _sleep,
    );
  }

  void _openRadio() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RadioPage(
          store: _radio,
          controller: widget.controller,
          onOpenPlayer: _openPlayer,
        ),
      ),
    );
  }

  void _openStreaming() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StreamingPage(
          store: _streaming,
          controller: widget.controller,
          onOpenPlayer: _openPlayer,
        ),
      ),
    );
  }

  void _openPlaylists() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlaylistsPage(
          controller: widget.controller,
          store: _playlists,
          stats: _stats,
          onOpenPlayer: _openPlayer,
        ),
      ),
    );
  }

  void _openSettingsPage() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsPage(
          theme: widget.theme,
          player: widget.controller,
          desktop: widget.desktop,
          connections: widget.connections,
        ),
      ),
    );
  }

  Future<void> _openStats() async {
    await _stats.load();
    if (!mounted) return;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => StatsPage(stats: _stats)));
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.theme.palette;
    final size = MediaQuery.sizeOf(context);
    // En ventanas anchas (PC) la navegación pasa a una barra lateral: la
    // barra inferior se queda para el móvil. El umbral deja intacta la
    // disposición de una ventana de 800 px.
    final wide = size.width >= 900 && size.width > size.height;
    final navigationBar = _navigationBar(palette);
    final content = Column(
      children: [
        Expanded(
          child: IndexedStack(
            index: _index,
            children: [
              HomePage(
                controller: widget.controller,
                theme: widget.theme,
                stats: _stats,
                onOpenPlayer: _openPlayer,
                onOpenLibrary: () => _select(2),
                onOpenPlaylists: _openPlaylists,
                onOpenRadio: _openRadio,
                onOpenStreaming: _openStreaming,
                onOpenStats: () => unawaited(_openStats()),
                onOpenAlbum: _openAlbum,
                onOpenArtist: _openArtist,
              ),
              SearchPage(controller: widget.controller, stats: _stats),
              LibraryPage(
                controller: widget.controller,
                playlists: _playlists,
                stats: _stats,
                favorites: _favorites,
                longTracks: _longTracks,
                onOpenPlayer: _openPlayer,
                showMiniPlayer: false,
                focusAlbum: _albumFocus,
                focusArtist: _artistFocus,
                focusRequest: _libraryFocus,
              ),
              ProfilePage(
                controller: widget.controller,
                theme: widget.theme,
                stats: _stats,
                onOpenPlaylists: _openPlaylists,
                onOpenRadio: _openRadio,
                onOpenStreaming: _openStreaming,
                onOpenStats: () => unawaited(_openStats()),
                onOpenSettings: _openSettingsPage,
              ),
            ],
          ),
        ),
        // En pantalla ancha la barra de escritorio sustituye al mini-reproductor.
        if (!wide)
          MiniPlayer(controller: widget.controller, onOpen: _openPlayer),
      ],
    );
    // Una sola forma de árbol: el contenido vive siempre en el tercer hueco de
    // la fila. Al cruzar el umbral solo se sustituyen los dos primeros huecos
    // (barra lateral ↔ hueco vacío), así que las páginas no se recrean ni
    // pierden su estado al cambiar el tamaño de la ventana.
    final scaffold = Scaffold(
      body: Row(
        children: [
          if (wide) _navigationRail(palette) else const SizedBox.shrink(),
          Expanded(child: content),
        ],
      ),
      bottomNavigationBar: wide
          ? DesktopPlayerBar(
              controller: widget.controller,
              onOpen: _openPlayer,
            )
          : navigationBar,
    );
    // Atajos de escritorio: Ctrl/⌘ + 1..4 salta de pestaña sin soltar el
    // teclado. Los dígitos solos se dejan libres para los campos de búsqueda.
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        for (var i = 0; i < 4; i++) ...<ShortcutActivator, VoidCallback>{
          SingleActivator(_digits[i], control: true): () => _select(i),
          SingleActivator(_digits[i], meta: true): () => _select(i),
        },
      },
      child: Focus(autofocus: true, child: scaffold),
    );
  }

  static const List<LogicalKeyboardKey> _digits = <LogicalKeyboardKey>[
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
  ];

  Widget _navigationBar(CyberHexPalette palette) {
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: palette.surface.withValues(
                alpha: palette.isDark ? 0.74 : 0.84,
              ),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: palette.foreground.withValues(alpha: 0.10),
              ),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: palette.isDark ? 0.34 : 0.10,
                  ),
                  blurRadius: 26,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: NavigationBarTheme(
              data: _navigationTheme(palette),
              child: NavigationBar(
                height: 66,
                elevation: 0,
                backgroundColor: Colors.transparent,
                selectedIndex: _index,
                onDestinationSelected: _select,
                destinations: _destinations,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _navigationRail(CyberHexPalette palette) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomLeft,
          colors: <Color>[
            Color.lerp(palette.surface, palette.primary, 0.30)!,
            palette.surface,
            palette.background,
          ],
          stops: const <double>[0, 0.55, 1],
        ),
        border: Border(
          right: BorderSide(color: palette.foreground.withValues(alpha: 0.06)),
        ),
      ),
      child: NavigationRailTheme(
        data: NavigationRailThemeData(
          backgroundColor: Colors.transparent,
          indicatorColor: palette.accent.withValues(alpha: 0.16),
          indicatorShape: const StadiumBorder(),
          useIndicator: true,
          selectedIconTheme: IconThemeData(color: palette.accent, size: 22),
          unselectedIconTheme: IconThemeData(color: palette.muted, size: 22),
          selectedLabelTextStyle: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.1,
            color: palette.foreground,
          ),
          unselectedLabelTextStyle: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            letterSpacing: -0.1,
            color: palette.muted,
          ),
        ),
        child: NavigationRail(
          extended: true,
          minExtendedWidth: 214,
          labelType: NavigationRailLabelType.none,
          groupAlignment: -0.72,
          selectedIndex: _index,
          onDestinationSelected: _select,
          leading: _RailBrand(palette: palette),
          trailing: _RailEngine(palette: palette),
          destinations: const <NavigationRailDestination>[
            NavigationRailDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded),
              label: Text('Inicio'),
            ),
            NavigationRailDestination(
              icon: Icon(Icons.search_rounded),
              selectedIcon: Icon(Icons.manage_search_rounded),
              label: Text('Buscar'),
            ),
            NavigationRailDestination(
              icon: Icon(Icons.library_music_outlined),
              selectedIcon: Icon(Icons.library_music_rounded),
              label: Text('Biblioteca'),
            ),
            NavigationRailDestination(
              icon: Icon(Icons.person_outline_rounded),
              selectedIcon: Icon(Icons.person_rounded),
              label: Text('Perfil'),
            ),
          ],
        ),
      ),
    );
  }

  NavigationBarThemeData _navigationTheme(CyberHexPalette palette) {
    return NavigationBarThemeData(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      indicatorColor: palette.accent.withValues(alpha: 0.18),
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 10.5,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? palette.accent : palette.muted,
        );
      }),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return IconThemeData(
          size: 24,
          color: selected ? palette.accent : palette.muted,
        );
      }),
    );
  }

  static const List<NavigationDestination> _destinations =
      <NavigationDestination>[
        NavigationDestination(
          icon: Icon(Icons.home_outlined),
          selectedIcon: Icon(Icons.home_rounded),
          label: 'Inicio',
        ),
        NavigationDestination(
          icon: Icon(Icons.search_rounded),
          selectedIcon: Icon(Icons.manage_search_rounded),
          label: 'Buscar',
        ),
        NavigationDestination(
          icon: Icon(Icons.library_music_outlined),
          selectedIcon: Icon(Icons.library_music_rounded),
          label: 'Biblioteca',
        ),
        NavigationDestination(
          icon: Icon(Icons.person_outline_rounded),
          selectedIcon: Icon(Icons.person_rounded),
          label: 'Perfil',
        ),
      ];
}

/// Marca de la barra lateral: sello hexagonal y palabra.
class _RailBrand extends StatelessWidget {
  const _RailBrand({required this.palette});

  final CyberHexPalette palette;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 178,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 24, 18, 26),
        child: Row(
          children: <Widget>[
            CyberHexMark(palette: palette, size: 44),
            const SizedBox(width: 10),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text.rich(
                    TextSpan(
                      style: TextStyle(
                        fontFamily: 'Righteous',
                        fontSize: 15,
                        letterSpacing: 1.0,
                        color: palette.foreground,
                      ),
                      children: <InlineSpan>[
                        const TextSpan(text: 'CYBER'),
                        TextSpan(
                          text: 'HEX',
                          style: TextStyle(color: palette.accent),
                        ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'AUDIO ENGINE',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: chMono(palette, size: 7.5, letterSpacing: 0.9),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Ficha técnica al pie de la barra lateral.
class _RailEngine extends StatelessWidget {
  const _RailEngine({required this.palette});

  final CyberHexPalette palette;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 178,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 18),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: palette.surfaceHigh.withValues(alpha: 0.32),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: palette.foreground.withValues(alpha: 0.06),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: palette.accent,
                      shape: BoxShape.circle,
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: palette.accent.withValues(alpha: 0.7),
                          blurRadius: 7,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      'MOTOR NATIVO',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: chEyebrow(palette, size: 8, color: palette.accent),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              Text(
                '48 kHz · 24 bit',
                style: chMono(palette, size: 10, color: palette.foreground),
              ),
              const SizedBox(height: 2),
              Text(
                'FLAC · WAV · MP3 · OGG',
                style: chMono(palette, size: 8, color: palette.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
