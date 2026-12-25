import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../core/enrichment_prefs.dart';
import '../core/enrichment_store.dart';
import '../core/favorites_store.dart';
import '../core/library_cache_store.dart';
import '../core/library_refresh.dart';
import '../core/library_root_store.dart';
import '../core/library_view_store.dart';
import '../core/player_api.dart';
import '../core/player_controller.dart';
import '../core/playlist_store.dart';
import '../core/radio_store.dart';
import '../core/services/library_enricher.dart';
import '../core/services/streaming_sources.dart';
import '../core/session_store.dart';
import '../core/stats_store.dart';
import '../core/text_search.dart';
import '../theme.dart';
import 'audio_export_sheet.dart';
import 'design/ch_ambient.dart';
import 'downloader_page.dart';
import 'kit/ch_kit.dart';
import 'network_page.dart';
import 'platforms_page.dart';
import 'radio_page.dart';
import 'mini_player.dart';
import 'playlists_page.dart';
import 'stats_page.dart';
import 'streaming_page.dart';
import 'video_extractor_page.dart';

/// Cómo se ordena la lista.
enum LibrarySort { title, artist, album, duration, download }

/// Pestañas de la biblioteca.
enum LibraryTab { songs, albums, artists, folders, favorites }

/// Acciones del menú contextual de una pista.
enum _TrackAction {
  playNow,
  playNext,
  enqueue,
  favorite,
  betterQuality,
  hide,
  delete,
  details,
}

/// Pantalla de biblioteca: escanea una carpeta con el núcleo y la presenta por
/// canciones, álbumes, artistas, carpetas y favoritos.
///
/// El núcleo solo entrega rutas (ver `docs/INFORME.md`), así que artista y
/// álbum se deducen de la jerarquía de carpetas:
/// `<raíz>/Artista/Álbum/pista.flac` → artista y álbum; si el archivo está
/// suelto en la raíz, ambos quedan sin clasificar.
class LibraryPage extends StatefulWidget {
  const LibraryPage({
    super.key,
    required this.controller,
    this.favorites,
    this.initialRoot,
    this.playlists,
    this.stats,
    this.longTracks,
    this.onOpenPlayer,
    this.showMiniPlayer = true,
    this.focusAlbum,
    this.focusArtist,
    this.focusRequest = 0,
  });

  final PlayerController controller;

  /// Almacenes compartidos con el resto de la app (listas, estadísticas y la
  /// memoria de posición en pistas largas). Si faltan, la página crea los suyos.
  final PlaylistStore? playlists;
  final StatsStore? stats;
  final LongTrackMemory? longTracks;

  /// Se inyecta en las pruebas; en producción la página crea la suya.
  final FavoritesStore? favorites;

  /// Carpeta a escanear nada más abrir. Solo lo usan las pruebas.
  final String? initialRoot;

  /// Abre el reproductor completo desde el mini-reproductor. Si falta (página
  /// usada suelta), se vuelve a la raíz de la pila.
  final VoidCallback? onOpenPlayer;

  /// Si es `false`, el mini-reproductor lo dibuja el armazón que contiene la
  /// página (así no se duplica cuando la biblioteca es una pestaña).
  final bool showMiniPlayer;

  /// Álbum por el que saltar al abrirse (lo pide la sección Álbumes de Inicio).
  final String? focusAlbum;

  /// Artista por el que saltar al abrirse (lo pide la sección Artistas).
  final String? focusArtist;

  /// Cambia cuando el armazón quiere forzar el salto; así tocar dos álbumes
  /// distintos seguidos vuelve a aplicar el foco.
  final int focusRequest;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const List<String> _tabLabels = <String>[
    'Canciones',
    'Álbumes',
    'Artistas',
    'Carpetas',
    'Favoritos',
  ];
  late final TabController _tabs = TabController(
    length: LibraryTab.values.length,
    vsync: this,
  )..addListener(_onTabChanged);

  late final FavoritesStore _favorites = widget.favorites ?? FavoritesStore();

  late final LongTrackMemory _longTracks =
      widget.longTracks ?? LongTrackMemory();

  final Map<String, double> _durations = <String, double>{};
  int _durRev = 0;
  int _favRev = 0;
  List<_Entry>? _visibleCache;
  List<_Entry>? _visibleSource;
  String _visibleQuery = '';
  LibraryTab? _visibleTab;
  LibrarySort? _visibleSort;
  bool _visibleHideShort = false;
  int _visibleFavRev = -1;
  int _visibleDurRev = -1;
  final TextEditingController _search = TextEditingController();

  final EnrichmentStore _enrichment = EnrichmentStore();
  final EnrichmentPrefs _enrichmentPrefs = EnrichmentPrefs();
  bool _enriching = false;
  EnrichmentProgress? _enrichProgress;

  String? _root;
  List<LibraryTrack> _tracks = const <LibraryTrack>[];
  List<_Entry> _entries = const <_Entry>[];
  String _query = '';
  LibrarySort _sort = LibrarySort.title;
  bool _hideShort = false;
  bool _scanning = false;
  String? _error;
  int _scanId = 0;
  final LibraryRootStore _rootStore = LibraryRootStore();
  final LibraryCacheStore _cacheStore = LibraryCacheStore();
  final LibraryViewStore _viewStore = LibraryViewStore();
  DateTime? _lastScanAt;

  /// Selección múltiple: activa con pulsación larga, permite reproducir, poner
  /// en cola, marcar favorito, quitar de la biblioteca o borrar en bloque.
  bool _selectionMode = false;
  final Set<String> _selectedPaths = <String>{};
  bool _deletingSelection = false;

  PlayerController get _controller => widget.controller;

