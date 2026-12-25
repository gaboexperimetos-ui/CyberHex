import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../core/audio_downloader.dart';
import '../core/library_refresh.dart';
import '../core/library_root_store.dart';
import '../core/local_cache.dart';
import '../core/player_controller.dart';
import '../core/services/lyrics_service.dart';
import '../theme.dart';
import 'design/ch_ambient.dart';
import 'kit/ch_kit.dart';

/// Gestor de descargas: catálogo abierto (Internet Archive) o URL directa.
///
/// Dos caminos, la misma barra de progreso:
///
/// * **Buscar** en `archive.org` (API pública, sin clave): resultados → archivos
///   de audio del ítem → descargar.
/// * **Pegar** una URL directa a un MP3/FLAC/OGG (podcast, radio grabada, lo
///   que sea).
///
/// Lo descargado se guarda en la carpeta de música de la app y se puede añadir a
/// la cola en un toque; para que aparezca en la **biblioteca** hay que reescanear
/// la carpeta (el núcleo indexa, no se le puede «inyectar» una ruta).
class DownloaderPage extends StatefulWidget {
  const DownloaderPage({
    super.key,
    required this.controller,
    this.downloader,
    this.initialQuery = '',
    this.downloadDirectory,
    this.autoBest = false,
    this.fetchLyrics = true,
  });

  final PlayerController controller;

  /// Inyectable: las pruebas usan un cliente HTTP contra un servidor local.
  final AudioDownloader? downloader;

  /// Búsqueda con la que abrir (p. ej. «Artista Título» desde la biblioteca).
  final String initialQuery;

  /// Carpeta de la biblioteca donde dejar lo descargado. Si es `null` se usa
  /// la carpeta de la pista que suena o la de datos de la app.
  final String? downloadDirectory;

  /// Si es `true`, al abrir busca [initialQuery] y descarga en un paso la mejor
  /// copia del primer resultado, con portada y letra.
  final bool autoBest;

  /// Busca la letra en LRCLIB al terminar la descarga. Las pruebas lo apagan
  /// para no depender de la red.
  final bool fetchLyrics;

  @override
  State<DownloaderPage> createState() => _DownloaderPageState();
}

class _DownloaderPageState extends State<DownloaderPage> {
  late final AudioDownloader _downloader =
      widget.downloader ?? AudioDownloader();
  final TextEditingController _query = TextEditingController();
  final TextEditingController _url = TextEditingController();

  List<ArchiveItem> _results = const <ArchiveItem>[];
  ArchiveItem? _selected;
  List<AudioCandidate> _files = const <AudioCandidate>[];
  bool _searching = false;
  bool _loadingFiles = false;
  String? _message;

  DownloadProgress? _progress;
  AudioCandidate? _downloading;
  String? _downloadingItem;
  bool _byDownloads = false;
  String _formatFilter = '';
  bool _cancelRequested = false;
  final LyricsService _lyrics = LyricsService();