  LibraryTab get _tab => LibraryTab.values[_tabs.index];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.longTracks == null) _longTracks.load();
    _favorites.addListener(_onFavoritesChanged);
    if (widget.favorites == null) {
      // Sin await: la lista se pinta sin favoritos y se repinta al llegar.
      unawaited(_favorites.load());
    }
    _controller.addListener(_onPlayerChanged);
    libraryRefresh.addListener(_onLibraryRefresh);
    unawaited(
      _enrichment.ensureLoaded().then((_) {
        // Si el escaneo silencioso terminó antes, aplica lo ya enriquecido.
        if (mounted && _tracks.isNotEmpty) setState(_rebuildEntries);
      }),
    );
    unawaited(_enrichmentPrefs.ensureLoaded());
    // Recupera el orden y el filtro elegidos la última vez. Hasta que llegan
    // se pinta el orden por defecto; luego se repinta sin parpadeo visible.
    // Las pruebas pasan `initialRoot`; ahí no se toca el disco.
    if (widget.initialRoot == null) {
      unawaited(
        _viewStore.load().then((_) {
          if (!mounted) return;
          final index = _viewStore.sort.clamp(0, LibrarySort.values.length - 1);
          setState(() {
            _sort = LibrarySort.values[index];
            _hideShort = _viewStore.hideShort;
          });
        }),
      );
    }
    final root = widget.initialRoot;
    if (root != null) {
      unawaited(_scan(root));
    } else {
      // Sin carpeta explícita: recupera la última y busca música nueva. Si no
      // hay ninguna guardada, en Android recorre todo el teléfono solo.
      unawaited(
        _restoreRoot().then((found) {
          if (!mounted || found || _scanning || _root != null) return;
          if (Platform.isAndroid) unawaited(_autoDetect());
        }),
      );
    }
    if (widget.focusRequest > 0) _applyFocus();
  }

  /// Reescanea la carpeta recordada para detectar música añadida desde fuera.
  /// Devuelve `true` si había una carpeta guardada y se lanzó el escaneo.
  Future<bool> _restoreRoot() async {
    final saved = await _rootStore.load();
    if (!mounted || saved == null || saved.isEmpty) return false;
    if (_root != null || _scanning) return false;
    // Pinta de inmediato la última biblioteca conocida; el escaneo silencioso
    // que sigue la actualiza sin dejar la pantalla en blanco.
    if (widget.initialRoot == null) {
      await _cacheStore.load();
      if (mounted &&
          _root == null &&
          _cacheStore.root == saved &&
          _cacheStore.tracks.isNotEmpty) {
        setState(() {
          _root = saved;
          // Una caché anterior a este filtro puede traer notas de voz.
          _tracks = _cacheStore.tracks
              .where((t) => !isWhatsAppVoiceNotePath(t.path))
              .toList(growable: false);
          _rebuildEntries();
        });
      }
    }
    if (!mounted || _scanning) return true;
    // Si otra ruta tomó el control mientras cargaba la caché, no la pisamos.
    if (_root != null && _root != saved) return true;
    // Con la caché recién escaneada no se recorre todo el teléfono solo por
    // abrir la app: se pinta lo guardado y el reescaneo queda para la
    // reanudación o para el botón manual. Así abrir deja de ser lento.
    final cachedAt = _cacheStore.scannedAtMs;
    if (_cacheStore.root == saved && cachedAt > 0) {
      final ageMs = DateTime.now().millisecondsSinceEpoch - cachedAt;
      final maxAgeMs = _isBroadRoot(saved) ? 300000 : 20000;
      if (ageMs >= 0 && ageMs < maxAgeMs) {
        _lastScanAt = DateTime.fromMillisecondsSinceEpoch(cachedAt);
        // La pregunta de enriquecimiento se lanzaba desde el escaneo; si nos
        // saltamos el recorrido, se ofrece igualmente una vez.
        unawaited(_maybeAskEnrichment());
        return true;
      }
    }
    await _scan(saved, silent: true);
    return true;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final root = _root;
    if (root == null || _scanning) return;
    // Evita repetir el recorrido si se acaba de escanear. Todo el teléfono
    // tarda más, así que se deja un margen mayor.
    final last = _lastScanAt;
    final minGap = _isBroadRoot(root) ? 300 : 20;
    if (last != null && DateTime.now().difference(last).inSeconds < minGap) {
      return;
    }
    unawaited(_scan(root, silent: true));
  }

  @override
  void didUpdateWidget(LibraryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusRequest != oldWidget.focusRequest) _applyFocus();
  }

  /// Salta a la pestaña Artistas o Álbumes con la búsqueda puesta.
  void _applyFocus() {
    final artist = widget.focusArtist;
    if (artist != null && artist.isNotEmpty) {
      _tabs.index = LibraryTab.artists.index;
      _search.text = artist;
      setState(() => _query = _normalize(artist));
      return;
    }
    final album = widget.focusAlbum;
    if (album == null || album.isEmpty) return;
    _tabs.index = LibraryTab.albums.index;
    _search.text = album;
    setState(() => _query = _normalize(album));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_onPlayerChanged);
    libraryRefresh.removeListener(_onLibraryRefresh);
    _favorites.removeListener(_onFavoritesChanged);
    _tabs.removeListener(_onTabChanged);
    _tabs.dispose();
    _search.dispose();
    super.dispose();
  }

  void _onTabChanged() {
    if (mounted) setState(() {});
  }

  void _onFavoritesChanged() {
    _favRev++;
    if (mounted) setState(() {});
  }

  /// Aprovecha cada cambio del motor para apuntar la duración de la pista que
  /// suena: el núcleo no tiene consulta de duración por ruta, así que la lista
  /// solo conoce las de lo ya reproducido.
  void _onPlayerChanged() {
    if (!mounted) return;
    final snapshot = _controller.snapshot;
    final index = snapshot.queueIndex;
    if (index < 0 || index >= snapshot.queue.length) return;
    final track = snapshot.queue[index];
    if (!track.isPlayable || snapshot.duration <= 0) return;
    _longTracks.remember(
      track.path,
      _controller.position.value,
      snapshot.duration,
    );
    if (_durations[track.path] == snapshot.duration) return;
    _durRev++;
    setState(() => _durations[track.path] = snapshot.duration);
  }

  /// Reescanea cuando otra pantalla avisa de que cambió el contenido (por
  /// ejemplo, una descarga). Silencioso: no interrumpe la UI ni muestra errores.
  void _onLibraryRefresh() {
    final root = _root;
    if (!mounted || root == null || _scanning) return;
    unawaited(_scan(root, silent: true));
  }

  Future<void> _openPlaylists() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlaylistsPage(
          controller: _controller,
          store: widget.playlists,
          stats: widget.stats,
        ),
      ),
    );
  }

  Future<void> _openStats() async {
    final stats = widget.stats ?? StatsStore.memory();
    await stats.load();
    if (!mounted) return;
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => StatsPage(stats: stats)));
  }

  /// Radios por Internet. El almacén se lee de disco al abrir la página, así
  /// que no hace falta compartir instancia con el resto de la app.
  void _openRadio() {
    final store = RadioStore();
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => RadioPage(
              store: store,
              controller: _controller,
              onOpenPlayer: widget.onOpenPlayer,
            ),
          ),
        )
        .whenComplete(store.dispose);
  }

  /// Explorador WebDAV / enlaces de nube.
  void _openNetwork() {
    final store = NetworkStore();
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => NetworkPage(
              store: store,
              controller: _controller,
              onOpenPlayer: widget.onOpenPlayer,
            ),
          ),
        )
        .whenComplete(store.dispose);
  }

  /// Streaming opcional: Subsonic/Navidrome, Jellyfin y Plex.
  void _openStreaming() {
    final store = StreamingStore();
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => StreamingPage(
              store: store,
              controller: _controller,
              onOpenPlayer: widget.onOpenPlayer,
            ),
          ),
        )
        .whenComplete(store.dispose);
  }

  /// Hub de plataformas externas (Spotify, YouTube Music, Deezer…).
  void _openPlatforms() {
    unawaited(PlatformsPage.show(context));
  }

  /// Exportador de la pista actual (rango + DSP → WAV/tono).
  void _openExport() {
    unawaited(AudioExportSheet.show(context, _controller));
  }

  Future<void> _openDownloads() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            DownloaderPage(controller: _controller, downloadDirectory: _root),
      ),
    );
    // Lo descargado vive en la carpeta de la biblioteca: reescanear la deja
    // disponible sin que el usuario tenga que pulsar «Escanear».
    final root = _root;
    if (root != null && mounted) await _scan(root, silent: true);
  }

  /// Selector para extraer la pista de audio de los vídeos del teléfono.
  ///
  /// Lo extraído cae en `Music/CyberHex`; la señal global de refresco hace que
  /// la biblioteca lo descubra sin reiniciar aunque esta página esté encima.
  void _openVideoExtractor() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => VideoExtractorPage(
          outputDirectory: StorageDirectory.musicDirectory.path,
        ),
      ),
    );
  }

  Future<void> _scan(String root, {bool silent = false}) async {
    // Un identificador por escaneo: si el usuario elige otra carpeta mientras
    // la primera sigue recorriéndose, solo la última manda.
    final id = ++_scanId;
    setState(() {
      _scanning = true;
      _error = null;
    });
    List<LibraryTrack> tracks;
    try {
      tracks = await _controller.scanDirectory(root);
    } catch (error) {
      if (!mounted || id != _scanId) return;
      setState(() {
        _scanning = false;
        _error = 'No se pudo escanear la carpeta: $error';
      });
      return;
    }
    if (!mounted || id != _scanId) return;
    _lastScanAt = DateTime.now();
    _tracks = tracks;
    setState(() {
      _root = root;
      _rebuildEntries();
      _scanning = false;
    });
    // Recuerda la carpeta para reescanear al volver y detectar música nueva.
    // Las pruebas pasan `initialRoot`; ahí no se toca el disco.
    if (widget.initialRoot == null) {
      unawaited(_rootStore.save(root));
      unawaited(_cacheStore.save(root, tracks));
    }
    final deduped = _controller.libraryDeduped;
    if (!silent && mounted && deduped > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Se descartaron $deduped duplicados (se conservó el de mejor calidad).',
          ),
        ),
      );
    }
    // «Añadidas este mes» sale de aquí: la biblioteca apunta lo que ha visto.
    widget.playlists?.remember(<String>[
      for (final track in tracks) track.path,
    ]);
    // También tras el escaneo silencioso del arranque: si nunca se preguntó
    // (o el diálogo es de una versión vieja), no hay que esperar a que el
    // usuario pulse «escanear» para descubrir las portadas.
    unawaited(_maybeAskEnrichment());
  }

  Future<void> _pickFolder() async {
    try {
      final path = await getDirectoryPath(confirmButtonText: 'Escanear');
      if (path == null || !mounted) return;
      await _scan(path);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'No se pudo abrir el selector: $error');
    }
  }

  Future<void> _autoDetect() async {
    // En Android se recorre TODO el almacenamiento compartido: así aparecen
    // también las descargas y cualquier carpeta que no se llame «Music». Las
    // notas de voz de WhatsApp se descartan durante el escaneo. En escritorio
    // se limita a las carpetas de música habituales para no recorrer el home
    // entero.
    final candidates = Platform.isAndroid
        ? const <String>[
            '/storage/emulated/0',
            '/sdcard',
            '/storage/self/primary',
          ]
        : const <String>[
            '/home/gabo/Music',
            '/home/gabo/Descargas',
            '/home/gabo/Downloads',
          ];
    String? root;
    for (final c in candidates) {
      try {
        if (await Directory(c).exists()) {
          root = c;
          break;
        }
      } catch (_) {}
    }
    if (root == null) {
      if (!mounted) return;
      setState(
        () =>
            _error = 'No se encontró el almacenamiento. Usa "Elegir carpeta".',
      );
      return;
    }
    await _scan(root);
    if (!mounted || _scanning || _root != root) return;
    // Sin resultados en Android, lo más probable es que falte el permiso.
    if (Platform.isAndroid && _entries.isEmpty && _error == null) {
      setState(
        () => _error = 'No se encontró música. Concede el permiso "Música y audio" a CyberHex (Ajustes > Aplicaciones > Permisos) y vuelve a intentar.',
      );
    }
  }

  /// Raíces que abarcan todo el almacenamiento: reescanearlas es caro.
  static bool _isBroadRoot(String root) {
    const broad = <String>{
      '/storage/emulated/0',
      '/sdcard',
      '/storage/self/primary',
    };
    return broad.contains(root);
  }

  // -----------------------------------------------------------------------
  // Enriquecimiento: metadatos, portadas y letras
  // -----------------------------------------------------------------------

  /// Vuelve a montar la lista aplicando lo que ya se haya enriquecido.
  void _rebuildEntries() {
    final root = _root ?? '';
    _entries = [for (final track in _tracks) _decorate(track, root)];
  }

  /// Aplica el enriquecimiento guardado a una pista. El título de la API manda
  /// sobre el nombre del archivo; si no hay nada, se queda lo incrustado.
  _Entry _decorate(LibraryTrack track, String root) {
    final base = _Entry.of(track, root);
    final found = _enrichment.forPath(track.path);
    if (found == null || found.isEmpty) return base;
    // El título corregido por Deezer manda cuando lo hay; si no, se queda el
    // del archivo. Se conserva `modifiedMs` para que enriquecer no cambie el
    // orden por descargas.
    final title = found.title.trim().isNotEmpty
        ? found.title.trim()
        : track.title;
    final artist = found.artist.trim().isNotEmpty
        ? found.artist.trim()
        : base.artist;
    final album = found.album.trim().isNotEmpty
        ? found.album.trim()
        : base.album;
    return _Entry(
      track: LibraryTrack(
        path: track.path,
        title: title,
        extension: track.extension,
        artist: artist,
        album: album,
        hasTags: track.hasTags || found.title.isNotEmpty,
        modifiedMs: track.modifiedMs,
        coverPath: track.coverPath,
      ),
      artist: artist,
      album: album,
      folder: base.folder,
      coverPath: found.coverPath.isNotEmpty ? found.coverPath : base.coverPath,
    );
  }

  /// Pregunta una sola vez, tras un escaneo manual, si completar portadas,
  /// letras y buscar mejor calidad.
  Future<void> _maybeAskEnrichment() async {
    // Las pruebas montan la página con `initialRoot`; no deben ver diálogos.
    if (widget.initialRoot != null) return;
    await _enrichment.ensureLoaded();
    await _enrichmentPrefs.ensureLoaded();
    if (!mounted || !_enrichmentPrefs.shouldAsk || _entries.isEmpty) return;
    final palette = paletteOf(context);
    final choice = await showDialog<({bool art, bool quality})>(
      context: context,
      builder: (context) {
        var art = true;
        var quality = false;
        return StatefulBuilder(
          builder: (context, setDialog) => AlertDialog(
            backgroundColor: palette.surface,
            title: const Text('¿Mejorar tu música?'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'CyberHex puede completar lo que falta en tus archivos. '
                    'Nada se sube: las consultas son de solo lectura.',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.5,
                      color: palette.muted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: art,
                    onChanged: (value) => setDialog(() => art = value),
                    title: const Text('Buscar letra y portada'),
                    subtitle: const Text('Deezer y LRCLIB, sin cuenta'),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: quality,
                    onChanged: (value) => setDialog(() => quality = value),
                    title: const Text(
                      'Buscar la misma música en mejor calidad',
                    ),
                    subtitle: const Text(
                      'Abre el buscador de Internet Archive con la pista lista',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Ahora no'),
              ),
              FilledButton(
                onPressed: () =>
                    Navigator.of(context).pop((art: art, quality: quality)),
                child: const Text('Continuar'),
              ),
            ],
          ),
        );
      },
    );
    if (!mounted) return;
    await _enrichmentPrefs.markAsked();
    if (choice == null) return;
    if (choice.art) unawaited(_runEnrichment());
    if (choice.quality) unawaited(_openBetterQuality());
  }

  /// Busca en Deezer (título/artista/álbum/portada) y LRCLIB (letra) para toda
  /// la biblioteca, con barra de progreso.
  Future<void> _runEnrichment() async {
    if (_enriching || _tracks.isEmpty) return;
    setState(() {
      _enriching = true;
      _enrichProgress = EnrichmentProgress(
        done: 0,
        total: _tracks.length,
        matched: 0,
        covers: 0,
        lyrics: 0,
      );
    });
    try {
      final report = await LibraryEnricher(store: _enrichment).run(
        _tracks,
        onProgress: (progress) {
          if (mounted) setState(() => _enrichProgress = progress);
        },
      );
      if (!mounted) return;
      setState(() {
        _enriching = false;
        _enrichProgress = null;
        _rebuildEntries();
      });
      _say(
        '${report.covers} portadas y ${report.lyrics} letras '
        'en ${report.scanned} pistas',
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _enriching = false;
        _enrichProgress = null;
      });
      _say('No se pudo completar: $error');
    }
  }

  /// Abre el buscador de Internet Archive con la consulta de una pista (o de
  /// la primera de la biblioteca) ya escrita.
  Future<void> _openBetterQuality([_Entry? entry]) async {
    final query = entry != null ? _queryForEntry(entry) : _qualityQuery();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            DownloaderPage(controller: _controller, initialQuery: query),
      ),
    );
    final root = _root;
    if (root != null && mounted) await _scan(root, silent: true);
  }

  static String _queryForEntry(_Entry entry) {
    final artist = entry.artist.trim();
    final title = entry.track.title.trim();
    return artist.isEmpty ? title : '$artist $title';
  }

  String _qualityQuery() {
    for (final entry in _entries) {
      final query = _queryForEntry(entry);
      if (query.isNotEmpty) return query;
    }
    return '';
  }

  // -----------------------------------------------------------------------
  // Acciones sobre una pista
  // -----------------------------------------------------------------------

  void _playNow(_Entry entry) {
    final list = _visible;
    final index = list.indexWhere((e) => e.track.path == entry.track.path);
    // La lista visible pasa a ser la cola: al acabar una pista el motor avanza
    // a la siguiente en vez de pararse. Antes se cargaba una sola pista y el
    // final del archivo era el final de la reproducción.
    if (index >= 0) {
      unawaited(_playList(list, index, entry));
      return;
    }
    unawaited(_openAndReport(entry));
  }

  Future<void> _playList(List<_Entry> list, int index, _Entry entry) async {
    final error = await _controller.playList(<String>[
      for (final item in list) item.track.path,
    ], index);
    if (!mounted) return;
    if (error != null) {
      _say('No se pudo reproducir: $error');
      return;
    }
    _resumeLongTrack(entry);
  }

  Future<void> _openAndReport(_Entry entry) async {
    final error = await _controller.openFile(entry.track.path);
    if (!mounted) return;
    if (error != null) {
      _say('No se pudo reproducir: $error');
      return;
    }
    _resumeLongTrack(entry);
  }

  /// Audiolibros y directos se retoman donde iban (solo pistas > 15 min).
  void _resumeLongTrack(_Entry entry) {
    final remembered = _longTracks.positionFor(entry.track.path);
    if (remembered != null && remembered > 30) {
      _controller.seek(remembered);
      _say('Retomando «${entry.track.title}» en ${_clock(remembered)}');
    }
  }

  static String _clock(double seconds) {
    final total = seconds.floor();
    return '${total ~/ 60}:${(total % 60).toString().padLeft(2, '0')}';
  }

  void _playNext(_Entry entry) {
    final ok = _controller.playNext(entry.track.path);
    _say(
      ok
          ? '«${entry.track.title}» suena después'
          : 'El motor no aceptó la pista',
    );
  }

  void _enqueue(_Entry entry) {
    final ok = _controller.enqueue(entry.track.path);
    _say(
      ok
          ? '«${entry.track.title}» añadida a la cola'
          : 'El motor no aceptó la pista',
    );
  }

  Future<void> _toggleFavorite(_Entry entry) async {
    final nowFavorite = await _favorites.toggle(entry.track.path);
    if (!mounted) return;
    _say(nowFavorite ? 'Añadida a favoritos' : 'Quitada de favoritos');
  }

  void _say(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  void _showDetails(_Entry entry) {
    final path = entry.track.path;
    String size = '—';
    try {
      final file = File(path);
      if (file.existsSync()) {
        final bytes = file.lengthSync();
        size = bytes >= 1024 * 1024
            ? '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB'
            : '${(bytes / 1024).toStringAsFixed(0)} KB';
      }
    } catch (_) {
      // Sin permisos para mirar el tamaño; el resto de la ficha vale igual.
    }
    final duration = _durations[path];
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: paletteOf(context).surface,
        title: Text(entry.track.title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _DetailRow('Formato', entry.track.extension.toUpperCase()),
              _DetailRow(
                'Duración',
                duration == null ? 'desconocida' : _mmss(duration),
              ),
              _DetailRow('Tamaño', size),
              _DetailRow(
                'Artista',
                entry.artist.isEmpty ? 'sin clasificar' : entry.artist,
              ),
              _DetailRow(
                'Álbum',
                entry.album.isEmpty ? 'sin clasificar' : entry.album,
              ),
              _DetailRow('Carpeta', entry.folder),
              const SizedBox(height: 10),
              Text(
                'Ruta',
                style: TextStyle(fontSize: 12, color: paletteOf(context).muted),
              ),
              const SizedBox(height: 2),
              SelectableText(path, style: const TextStyle(fontSize: 12)),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  void _handle(_TrackAction action, _Entry entry) {
    switch (action) {
      case _TrackAction.playNow:
        _playNow(entry);
      case _TrackAction.playNext:
        _playNext(entry);
      case _TrackAction.enqueue:
        _enqueue(entry);
      case _TrackAction.favorite:
        unawaited(_toggleFavorite(entry));
      case _TrackAction.betterQuality:
        unawaited(_openBetterQuality(entry));
      case _TrackAction.hide:
        unawaited(_hideTrack(entry));
      case _TrackAction.delete:
        unawaited(_confirmDelete(entry));
      case _TrackAction.details:
        _showDetails(entry);
    }
  }

  Future<void> _hideTrack(_Entry entry) async {
    await _controller.hideTrack(entry.track.path);
    if (!mounted) return;
    setState(() {
      _tracks = _controller.libraryTracks;
      _rebuildEntries();
    });
    _say('«${entry.track.title}» ya no aparece en la biblioteca.');
  }

  Future<void> _confirmDelete(_Entry entry) async {
    final palette = paletteOf(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Borrar del teléfono?'),
        content: Text(
          'Se eliminará el archivo:\n\n${entry.track.path}\n\n'
          'Esta acción no se puede deshacer.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: palette.error),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Borrar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final error = await _controller.deleteTrack(entry.track.path);
    if (!mounted) return;
    if (error != null) {
      _say('No se pudo borrar: $error');
      return;
    }
    setState(() {
      _tracks = _controller.libraryTracks;
      _rebuildEntries();
    });
    _say('«${entry.track.title}» borrada del teléfono.');
  }

  Future<void> _restoreHidden() async {
    final root = _root;
    await _controller.restoreHiddenTracks();
    if (!mounted) return;
    if (root == null) {
      _say('Se mostrarán la próxima vez que escanees.');
      return;
    }
    await _scan(root, silent: true);
    if (mounted) _say('Pistas ocultas restauradas.');
  }

  // -----------------------------------------------------------------------
  // Filtro, orden y agrupación
  // -----------------------------------------------------------------------

  double _durationOf(_Entry entry) => _durations[entry.track.path] ?? 0;

  List<_Entry> get _visible {
    final cached = _visibleCache;
    if (cached != null &&
        identical(_visibleSource, _entries) &&
        _visibleQuery == _query &&
        _visibleTab == _tab &&
        _visibleSort == _sort &&
        _visibleHideShort == _hideShort &&
        _visibleFavRev == _favRev &&
        _visibleDurRev == _durRev) {
      return cached;
    }
    final query = _normalize(_query);
    final favoritesOnly = _tab == LibraryTab.favorites;
    final list = <_Entry>[];
    for (final entry in _entries) {
      if (favoritesOnly && !_favorites.contains(entry.track.path)) continue;
      if (_hideShort) {
        final duration = _durationOf(entry);
        // Solo se ocultan las que se sabe que son cortas: una duración
        // desconocida (0) no puede descartar una canción.
        if (duration > 0 && duration < 30) continue;
      }
      if (query.isNotEmpty && !entry.searchKey.contains(query)) continue;
      list.add(entry);
    }
    list.sort(_compare);
    _visibleCache = list;
    _visibleSource = _entries;
    _visibleQuery = _query;
    _visibleTab = _tab;
    _visibleSort = _sort;
    _visibleHideShort = _hideShort;
    _visibleFavRev = _favRev;
    _visibleDurRev = _durRev;
    return list;
  }

  int _compare(_Entry a, _Entry b) {
    final byTitle = a.titleKey.compareTo(b.titleKey);
    switch (_sort) {
      case LibrarySort.title:
        return byTitle;
      case LibrarySort.artist:
        final byArtist = a.artistKey.compareTo(b.artistKey);
        return byArtist != 0 ? byArtist : byTitle;
      case LibrarySort.album:
        final byAlbum = a.albumKey.compareTo(b.albumKey);
        return byAlbum != 0 ? byAlbum : byTitle;
      case LibrarySort.duration:
        final da = _durationOf(a);
        final db = _durationOf(b);
        if (da == 0 && db == 0) return byTitle;
        // Las desconocidas, al final: mejor eso que un orden inventado.
        if (da == 0) return 1;
        if (db == 0) return -1;
        final byDuration = da.compareTo(db);
        return byDuration != 0 ? byDuration : byTitle;
      case LibrarySort.download:
        final ma = a.track.modifiedMs;
        final mb = b.track.modifiedMs;
        if (ma == 0 && mb == 0) return byTitle;
        // Sin fecha, al final: mejor eso que mezclarlas con las descargadas.
        if (ma == 0) return 1;
        if (mb == 0) return -1;
        // Lo más reciente primero.
        final byDate = mb.compareTo(ma);
        return byDate != 0 ? byDate : byTitle;
    }
  }

  Map<String, List<_Entry>> _group(
    String Function(_Entry) keyOf, {
    required String fallback,
  }) {
    final groups = <String, List<_Entry>>{};
    for (final entry in _visible) {
      final raw = keyOf(entry).trim();
      final key = raw.isEmpty ? fallback : raw;
      groups.putIfAbsent(key, () => <_Entry>[]).add(entry);
    }
    return groups;
  }

  static int _cmp(String a, String b) => _normalize(a).compareTo(_normalize(b));

  /// Búsqueda insensible a mayúsculas y a tildes.
  static String _normalize(String value) => normalizeForSearch(value);

  // -----------------------------------------------------------------------
  // Pintado
  // -----------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final palette = paletteOf(context);
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final pad = ChSpace.lg;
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
                child: _header(palette),
              ),
              if (_enriching)
                Padding(
                  padding: EdgeInsets.fromLTRB(pad, 0, pad, 8),
                  child: _enrichBanner(palette),
                ),
              if (_root != null && !wide)
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: pad - 8),
                  child: TabBar(
                    controller: _tabs,
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    dividerColor: palette.border,
                    indicatorSize: TabBarIndicatorSize.label,
                    tabs: const [
                      Tab(text: 'Canciones'),
                      Tab(text: 'Álbumes'),
                      Tab(text: 'Artistas'),
                      Tab(text: 'Carpetas'),
                      Tab(text: 'Favoritos'),
                    ],
                  ),
                ),
              Expanded(
                child: _root != null && wide
                    ? ChContent(
                        maxWidth: 1280,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Padding(
                              padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
                              child: SizedBox(
                                width: 178,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: <Widget>[
                                    for (var i = 0; i < _tabLabels.length; i++)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 4,
                                        ),
                                        child: _LibraryTabButton(
                                          label: _tabLabels[i],
                                          selected: _tabs.index == i,
                                          palette: palette,
                                          onTap: () =>
                                              _tabs.index = i,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(child: _body()),
                          ],
                        ),
                      )
                    : ChContent(maxWidth: 1080, child: _body()),
              ),
              if (_selectionMode) _selectionBar(palette),
              if (widget.showMiniPlayer)
                MiniPlayer(
                  controller: _controller,
                  onOpen:
                      widget.onOpenPlayer ??
                      () =>
                          Navigator.of(context)
                              .popUntil((route) => route.isFirst),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // -----------------------------------------------------------------------
  // Selección múltiple
  // -----------------------------------------------------------------------

  void _enterSelection(_Entry entry) {
    setState(() {
      _selectionMode = true;
      _selectedPaths.add(entry.track.path);
    });
  }

  void _toggleSelection(_Entry entry) {
    setState(() {
      final path = entry.track.path;
      if (!_selectedPaths.remove(path)) _selectedPaths.add(path);
      if (_selectedPaths.isEmpty) _selectionMode = false;
    });
  }

  void _clearSelection() {
    if (!_selectionMode && _selectedPaths.isEmpty) return;
    setState(() {
      _selectionMode = false;
      _selectedPaths.clear();
    });
  }

  /// Seleccionadas en el orden de la biblioteca, no en el de los toques.
  List<_Entry> get _selectedEntries => <_Entry>[
    for (final entry in _entries)
      if (_selectedPaths.contains(entry.track.path)) entry,
  ];

  void _selectAllVisible() {
    setState(() {
      _selectedPaths
        ..clear()
        ..addAll(_visible.map((entry) => entry.track.path));
      if (_selectedPaths.isEmpty) _selectionMode = false;
    });
  }

  Widget _selectionHeader(CyberHexPalette palette) {
    final allSelected =
        _visible.isNotEmpty &&
        _visible.every((entry) => _selectedPaths.contains(entry.track.path));
    final count = _selectedPaths.length;
    return Row(
      children: <Widget>[
        IconButton(
          tooltip: 'Cancelar selección',
          icon: const Icon(Icons.close_rounded),
          onPressed: _clearSelection,
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                '$count seleccionada${count == 1 ? '' : 's'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: chTitle(palette, size: 18),
              ),
              Text(
                'Toca para marcar o desmarcar',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: palette.muted),
              ),
            ],
          ),
        ),
        TextButton(
          onPressed: _visible.isEmpty
              ? null
              : () => allSelected ? _clearSelection() : _selectAllVisible(),
          child: Text(allSelected ? 'Ninguna' : 'Todas'),
        ),
      ],
    );
  }

  Widget _selectionBar(CyberHexPalette palette) {
    final count = _selectedPaths.length;
    final enabled = count > 0 && !_deletingSelection;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: palette.surfaceHigh,
          border: Border(top: BorderSide(color: palette.border)),
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                _deletingSelection
                    ? 'Borrando…'
                    : count == 0
                    ? 'Nada seleccionado'
                    : '$count en selección',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: palette.muted),
              ),
            ),
            _barAction(
              palette,
              icon: Icons.play_arrow_rounded,
              tooltip: 'Reproducir seleccionadas',
              onPressed: enabled ? _playSelected : null,
            ),
            _barAction(
              palette,
              icon: Icons.queue_music_rounded,
              tooltip: 'Añadir a la cola',
              onPressed: enabled ? _enqueueSelected : null,
            ),
            _barAction(
              palette,
              icon: Icons.favorite_rounded,
              tooltip: 'Marcar como favoritas',
              onPressed: enabled ? _favoriteSelected : null,
            ),
            _barAction(
              palette,
              icon: Icons.visibility_off_rounded,
              tooltip: 'Quitar de la biblioteca',
              onPressed: enabled ? _hideSelected : null,
            ),
            _barAction(
              palette,
              icon: Icons.delete_rounded,
              tooltip: 'Borrar del teléfono',
              color: palette.error,
              onPressed: enabled ? _confirmDeleteSelected : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _barAction(
    CyberHexPalette palette, {
    required IconData icon,
    required String tooltip,
    required VoidCallback? onPressed,
    Color? color,
  }) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 21, color: color ?? palette.foreground),
      padding: const EdgeInsets.all(6),
      constraints: const BoxConstraints.tightFor(width: 40, height: 40),
      visualDensity: VisualDensity.compact,
    );
  }

  Future<void> _playSelected() async {
    final entries = _selectedEntries;
    if (entries.isEmpty) return;
    final paths = <String>[for (final entry in entries) entry.track.path];
    _clearSelection();
    final error = await _controller.playList(paths, 0);
    if (!mounted) return;
    if (error != null) _say('No se pudo reproducir: $error');
  }

  void _enqueueSelected() {
    final entries = _selectedEntries;
    if (entries.isEmpty) return;
    final added = _controller.enqueueAll(<String>[
      for (final entry in entries) entry.track.path,
    ]);
    _clearSelection();
    _say(
      added == 1
          ? '1 pista añadida a la cola'
          : '$added pistas añadidas a la cola',
    );
  }

  Future<void> _favoriteSelected() async {
    final entries = _selectedEntries;
    if (entries.isEmpty) return;
    for (final entry in entries) {
      await _favorites.add(entry.track.path);
    }
    _clearSelection();
    _say(
      entries.length == 1
          ? '1 pista marcada como favorita'
          : '${entries.length} pistas marcadas como favoritas',
    );
  }

  Future<void> _hideSelected() async {
    final entries = _selectedEntries;
    if (entries.isEmpty) return;
    final count = entries.length;
    await _controller.hideTracks(<String>[
      for (final entry in entries) entry.track.path,
    ]);
    if (!mounted) return;
    setState(() {
      _tracks = _controller.libraryTracks;
      _rebuildEntries();
    });
    _clearSelection();
    _say(
      count == 1
          ? '1 pista quitada de la biblioteca'
          : '$count pistas quitadas de la biblioteca',
    );
  }

  Future<void> _confirmDeleteSelected() async {
    final entries = _selectedEntries;
    if (entries.isEmpty) return;
    final palette = paletteOf(context);
    final count = entries.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          count == 1 ? '¿Borrar 1 archivo?' : '¿Borrar $count archivos?',
        ),
        content: Text(
          'Se eliminarán del teléfono $count '
          '${count == 1 ? 'archivo' : 'archivos'} y no se podrá deshacer.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: palette.error),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Borrar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deletingSelection = true);
    final failures = await _controller.deleteTracks(<String>[
      for (final entry in entries) entry.track.path,
    ]);
    if (!mounted) return;
    setState(() {
      _deletingSelection = false;
      _tracks = _controller.libraryTracks;
      _rebuildEntries();
    });
    final deleted = count - failures.length;
    _clearSelection();
    if (failures.isEmpty) {
      _say(
        deleted == 1
            ? '1 archivo borrado del teléfono'
            : '$deleted archivos borrados del teléfono',
      );
    } else {
      _say(
        deleted == 0
            ? 'No se pudo borrar: ${failures.first}'
            : '$deleted borrados; ${failures.length} fallaron: ${failures.first}',
      );
    }
  }

  /// Cabecera editorial: ceja, titular y acciones de orden y menú.
  Widget _header(CyberHexPalette palette) {
    if (_selectionMode) return _selectionHeader(palette);
    final root = _root;
    final count = _entries.length;
    final subtitle = root == null
        ? 'Sin carpeta elegida · elige dónde vive tu música'
        : '$count ${count == 1 ? 'pista' : 'pistas'} · $_rootLabel';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        Expanded(
          child: ChEditorialHeader(
            eyebrow: 'CyberHex · biblioteca local',
            title: 'Biblioteca',
            palette: palette,
            titleSize: 30,
            subtitle: subtitle,
          ),
        ),
        const SizedBox(width: ChSpace.md),
        _RoundMenu<LibrarySort>(
          palette: palette,
          icon: Icons.sort_rounded,
          tooltip: 'Ordenar',
          initialValue: _sort,
          onSelected: (value) {
            setState(() => _sort = value);
            if (widget.initialRoot == null) {
              unawaited(_viewStore.save(sort: value.index));
            }
          },
          itemBuilder: (context) => const [
            PopupMenuItem(value: LibrarySort.title, child: Text('Título')),
            PopupMenuItem(value: LibrarySort.artist, child: Text('Artista')),
            PopupMenuItem(value: LibrarySort.album, child: Text('Álbum')),
            PopupMenuItem(value: LibrarySort.duration, child: Text('Duración')),
            PopupMenuItem(
              value: LibrarySort.download,
              child: Text('Descargas'),
            ),
          ],
        ),
        const SizedBox(width: ChSpace.sm),
        _RoundMenu<String>(
          palette: palette,
          icon: Icons.more_horiz_rounded,
          tooltip: 'Más',
          onSelected: (value) {
            switch (value) {
              case 'folder':
                _pickFolder();
              case 'enrich':
                unawaited(_runEnrichment());
              case 'quality':
                unawaited(_openBetterQuality());
              case 'unhide':
                unawaited(_restoreHidden());
              case 'playlists':
                _openPlaylists();
              case 'stats':
                _openStats();
              case 'downloads':
                _openDownloads();
              case 'radio':
                _openRadio();
              case 'network':
                _openNetwork();
              case 'streaming':
                _openStreaming();
              case 'platforms':
                _openPlatforms();
              case 'videos':
                _openVideoExtractor();
              case 'export':
                _openExport();
            }
          },
          itemBuilder: (context) => <PopupMenuEntry<String>>[
            const PopupMenuItem(value: 'folder', child: Text('Elegir carpeta')),
            const PopupMenuItem(
              value: 'enrich',
              child: Text('Buscar letras y portadas'),
            ),
            const PopupMenuItem(
              value: 'quality',
              child: Text('Buscar mejor calidad'),
            ),
            if (_controller.hiddenCount > 0)
              PopupMenuItem(
                value: 'unhide',
                child: Text('Mostrar ${_controller.hiddenCount} ocultas'),
              ),
            const PopupMenuItem(
              value: 'playlists',
              child: Text('Listas y colas'),
            ),
            const PopupMenuItem(value: 'stats', child: Text('Estadísticas')),
            const PopupMenuItem(value: 'downloads', child: Text('Descargas')),
            const PopupMenuItem(
              value: 'videos',
              child: Text('Extraer música de vídeos'),
            ),
            const PopupMenuItem(
              value: 'radio',
              child: Text('Radios por Internet'),
            ),
            const PopupMenuItem(value: 'network', child: Text('Red y nube')),
            const PopupMenuItem(
              value: 'streaming',
              child: Text('Streaming (Subsonic, Jellyfin, Plex)'),
            ),
            const PopupMenuItem(
              value: 'platforms',
              child: Text('Plataformas externas (Spotify, YouTube…)'),
            ),
            const PopupMenuItem(
              value: 'export',
              child: Text('Exportar la pista actual'),
            ),
          ],
        ),
      ],
    );
  }

  /// Barra de progreso del enriquecimiento en curso.
  Widget _enrichBanner(CyberHexPalette palette) {
    final progress = _enrichProgress;
    final done = progress?.done ?? 0;
    final total = progress?.total ?? 0;
    final current = progress?.current ?? '';
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: palette.surfaceHigh,
        borderRadius: BorderRadius.circular(ChRadius.md),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome_rounded, size: 16, color: palette.accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Buscando portadas y letras · $done/$total',
                  style: TextStyle(fontSize: 11.5, color: palette.foreground),
                ),
              ),
              if (current.isNotEmpty)
                Flexible(
                  child: Text(
                    current,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 10, color: palette.muted),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(ChRadius.pill),
            child: LinearProgressIndicator(
              value: progress?.fraction,
              minHeight: 4,
              backgroundColor: palette.border,
              color: palette.accent,
            ),
          ),
        ],
      ),
    );
  }

  Widget _body() {
    // Si ya hay una lista (caché), se sigue mostrando mientras se reescanea.
    if (_scanning && _entries.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_root == null) return _welcome();
    final palette = paletteOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 560;
              return Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _search,
                      textInputAction: TextInputAction.search,
                      onChanged: (value) => setState(() => _query = value),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'Buscar en la biblioteca',
                        prefixIcon: const Icon(Icons.search_rounded, size: 19),
                        suffixIcon: _query.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Limpiar',
                                icon: const Icon(Icons.close_rounded, size: 17),
                                onPressed: () {
                                  _search.clear();
                                  setState(() => _query = '');
                                },
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(width: ChSpace.sm),
                  Tooltip(
                    message: 'Ocultar pistas de menos de 30 s',
                    child: FilterChip(
                      avatar: const Icon(Icons.timer_outlined, size: 16),
                      label: Text(compact ? '> 30 s' : 'Ocultar < 30 s'),
                      selected: _hideShort,
                      onSelected: (value) {
                        setState(() => _hideShort = value);
                        if (widget.initialRoot == null) {
                          unawaited(_viewStore.save(hideShort: value));
                        }
                      },
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Row(
            children: [
              Text(
                '${_visible.length} de ${_entries.length}',
                style: chMono(palette, size: 10),
              ),
              const Spacer(),
              Flexible(
                child: Text(
                  _rootLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: chMono(palette, size: 9.5),
                ),
              ),
            ],
          ),
        ),
        Expanded(child: _list()),
      ],
    );
  }

  String get _rootLabel {
    final root = _root;
    if (root == null) return '';
    final trimmed = root.length > 40
        ? '…${root.substring(root.length - 39)}'
        : root;
    return trimmed;
  }

  Widget _list() {
    final visible = _visible;
    if (visible.isEmpty) {
      final palette = paletteOf(context);
      return ChEmptyState(
        icon: _entries.isEmpty
            ? Icons.library_music_rounded
            : Icons.filter_alt_off_rounded,
        palette: palette,
        title: _entries.isEmpty ? 'Sin audio aquí' : 'Sin resultados',
        message: _entries.isEmpty
            ? 'No hay archivos compatibles en esta carpeta.'
            : 'Nada que mostrar con estos filtros',
      );
    }
    switch (_tab) {
      case LibraryTab.songs:
      case LibraryTab.favorites:
        return ListView.separated(
          padding: const EdgeInsets.only(bottom: 8),
          itemCount: visible.length,
          separatorBuilder: (_, _) => Padding(
            padding: const EdgeInsets.only(left: 68),
            child: ChHairline(palette: paletteOf(context), opacity: 0.28),
          ),
          itemBuilder: (context, index) => _trackTile(visible[index]),
        );
      case LibraryTab.albums:
        return _groups(_group((e) => e.album, fallback: 'Sin álbum'));
      case LibraryTab.artists:
        return _groups(_group((e) => e.artist, fallback: 'Sin clasificar'));
      case LibraryTab.folders:
        return _groups(_group((e) => e.folder, fallback: 'Raíz'));
    }
  }

  /// Ordena los grupos (álbumes, artistas, carpetas) con el mismo criterio que
  /// las canciones: por descargas enseña primero el grupo con la pista más
  /// reciente; por duración, el que contiene la pista más larga. El resto se
  /// queda alfabético, que es lo esperado para nombres.
  List<String> _orderGroupKeys(Map<String, List<_Entry>> groups) {
    final keys = groups.keys.toList();
    if (_sort != LibrarySort.download && _sort != LibrarySort.duration) {
      keys.sort(_cmp);
      return keys;
    }
    int newest(List<_Entry> items) {
      var max = 0;
      for (final item in items) {
        if (item.track.modifiedMs > max) max = item.track.modifiedMs;
      }
      return max;
    }

    double longest(List<_Entry> items) {
      var max = 0.0;
      for (final item in items) {
        final value = _durationOf(item);
        if (value > max) max = value;
      }
      return max;
    }

    keys.sort((a, b) {
      final ga = groups[a]!;
      final gb = groups[b]!;
      if (_sort == LibrarySort.download) {
        final ma = newest(ga);
        final mb = newest(gb);
        if (ma != 0 || mb != 0) {
          if (ma == 0) return 1;
          if (mb == 0) return -1;
          final byDate = mb.compareTo(ma);
          if (byDate != 0) return byDate;
        }
      } else {
        final byDuration = longest(gb).compareTo(longest(ga));
        if (byDuration != 0) return byDuration;
      }
      return _cmp(a, b);
    });
    return keys;
  }

  Widget _groups(Map<String, List<_Entry>> groups) {
    final palette = paletteOf(context);
    final keys = _orderGroupKeys(groups);
    return ListView.builder(
      itemCount: keys.length,
      itemBuilder: (context, index) {
        final key = keys[index];
        final items = groups[key]!;
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(ChRadius.md),
            child: Material(
              color: palette.surface,
              child: ExpansionTile(
                key: PageStorageKey<String>('group-$key'),
                shape: const Border(),
                collapsedShape: const Border(),
                tilePadding: const EdgeInsets.symmetric(horizontal: 10),
                childrenPadding: const EdgeInsets.only(bottom: 4),
                leading: ChCoverThumb(
                  seed: key,
                  palette: palette,
                  coverPath: items.first.coverPath.isEmpty
                      ? null
                      : items.first.coverPath,
                  size: 46,
                  radius: ChRadius.sm,
                ),
                title: Text(
                  key,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: chTitle(palette, size: 14.5),
                ),
                subtitle: Text(
                  items.length == 1 ? '1 pista' : '${items.length} pistas',
                  style: TextStyle(fontSize: 11, color: palette.muted),
                ),
                iconColor: palette.accent,
                collapsedIconColor: palette.muted,
                children: <Widget>[
                  for (final entry in items) _trackTile(entry, inner: true),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _trackTile(_Entry entry, {bool inner = false}) {
    final palette = paletteOf(context);
    final favorite = _favorites.contains(entry.track.path);
    final duration = _durationOf(entry);
    final selecting = _selectionMode;
    final selected = _selectedPaths.contains(entry.track.path);
    final subtitle = <String>[
      if (entry.artist.isNotEmpty) entry.artist,
      if (entry.album.isNotEmpty) entry.album,
      entry.track.extension.toUpperCase(),
    ].join(' · ');
    return ListTile(
      dense: inner,
      selected: selecting && selected,
      selectedTileColor: palette.surfaceHigh,
      contentPadding: EdgeInsets.only(left: inner ? 44 : 14, right: 2),
      onTap: selecting ? () => _toggleSelection(entry) : () => _playNow(entry),
      onLongPress: selecting ? null : () => _enterSelection(entry),
      leading: selecting
          ? SizedBox(
              width: 44,
              child: Center(
                child: Checkbox(
                  value: selected,
                  onChanged: (_) => _toggleSelection(entry),
                  activeColor: palette.accent,
                  visualDensity: VisualDensity.compact,
                ),
              ),
            )
          : SizedBox(
              width: 44,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  ChCoverThumb(
                    seed: entry.track.title,
                    palette: palette,
                    coverPath: entry.coverPath.isEmpty ? null : entry.coverPath,
                    size: 42,
                    radius: ChRadius.sm,
                  ),
                  if (favorite)
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          color: palette.surface,
                          shape: BoxShape.circle,
                          border: Border.all(color: palette.border),
                        ),
                        child: Icon(
                          Icons.favorite_rounded,
                          size: 9,
                          color: palette.accent,
                        ),
                      ),
                    ),
                ],
              ),
            ),
      title: Text(
        entry.track.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: chTitle(palette, size: 14.5),
      ),
      subtitle: Text(
        subtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 11, color: palette.muted),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            duration > 0 ? _mmss(duration) : '—',
            style: chMono(palette, size: 10),
          ),
          if (!selecting)
            PopupMenuButton<_TrackAction>(
              tooltip: 'Opciones',
              icon: const Icon(Icons.more_vert_rounded, size: 20),
              onSelected: (action) => _handle(action, entry),
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: _TrackAction.playNow,
                  child: Text('Reproducir ahora'),
                ),
                const PopupMenuItem(
                  value: _TrackAction.playNext,
                  child: Text('Reproducir siguiente'),
                ),
                const PopupMenuItem(
                  value: _TrackAction.enqueue,
                  child: Text('Añadir a la cola'),
                ),
                PopupMenuItem(
                  value: _TrackAction.favorite,
                  child: Text(
                    favorite ? 'Quitar de favoritos' : 'Marcar favorito',
                  ),
                ),
                const PopupMenuItem(
                  value: _TrackAction.betterQuality,
                  child: Text('Buscar en mejor calidad'),
                ),
                const PopupMenuItem(
                  value: _TrackAction.hide,
                  child: Text('Quitar de la biblioteca'),
                ),
                PopupMenuItem(
                  value: _TrackAction.delete,
                  child: Text(
                    'Borrar del teléfono',
                    style: TextStyle(color: palette.error),
                  ),
                ),
                const PopupMenuItem(
                  value: _TrackAction.details,
                  child: Text('Ficha técnica'),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _welcome() {
    final palette = paletteOf(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 40),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ChGlass(
            radius: ChRadius.xl,
            padding: const EdgeInsets.all(ChSpace.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    ChHexBadge(
                      icon: Icons.library_music_rounded,
                      palette: palette,
                      size: 64,
                    ),
                    const SizedBox(width: ChSpace.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            'PRIMER PASO',
                            style: chEyebrow(
                              palette,
                              size: 9,
                              color: palette.accent,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Tu biblioteca',
                            style: chTitle(palette, size: 24),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: ChSpace.md),
                Text(
                  'Elige una carpeta y CyberHex la recorrerá en tu equipo, sin '
                  'subir nada a ningún sitio. Los metadatos se leen del archivo '
                  'y las carátulas se guardan en caché local.',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.55,
                    color: palette.muted,
                  ),
                ),
                const SizedBox(height: ChSpace.md),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: <Widget>[
                    for (final format in const <String>[
                      'FLAC',
                      'MP3',
                      'WAV',
                      'OGG',
                      'OPUS',
                      'M4A',
                      'AAC',
                      'ALAC',
                    ])
                      _FormatChip(label: format, palette: palette),
                  ],
                ),
                const SizedBox(height: ChSpace.lg),
                Wrap(
                  spacing: ChSpace.sm,
                  runSpacing: ChSpace.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    FilledButton.icon(
                      onPressed: _pickFolder,
                      icon: const Icon(Icons.folder_open_rounded, size: 18),
                      label: const Text('Elegir carpeta'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _autoDetect,
                      icon: const Icon(Icons.phone_android_rounded, size: 18),
                      label: Text(
                        Platform.isAndroid
                            ? 'Escanear todo el teléfono'
                            : 'Detectar en el equipo',
                      ),
                    ),
                    Text(
                      'Nada sale de este equipo.',
                      style: chMono(palette, size: 9.5),
                    ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: ChSpace.md),
                  Text(
                    _error!,
                    style: TextStyle(fontSize: 11.5, color: palette.error),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Menú circular de cristal para las acciones de la cabecera.
class _RoundMenu<T> extends StatelessWidget {
  const _RoundMenu({
    required this.palette,
    required this.icon,
    required this.tooltip,
    required this.onSelected,
    required this.itemBuilder,
    this.initialValue,
  });

  final CyberHexPalette palette;
  final IconData icon;
  final String tooltip;
  final ValueChanged<T> onSelected;
  final PopupMenuItemBuilder<T> itemBuilder;
  final T? initialValue;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: palette.surfaceHigh,
        border: Border.all(color: palette.border),
      ),
      child: PopupMenuButton<T>(
        tooltip: tooltip,
        icon: Icon(icon, size: 20, color: palette.foreground),
        initialValue: initialValue,
        onSelected: onSelected,
        itemBuilder: itemBuilder,
      ),
    );
  }
}

/// Insignia de formato del estado vacío.
class _FormatChip extends StatelessWidget {
  const _FormatChip({required this.label, required this.palette});

  final String label;
  final CyberHexPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: palette.surfaceHigh,
        borderRadius: BorderRadius.circular(ChRadius.pill),
        border: Border.all(color: palette.border),
      ),
      child: Text(
        label,
        style: chMono(
          palette,
          size: 9,
          weight: FontWeight.w600,
          color: palette.muted,
        ),
      ),
    );
  }
}

/// Una pista de la biblioteca con lo que se deduce de su ruta.
class _Entry {
  _Entry({
    required this.track,
    required this.artist,
    required this.album,
    required this.folder,
    this.coverPath = '',
  });

  final LibraryTrack track;
  final String artist;
  final String album;

  /// Portada descargada en disco (vacío si no hay).
  final String coverPath;

  /// Carpeta relativa a la raíz escaneada ('.' si la pista está en la raíz).
  final String folder;

  String? _titleKey;
  String? _artistKey;
  String? _albumKey;
  String? _searchKey;

  String get titleKey => _titleKey ??= normalizeForSearch(track.title);
  String get artistKey => _artistKey ??= normalizeForSearch(artist);
  String get albumKey => _albumKey ??= normalizeForSearch(album);

  /// Texto normalizado para el filtro de la biblioteca, calculado una vez.
  String get searchKey => _searchKey ??= normalizeForSearch(
    '${track.title} ${track.fileTitle} $artist $album $folder',
  );

  /// `<raíz>/Artista/Álbum/pista.flac` → álbum es la carpeta de la pista y
  /// artista la de encima. Es una heurística declarada: el núcleo todavía no
  /// da etiquetas para la biblioteca.
  factory _Entry.of(LibraryTrack track, String root) {
    var relative = track.directory;
    if (root.isNotEmpty && relative.startsWith(root)) {
      relative = relative.substring(root.length);
    }
    relative = relative.replaceAll('\\', '/');
    final levels = [
      for (final part in relative.split('/'))
        if (part.isNotEmpty) part,
    ];
    return _Entry(
      track: track,
      // La etiqueta del archivo manda; la carpeta es solo el respaldo para
      // descargas sueltas sin tags. Antes se ignoraban los tags y todo caía en
      // «Sin clasificar» aunque el artista estuviera bien etiquetado.
      artist: track.artist.trim().isNotEmpty
          ? track.artist.trim()
          : (levels.length >= 2 ? levels[levels.length - 2] : ''),
      album: track.album.trim().isNotEmpty
          ? track.album.trim()
          : (levels.isNotEmpty ? levels.last : ''),
      folder: levels.isEmpty ? '.' : levels.join('/'),
      coverPath: track.coverPath,
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 78,
            child: Text(
              label,
              style: TextStyle(fontSize: 12, color: paletteOf(context).muted),
            ),
          ),
          Expanded(child: Text(value, style: const TextStyle(fontSize: 12))),
        ],
      ),
    );
  }
}

/// `205.4` → `3:25`. Horas si hace falta, para audios largos.
String _mmss(double seconds) {
  final total = seconds.isFinite && seconds > 0 ? seconds.round() : 0;
  final hours = total ~/ 3600;
  final minutes = (total % 3600) ~/ 60;
  final secs = total % 60;
  final mm = minutes.toString().padLeft(hours > 0 ? 2 : 1, '0');
  final ss = secs.toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
}


class _LibraryTabButton extends StatelessWidget {
  const _LibraryTabButton({
    required this.label,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final CyberHexPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChPressable(
      onTap: onTap,
      radius: ChRadius.md,
      semanticLabel: label,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(ChRadius.md),
          color: selected ? palette.surfaceHigh : Colors.transparent,
          border: Border.all(
            color: selected ? palette.accent : Colors.transparent,
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? palette.accent : palette.muted,
          ),
        ),
      ),
    );
  }
}