  @override
  void initState() {
    super.initState();
    _downloader.directory = _musicDirectory();
    final initial = widget.initialQuery.trim();
    if (initial.isNotEmpty) {
      _query.text = initial;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_boot());
      });
    }
  }

  /// Deja lista la carpeta de la biblioteca antes de buscar y, si toca,
  /// descarga en un solo paso.
  Future<void> _boot() async {
    if (widget.downloadDirectory == null) {
      try {
        final saved = await LibraryRootStore().load();
        if (!mounted) return;
        if (saved != null && saved.isNotEmpty) {
          setState(() => _downloader.directory = saved);
        }
      } catch (_) {
        // Sin raíz guardada se queda el destino por defecto.
      }
    }
    if (!mounted) return;
    if (widget.autoBest) {
      await _autoDownload();
    } else {
      await _search();
    }
  }

  @override
  void dispose() {
    if (widget.downloader == null) _downloader.close();
    _query.dispose();
    _url.dispose();
    super.dispose();
  }

  /// Carpeta de descargas: si la biblioteca ya escaneó algo, la carpeta de la
  /// pista que suena es el mejor destino posible.
  String _musicDirectory() {
    final explicit = widget.downloadDirectory;
    if (explicit != null && explicit.isNotEmpty) return explicit;
    final snapshot = widget.controller.snapshot;
    final index = snapshot.queueIndex;
    if (index >= 0 && index < snapshot.queue.length) {
      final path = snapshot.queue[index].path;
      final slash = path.lastIndexOf(Platform.pathSeparator);
      if (slash > 0) return path.substring(0, slash);
    }
    return _downloader.directory;
  }

  Future<void> _search() async {
    final query = _query.text.trim();
    if (query.isEmpty) {
      setState(() => _message = 'Escribe algo que buscar.');
      return;
    }
    setState(() {
      _searching = true;
      _message = null;
      _results = const <ArchiveItem>[];
      _files = const <AudioCandidate>[];
      _selected = null;
    });
    final results = await _downloader.search(query, byDownloads: _byDownloads);
    if (!mounted) return;
    setState(() {
      _searching = false;
      _results = results;
      _message = results.isEmpty
          ? 'Sin resultados (o sin conexión).'
          : '${results.length} resultados en Internet Archive.';
    });
  }

  Future<void> _openItem(ArchiveItem item) async {
    setState(() {
      _selected = item;
      _loadingFiles = true;
      _files = const <AudioCandidate>[];
      _message = null;
      _formatFilter = '';
    });
    final files = await _downloader.files(item.identifier);
    if (!mounted) return;
    setState(() {
      _loadingFiles = false;
      _files = files;
      _message = files.isEmpty
          ? 'Ese ítem no tiene archivos de audio reconocibles.'
          : '${files.length} archivos de audio.';
    });
  }

  Future<void> _downloadItem(ArchiveItem item) async {
    if (_downloading != null) return;
    setState(() {
      _downloadingItem = item.identifier;
      _message = 'Buscando el mejor archivo de «${item.title}»…';
      _progress = null;
    });
    final files = await _downloader.files(item.identifier);
    if (!mounted) return;
    if (files.isEmpty) {
      setState(() {
        _downloadingItem = null;
        _message = '«${item.title}» no tiene audio descargable.';
      });
      return;
    }
    // parseFiles ya ordena FLAC y MP3 primero; entre ellos se elige el que
    // coincide con lo buscado, porque el primer FLAC de un recopilatorio puede
    // ser otra canción.
    final best =
        AudioDownloader.bestCandidateFor(_query.text.trim(), files) ??
        files.first;
    setState(() {
      _selected = item;
      _files = files;
      _message = null;
    });
    await _download(best);
    if (mounted) setState(() => _downloadingItem = null);
  }

  /// Busca el texto y baja en un paso la mejor copia del primer resultado que
  /// tenga audio. Si el primero no sirve, prueba los siguientes.
  Future<void> _autoDownload() async {
    await _search();
    if (!mounted) return;
    if (_results.isEmpty) {
      setState(
        () => _message =
            'No encontré «${_query.text.trim()}» en Internet Archive.',
      );
      return;
    }
    for (final item in AudioDownloader.rankForQuery(
      _query.text.trim(),
      _results,
    ).take(5)) {
      if (!mounted) return;
      await _downloadItem(item);
      if (_downloaded != null) return;
    }
  }

  Future<void> _download(AudioCandidate candidate) async {
    final item = _selected;
    final tags = item == null
        ? DownloadTags(title: AudioDownloader.prettyName(candidate.name))
        : DownloadTags.fromArchive(item, candidate);
    _cancelRequested = false;
    setState(() {
      _downloading = candidate;
      _progress = const DownloadProgress(received: 0, total: -1);
      _message = null;
    });
    final file = await _downloader.download(
      candidate,
      fileName: item == null ? null : tags.fileNameFor(candidate),
      onProgress: (progress) {
        if (mounted) setState(() => _progress = progress);
      },
    );
    if (file != null) {
      // La etiqueta y la portada se escriben dentro del archivo para que la
      // biblioteca y el reproductor muestren «Artista - Título», no el nombre
      // crudo del archivo.
      await _downloader.applyTags(file, tags, fetchCover: item != null);
      if (widget.fetchLyrics) await _saveLyrics(file, tags);
    }
    if (!mounted) return;
    setState(() {
      _downloading = null;
      _progress = null;
      _message = file == null
          ? (_cancelRequested
                ? 'Descarga cancelada (se reanudará al reintentar).'
                : 'No se pudo descargar ${candidate.name}.')
          : 'Guardado «${tags.displayName}»';
    });
    if (file != null) {
      _downloaded = file;
      _downloadedName = tags.displayName;
      // Avisa a la biblioteca para que reescanea y muestre la pista nueva.
      requestLibraryRefresh();
    }
  }

  Future<void> _downloadAll() async {
    if (_downloading != null || _files.isEmpty) return;
    final total = _files.length;
    var ok = 0;
    for (final candidate in _files) {
      if (!mounted || _cancelRequested) break;
      await _download(candidate);
      if (!mounted) return;
      if (_downloaded != null) {
        ok++;
        setState(() => _downloaded = null);
      }
    }
    if (!mounted) return;
    setState(
      () => _message = _cancelRequested
          ? 'Descarga cancelada tras $ok de $total archivos.'
          : 'Descargadas $ok de $total canciones.',
    );
  }

  bool _matchesFormat(AudioCandidate candidate) {
    final format = candidate.format.toLowerCase();
    switch (_formatFilter) {
      case 'flac':
        return format.contains('flac');
      case 'mp3':
        return format.contains('mp3');
      case 'otros':
        return !format.contains('flac') && !format.contains('mp3');
      default:
        return true;
    }
  }

  void _setSortByDownloads(bool value) {
    if (_byDownloads == value) return;
    setState(() => _byDownloads = value);
    if (_query.text.trim().isNotEmpty) _search();
  }

  /// Guarda la letra de la pista en la caché privada (LRC si hay tiempos, si
  /// no texto plano). No rompe la descarga si LRCLIB no la tiene o no hay red.
  Future<void> _saveLyrics(File audio, DownloadTags tags) async {
    try {
      final result = await _lyrics.fetch(
        title: tags.title,
        artist: tags.artist,
        album: tags.album,
      );
      if (result == null) return;
      final text = result.rawLrc.trim().isNotEmpty
          ? result.rawLrc
          : result.plain;
      if (text.trim().isEmpty) return;
      final target = File(lyricsCachePath(audio.path));
      await target.parent.create(recursive: true);
      await target.writeAsString(text, flush: true);
    } catch (_) {
      // Letra opcional: la descarga ya está hecha.
    }
  }

  File? _downloaded;
  String _downloadedName = '';

  void _enqueueLast() {
    final file = _downloaded;
    if (file == null) return;
    final ok = widget.controller.enqueue(file.path);
    final name = _downloadedName.isEmpty
        ? file.path.split(Platform.pathSeparator).last
        : _downloadedName;
    setState(
      () => _message = ok
          ? '«$name» añadida a la cola.'
          : 'El motor no aceptó la pista.',
    );
  }

  Future<void> _downloadUrl() async {
    final url = _url.text.trim();
    if (!url.startsWith('http')) {
      setState(() => _message = 'Pega una URL que empiece por http(s).');
      return;
    }
    await _download(candidateFromUrl(url));
  }

  @override
  Widget build(BuildContext context) {
    final palette = paletteOf(context);
    final progress = _progress;
    final fraction = progress?.fraction;
    return ChPageScaffold(
      eyebrow: 'CyberHex · descargas',
      title: 'Descargas',
      subtitle: 'Internet Archive · audio libre',
      maxWidth: 820,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          TextField(
            controller: _query,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              labelText: 'Buscar en Internet Archive',
              hintText: 'por ejemplo: blues 1927, piano nocturno…',
              labelStyle: TextStyle(fontSize: 12, color: palette.muted),
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              suffixIcon: IconButton(
                tooltip: 'Buscar',
                onPressed: _searching ? null : _search,
                icon: _searching
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.arrow_forward_rounded, size: 20),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              ChoiceChip(
                label: const Text('Relevancia'),
                selected: !_byDownloads,
                onSelected: (_) => _setSortByDownloads(false),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('Populares'),
                selected: _byDownloads,
                onSelected: (_) => _setSortByDownloads(true),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
              labelText: 'URL directa de audio',
              hintText: 'https://…/episodio.mp3',
              labelStyle: TextStyle(fontSize: 12, color: palette.muted),
              prefixIcon: const Icon(Icons.link_rounded, size: 20),
              suffixIcon: IconButton(
                tooltip: 'Descargar la URL',
                onPressed: _downloading == null ? _downloadUrl : null,
                icon: const Icon(Icons.download_rounded, size: 20),
              ),
            ),
          ),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                _message!,
                style: TextStyle(fontSize: 12, color: palette.accent),
              ),
            ),
          if (_downloading != null) ...[
            const SizedBox(height: 14),
            Text(
              'Descargando ${_downloading!.name}',
              style: TextStyle(fontSize: 12, color: palette.foreground),
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: fraction,
              minHeight: 6,
              backgroundColor: palette.surfaceHigh,
              color: palette.accent,
            ),
            const SizedBox(height: 4),
            Text(
              progress == null
                  ? ''
                  : fraction == null
                  ? '${_kib(progress.received)} recibidos'
                  : '${(fraction * 100).round()} % · '
                        '${_kib(progress.received)} de ${_kib(progress.total)}',
              style: TextStyle(fontSize: 11, color: palette.muted),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _cancelRequested
                    ? null
                    : () {
                        setState(() => _cancelRequested = true);
                        _downloader.cancelDownloads();
                      },
                icon: const Icon(Icons.close_rounded, size: 16),
                label: const Text('Cancelar'),
              ),
            ),
          ],
          if (_downloaded != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _enqueueLast,
                icon: const Icon(Icons.playlist_add_rounded, size: 18),
                label: const Text('Añadir a la cola'),
              ),
            ),
          if (_results.isNotEmpty) ...[
            const _Label('Resultados'),
            for (final item in _results)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: _selected?.identifier == item.identifier
                    ? ChHexBadge(
                        icon: Icons.radio_button_checked_rounded,
                        palette: palette,
                        size: 40,
                      )
                    : ChCoverThumb(
                        seed: item.title,
                        palette: palette,
                        size: 40,
                      ),
                title: Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: chTitle(palette, size: 13.5),
                ),
                subtitle: Text(
                  item.subtitle.isEmpty ? item.identifier : item.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: palette.muted),
                ),
                trailing: IconButton(
                  tooltip: 'Descargar la mejor copia',
                  onPressed: _downloading == null
                      ? () => _downloadItem(item)
                      : null,
                  icon: _downloadingItem == item.identifier
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.download_rounded, size: 20),
                ),
                onTap: _loadingFiles ? null : () => _openItem(item),
              ),
          ],
          if (_loadingFiles)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (_files.isNotEmpty) ...[
            _Label('Archivos de ${_selected?.title ?? ''}'),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final option in const <(String, String)>[
                    ('', 'Todos'),
                    ('flac', 'FLAC'),
                    ('mp3', 'MP3'),
                    ('otros', 'Otros'),
                  ]) ...[
                    ChoiceChip(
                      label: Text(option.$2),
                      selected: _formatFilter == option.$1,
                      onSelected: (_) =>
                          setState(() => _formatFilter = option.$1),
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _downloading == null ? _downloadAll : null,
                icon: const Icon(Icons.download_for_offline_rounded, size: 18),
                label: Text('Descargar todo (${_files.length})'),
              ),
            ),
            for (final candidate in _files.where(_matchesFormat))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: ChHexBadge(
                  icon: Icons.audio_file_outlined,
                  palette: palette,
                  size: 40,
                  color: palette.muted,
                ),
                title: Text(
                  AudioDownloader.prettyName(candidate.name),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: chTitle(palette, size: 13.5),
                ),
                subtitle: Text(
                  '${candidate.format} · ${candidate.sizeLabel}',
                  style: TextStyle(fontSize: 11, color: palette.muted),
                ),
                trailing: IconButton(
                  tooltip: 'Descargar',
                  onPressed: _downloading == null
                      ? () => _download(candidate)
                      : null,
                  icon: const Icon(Icons.download_rounded, size: 20),
                ),
              ),
          ],
        ],
      ),
    );
  }

  static String _kib(int bytes) {
    if (bytes <= 0) return '0 KiB';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KiB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MiB';
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 20, 0, 6),
      child: ChSectionHeader(text, palette: paletteOf(context)),
    );
  }
}
