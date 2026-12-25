import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'session_store.dart';
import 'tag_editor.dart';

/// Un resultado de búsqueda en Internet Archive.
class ArchiveItem {
  const ArchiveItem({
    required this.identifier,
    required this.title,
    this.creator = '',
    this.year = '',
    this.downloads = 0,
  });

  final String identifier;
  final String title;
  final String creator;
  final String year;
  final int downloads;

  String get subtitle => <String>[
    if (creator.isNotEmpty) creator,
    if (year.isNotEmpty) year,
    if (downloads > 0) '$downloads descargas',
  ].join(' · ');

  @override
  String toString() => 'ArchiveItem($identifier, $title)';
}

/// Un archivo descargable dentro de un ítem.
class AudioCandidate {
  const AudioCandidate({
    required this.url,
    required this.name,
    required this.format,
    this.size = 0,
  });

  final String url;
  final String name;

  /// Formato tal como lo declara el catálogo («VBR MP3», «Flac»…).
  final String format;

  final int size;

  String get sizeLabel {
    if (size <= 0) return 'tamaño desconocido';
    if (size < 1024 * 1024) return '${(size / 1024).round()} KiB';
    return '${(size / (1024 * 1024)).toStringAsFixed(1)} MiB';
  }

  String get label => '$name · $format · $sizeLabel';

  @override
  String toString() => 'AudioCandidate($name, $format)';
}

/// Una canción propuesta por el onboarding: el mejor archivo de un ítem.
class ArchivePick {
  const ArchivePick({required this.item, required this.candidate});

  final ArchiveItem item;
  final AudioCandidate candidate;

  /// Nombre presentable del archivo («03 - Blue Moon.mp3» → «Blue Moon»).
  String get songName => AudioDownloader.prettyName(candidate.name);

  /// Artista o, si el ítem no lo declara, el título del ítem.
  String get artist => item.creator.isNotEmpty ? item.creator : item.title;

  @override
  String toString() => 'ArchivePick($songName)';
}

/// Progreso de descarga, en bytes.
class DownloadProgress {
  const DownloadProgress({required this.received, required this.total});

  final int received;

  /// -1 si el servidor no dijo el tamaño.
  final int total;

  /// 0..1, o `null` si no se conoce el total.
  double? get fraction =>
      total > 0 ? (received / total).clamp(0.0, 1.0).toDouble() : null;

  @override
  String toString() => 'DownloadProgress($received/$total)';
}

/// Metadatos con los que se etiqueta una descarga.
///
/// Internet Archive devuelve ítems y nombres de archivo, no fichas de canción:
/// sin esto la biblioteca muestra «03 - Blue_Moon» y el reproductor se queda
/// sin carátula. [AudioDownloader.applyTags] escribe título, artista, álbum y
/// portada dentro del propio archivo para que el motor y Android los lean.
class DownloadTags {
  const DownloadTags({
    required this.title,
    this.artist = '',
    this.album = '',
    this.year = '',
    this.genre = '',
    this.track = 0,
  });

  final String title;
  final String artist;
  final String album;
  final String year;
  final String genre;
  final int track;

  /// «Artista - Título» o solo el título.
  String get displayName {
    final cleanTitle = title.trim().isEmpty ? 'Canción' : title.trim();
    final cleanArtist = artist.trim();
    return cleanArtist.isEmpty ? cleanTitle : '$cleanArtist - $cleanTitle';
  }

  /// Ficha derivada de un ítem y su archivo: el nombre del archivo da el
  /// título y el ítem, el artista y el álbum.
  factory DownloadTags.fromArchive(ArchiveItem item, AudioCandidate candidate) {
    final creator = item.creator.trim();
    return DownloadTags(
      title: AudioDownloader.prettyName(candidate.name),
      artist: creator.isNotEmpty ? creator : item.title.trim(),
      album: item.title.trim(),
      year: item.year.trim(),
    );
  }

  /// Nombre de archivo único y legible, con la extensión del original.
  String fileNameFor(AudioCandidate candidate) {
    final name = candidate.name;
    final dot = name.lastIndexOf('.');
    final extension = dot > 0 ? name.substring(dot) : '.mp3';
    return '${AudioDownloader.sanitize(displayName)}$extension';
  }

  TrackTags toTrackTags({Uint8List? cover}) => TrackTags(
    title: title.trim(),
    artist: artist.trim(),
    album: album.trim(),
    year: year.trim(),
    genre: genre.trim(),
    track: track,
    cover: cover,
  );
}

/// Descarga audio de **fuentes abiertas** (Internet Archive) o de una URL
/// directa, sin paquetes: `dart:io` `HttpClient` y ya.
/// Todo lo que se puede probar sin red son funciones puras sobre el JSON
/// ([parseSearch], [parseFiles]) y la descarga usa un `HttpClient` inyectable,
/// así que las pruebas levantan un servidor local y descargan de verdad.
class AudioDownloader {
  AudioDownloader({HttpClient? client, String? directory})
    : _client = client ?? HttpClient()
        ..connectionTimeout = const Duration(seconds: 20),
      directory = directory ?? StorageDirectory.current.path;

  /// Dónde se guardan las descargas por defecto.
  ///
  /// Es mutable a propósito: la página lo reapunta al disco de la biblioteca
  /// (la carpeta de la pista que suena) nada más abrirse.
  String directory;

  final HttpClient _client;
  bool _cancelled = false;

  /// Pide cortar la descarga en curso; el `.part` se conserva para reanudarla.
  void cancelDownloads() => _cancelled = true;

  static const String searchEndpoint = 'https://archive.org/advancedsearch.php';
  static const String metadataEndpoint = 'https://archive.org/metadata';

  /// Formatos que se ofrecen (el resto del ítem no es audio reproducible).
  static const Set<String> audioFormats = <String>{
    'VBR MP3',
    'MP3',
    '128Kbps MP3',
    '64Kbps MP3',
    'Ogg Vorbis',
    'Flac',
    '24bit Flac',
    '24bit FLAC',
    'AIFF',
    'WAVE',
  };

  /// Busca en el catálogo público. Devuelve lista vacía si algo falla: la UI
  /// enseña «sin resultados» en vez de un error de red críptico.
  Future<List<ArchiveItem>> search(
    String query, {
    int rows = 12,
    bool byDownloads = false,
  }) async {
    final clean = query.trim();
    if (clean.isEmpty) return const <ArchiveItem>[];
    final uri = Uri.https(
      'archive.org',
      '/advancedsearch.php',
      <String, String>{
        'q': '$clean AND mediatype:(audio)',
        'fl': 'identifier,title,creator,year,downloads',
        'rows': '$rows',
        'page': '1',
        'output': 'json',
        if (byDownloads) 'sort': 'downloads desc',
      },
    );
    final json = await _getJson(uri);
    return json == null ? const <ArchiveItem>[] : parseSearch(json);
  }

  /// Archivos de audio de un ítem.
  Future<List<AudioCandidate>> files(String identifier) async {
    if (identifier.trim().isEmpty) return const <AudioCandidate>[];
    final uri = Uri.parse(
      '$metadataEndpoint/${Uri.encodeComponent(identifier)}',
    );
    final json = await _getJson(uri);
    return json == null
        ? const <AudioCandidate>[]
        : parseFiles(identifier, json);
  }

  /// Propone hasta [count] canciones sueltas para los gustos elegidos.
  ///
  /// Internet Archive busca ítems (álbumes, recopilatorios), no pistas: por
  /// cada ítem se toma su mejor archivo de audio y se ofrece como una canción.
  /// Se deduplica por identificador y se corta al llegar a [count]; si una
  /// consulta no da resultados se sigue con la siguiente sin romper el flujo.
  Future<List<ArchivePick>> suggest(
    List<String> genres, {
    int count = 10,
  }) async {
    final picks = <ArchivePick>[];
    final seen = <String>{};
    for (final genre in genres) {
      if (picks.length >= count) break;
      final items = await search(genre, rows: 10);
      for (final item in items) {
        if (picks.length >= count) break;
        if (!seen.add(item.identifier)) continue;
        final files = await this.files(item.identifier);
        if (files.isEmpty) continue;
        picks.add(ArchivePick(item: item, candidate: files.first));
      }
    }
    return List<ArchivePick>.unmodifiable(picks);
  }

  /// Descarga [candidate] a [directory] (o al de por defecto).
  ///
  /// Sin barra de progreso propia: llama a [onProgress] con cada bloque.
  Future<File?> download(
    AudioCandidate candidate, {
    void Function(DownloadProgress progress)? onProgress,
    String? directory,
    String? fileName,
    bool overwrite = false,
  }) async {
    final target = File(
      '${directory ?? this.directory}'
      '${Platform.pathSeparator}'
      '${sanitize(fileName ?? candidate.name)}',
    );
    if (target.existsSync() && !overwrite) return target;
    target.parent.createSync(recursive: true);
    final temp = File('${target.path}.part');
    if (overwrite && temp.existsSync()) temp.deleteSync();
    _cancelled = false;
    var received = temp.existsSync() ? temp.lengthSync() : 0;
    IOSink? sink;
    try {
      final request = await _client.getUrl(Uri.parse(candidate.url));
      if (received > 0) {
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=$received-');
      }
      final response = await request.close();
      if (response.statusCode == HttpStatus.requestedRangeNotSatisfiable) {
        await response.drain<void>();
        if (temp.existsSync()) temp.deleteSync();
        return null;
      }
      final resuming =
          received > 0 && response.statusCode == HttpStatus.partialContent;
      if (!resuming) received = 0;
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.drain<void>();
        return null;
      }
      final out = temp.openWrite(
        mode: resuming ? FileMode.append : FileMode.write,
      );
      sink = out;
      final length = response.contentLength;
      final total = resuming && length > 0
          ? received + length
          : (length > 0 ? length : candidate.size);
      onProgress?.call(DownloadProgress(received: received, total: total));
      await for (final chunk in response) {
        if (_cancelled) {
          await out.flush();
          await out.close();
          sink = null;
          return null;
        }
        out.add(chunk);
        received += chunk.length;
        onProgress?.call(DownloadProgress(received: received, total: total));
      }
      await out.flush();
      await out.close();
      sink = null;
      if (target.existsSync()) target.deleteSync();
      await temp.rename(target.path);
      return target;
    } catch (_) {
      try {
        await sink?.close();
      } catch (_) {
        // El sink ya podía estar cerrado.
      }
      // Se conserva el `.part` para reanudar la próxima vez.
      return null;
    }
  }

  /// Portada de la canción en **iTunes** (API pública, sin clave).
  ///
  /// Se pide la imagen a 600×600 en vez de la miniatura de 100×100. Devuelve
  /// `null` si no hay una coincidencia razonable o si no hay red: una descarga
  /// sin carátula es mejor que una con la portada de otra canción.
  Future<Uint8List?> findCover({
    required String title,
    String artist = '',
    String album = '',
  }) async {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) return null;
    final queries = <String>[
      if (artist.trim().isNotEmpty) '${artist.trim()} $cleanTitle',
      cleanTitle,
      if (album.trim().isNotEmpty) album.trim(),
    ];
    for (final query in queries) {
      final json = await _getJson(
        Uri.https('itunes.apple.com', '/search', <String, String>{
          'term': query,
          'entity': 'song',
          'media': 'music',
          'limit': '8',
        }),
      ).timeout(const Duration(seconds: 12), onTimeout: () => null);
      if (json is! Map) continue;
      final results = json['results'];
      if (results is! List) continue;
      var bestUrl = '';
      var bestScore = 0.0;
      for (final raw in results) {
        if (raw is! Map) continue;
        final url = _itunesArtwork(raw);
        if (url.isEmpty) continue;
        final score = _coverScore(
          title: cleanTitle,
          artist: artist,
          candidateTitle: _string(raw['trackName']),
          candidateArtist: _string(raw['artistName']),
        );
        if (score > bestScore) {
          bestScore = score;
          bestUrl = url;
        }
      }
      if (bestUrl.isNotEmpty && bestScore >= 0.4) {
        final bytes = await _getBytes(bestUrl)
            .timeout(const Duration(seconds: 20), onTimeout: () => null);
        if (bytes != null) return bytes;
      }
    }
    return null;
  }

  /// Escribe [tags] dentro de [file] y, si se puede, le incrusta la portada.
  ///
  /// Respeta lo que ya traiga el archivo: si el MP3/FLAC descargado tiene
  /// título, artista o carátula propios, se conservan y solo se rellenan los
  /// huecos. Devuelve `false` si el formato no admite etiquetas o si no se
  /// pudo escribir; la descarga en sí ya está hecha.
  Future<bool> applyTags(
    File file,
    DownloadTags tags, {
    bool fetchCover = true,
    Uint8List? cover,
  }) async {
    if (!file.existsSync() || !TagEditor.canWrite(file.path)) return false;
    final existing = TagEditor.readHeader(file);
    var art = cover ?? existing.cover;
    if (art == null && fetchCover) {
      art = await findCover(
        title: tags.title,
        artist: tags.artist,
        album: tags.album,
      );
    }
    final merged = TrackTags(
      title: existing.title.trim().isNotEmpty
          ? existing.title
          : tags.title.trim(),
      artist: existing.artist.trim().isNotEmpty
          ? existing.artist
          : tags.artist.trim(),
      album: existing.album.trim().isNotEmpty
          ? existing.album
          : tags.album.trim(),
      year: existing.year.trim().isNotEmpty ? existing.year : tags.year.trim(),
      genre: existing.genre.trim().isNotEmpty
          ? existing.genre
          : tags.genre.trim(),
      track: existing.track > 0 ? existing.track : tags.track,
      cover: art,
    );
    final report = await TagEditor.write(file, merged);
    return report.ok;
  }

  /// Cierra el cliente HTTP (lo llama la pantalla al salir).
  void close() => _client.close(force: true);

  Future<Uint8List?> _getBytes(String url) async {
    try {
      final request = await _client.getUrl(Uri.parse(url));
      final response = await request.close();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.drain<void>();
        return null;
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response) {
        builder.add(chunk);
        if (builder.length > 12 * 1024 * 1024) {
          await response.drain<void>();
          return null;
        }
      }
      final bytes = builder.takeBytes();
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  /// iTunes guarda el arte en 100×100; cambiar el sufijo lo pide en 600×600.
  static String _itunesArtwork(Map raw) {
    final url = _string(raw['artworkUrl100']);
    if (url.isEmpty) return '';
    return url
        .replaceAll('100x100bb', '600x600bb')
        .replaceAll('100x100-75', '600x600-75');
  }

  static double _coverScore({
    required String title,
    required String artist,
    required String candidateTitle,
    required String candidateArtist,
  }) {
    final titleScore = _similarity(title, candidateTitle);
    if (artist.trim().isEmpty) return titleScore;
    return titleScore * 0.7 + _similarity(artist, candidateArtist) * 0.3;
  }

  static double _similarity(String a, String b) {
    final left = _normalize(a);
    final right = _normalize(b);
    if (left.isEmpty || right.isEmpty) return 0;
    if (left == right) return 1;
    if (left.contains(right) || right.contains(left)) return 0.85;
    final leftTokens = left.split(' ').toSet();
    final rightTokens = right.split(' ').toSet();
    final common = leftTokens.intersection(rightTokens).length;
    if (common == 0) return 0;
    return common / math.max(leftTokens.length, rightTokens.length);
  }

  static String _normalize(String value) {
    var text = value.toLowerCase();
    text = text.replaceAll(RegExp(r'\([^)]*\)'), ' ');
    text = text.replaceAll(RegExp(r'\[[^\]]*\]'), ' ');
    text = text.replaceAll(RegExp(r'[^a-z0-9áéíóúüñ]+'), ' ');
    return text.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  Future<Object?> _getJson(Uri uri) async {
    try {
      final request = await _client.getUrl(uri);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close();
      if (response.statusCode != 200) {
        await response.drain<void>();
        return null;
      }
      final body = await response.transform(utf8.decoder).join();
      return jsonDecode(body);
    } catch (_) {
      return null;
    }
  }

  // --- parsers (puros) -----------------------------------------------------

  /// `{response: {docs: […]}}` del buscador.
  static List<ArchiveItem> parseSearch(Object? json) {
    if (json is! Map) return const <ArchiveItem>[];
    final response = json['response'];
    if (response is! Map) return const <ArchiveItem>[];
    final docs = response['docs'];
    if (docs is! List) return const <ArchiveItem>[];
    final out = <ArchiveItem>[];
    for (final doc in docs) {
      if (doc is! Map) continue;
      final identifier = _string(doc['identifier']);
      if (identifier.isEmpty) continue;
      final creator = doc['creator'];
      out.add(
        ArchiveItem(
          identifier: identifier,
          title: _string(doc['title']).isEmpty
              ? identifier
              : _string(doc['title']),
          creator: creator is List
              ? creator.whereType<String>().take(2).join(', ')
              : _string(creator),
          year: _string(doc['year']),
          downloads: doc['downloads'] is num
              ? (doc['downloads']! as num).toInt()
              : 0,
        ),
      );
    }
    return List<ArchiveItem>.unmodifiable(out);
  }

  /// `{files: [{name, format, size}], …}` de la metadata del ítem.
  static List<AudioCandidate> parseFiles(String identifier, Object? json) {
    if (json is! Map) return const <AudioCandidate>[];
    final files = json['files'];
    if (files is! List) return const <AudioCandidate>[];
    final out = <AudioCandidate>[];
    for (final entry in files) {
      if (entry is! Map) continue;
      final name = _string(entry['name']);
      if (name.isEmpty || !_looksLikeAudio(name)) continue;
      final format = _string(entry['format']);
      if (format.isNotEmpty && !audioFormats.contains(format)) {
        // Un .mp3 declarado «Metadata» no se ofrece; el resto sí.
        if (!_looksLikeAudio(name)) continue;
      }
      out.add(
        AudioCandidate(
          url:
              'https://archive.org/download/${Uri.encodeComponent(identifier)}'
              '/${Uri.encodeComponent(name)}',
          name: name,
          format: format.isEmpty ? _extension(name).toUpperCase() : format,
          size: entry['size'] is num ? (entry['size']! as num).toInt() : 0,
        ),
      );
    }
    // Los FLAC y MP3 primero, y cada grupo por nombre.
    out.sort((a, b) {
      final byFormat = _rank(b.format).compareTo(_rank(a.format));
      return byFormat != 0 ? byFormat : a.name.compareTo(b.name);
    });
    return List<AudioCandidate>.unmodifiable(out);
  }

  /// Ordena los resultados del buscador por cercanía a [query].
  ///
  /// Internet Archive ordena por su propia relevancia y a veces coloca delante
  /// conciertos sueltos o recopilatorios que no son la canción pedida. Aquí se
  /// puntúa título + creador contra la consulta y se conserva el orden original
  /// como desempate, para que «descargar la mejor versión» elija lo que el
  /// usuario escribió antes que lo más descargado.
  static List<ArchiveItem> rankForQuery(String query, List<ArchiveItem> items) {
    if (items.length < 2) return List<ArchiveItem>.unmodifiable(items);
    final ranked = <({int index, ArchiveItem item, double score})>[
      for (var i = 0; i < items.length; i++)
        (index: i, item: items[i], score: _itemScore(query, items[i])),
    ];
    ranked.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      return byScore != 0 ? byScore : a.index.compareTo(b.index);
    });
    return List<ArchiveItem>.unmodifiable(<ArchiveItem>[
      for (final entry in ranked) entry.item,
    ]);
  }

  /// Elige el archivo que mejor corresponde a [query].
  ///
  /// El nombre del archivo pesa más que el formato: un FLAC de otra canción no
  /// sirve de nada. A igualdad de nombre, gana FLAC sobre MP3.
  static AudioCandidate? bestCandidateFor(
    String query,
    List<AudioCandidate> files,
  ) {
    if (files.isEmpty) return null;
    AudioCandidate best = files.first;
    var bestScore = double.negativeInfinity;
    for (final file in files) {
      final nameScore = _similarity(query, prettyName(file.name));
      final score = nameScore * 3 + _rank(file.format) * 0.5;
      if (score > bestScore) {
        bestScore = score;
        best = file;
      }
    }
    return best;
  }

  static double _itemScore(String query, ArchiveItem item) {
    if (query.trim().isEmpty) return 0;
    final both = _similarity(query, '${item.title} ${item.creator}');
    final title = _similarity(query, item.title);
    return math.max(both, title);
  }

  /// Nombre presentable para una canción: sin extensión, sin guiones bajos y
  /// sin el número de pista del principio.
  static String prettyName(String name) {
    var clean = name.split(RegExp(r'[/\\]')).last;
    final dot = clean.lastIndexOf('.');
    if (dot > 0) clean = clean.substring(0, dot);
    clean = clean.replaceAll('_', ' ');
    clean = clean.replaceFirst(RegExp(r'^\s*\d{1,3}\s*[-.)]\s*'), '');
    clean = clean.replaceAll(RegExp(r'\s+'), ' ').trim();
    return clean.isEmpty ? 'Canción' : clean;
  }

  /// Nombre seguro: sin separadores ni caracteres que el sistema no acepte.
  static String sanitize(String name) {
    var clean = name.split(RegExp(r'[/\\]')).last;
    clean = clean.replaceAll(RegExp(r'[<>:"|?*\x00-\x1F]'), '_').trim();
    if (clean.isEmpty) clean = 'descarga.mp3';
    // Android/Linux: 255 bytes por nombre.
    if (clean.length > 180) {
      final dot = clean.lastIndexOf('.');
      final extension = dot > 0 ? clean.substring(dot) : '';
      clean = clean.substring(0, 180 - extension.length) + extension;
    }
    return clean;
  }

  static bool _looksLikeAudio(String name) {
    final lower = name.toLowerCase();
    return lower.endsWith('.mp3') ||
        lower.endsWith('.flac') ||
        lower.endsWith('.ogg') ||
        lower.endsWith('.opus') ||
        lower.endsWith('.wav') ||
        lower.endsWith('.m4a') ||
        lower.endsWith('.aiff') ||
        lower.endsWith('.dts');
  }

  static int _rank(String format) {
    final lower = format.toLowerCase();
    if (lower.contains('flac')) return 3;
    if (lower.contains('mp3')) return 2;
    if (lower.contains('ogg') || lower.contains('opus')) return 1;
    return 0;
  }

  static String _extension(String name) {
    final dot = name.lastIndexOf('.');
    return dot < 0 ? 'audio' : name.substring(dot + 1);
  }

  static String _string(Object? value) {
    if (value is String) return value.trim();
    if (value is num) return '$value';
    return '';
  }
}

/// Atajo para la UI: pegar una URL directa y bajarla con el nombre del enlace.
AudioCandidate candidateFromUrl(String url) {
  final uri = Uri.tryParse(url.trim());
  final name = uri == null || uri.pathSegments.isEmpty
      ? 'descarga.mp3'
      : Uri.decodeComponent(uri.pathSegments.last);
  return AudioCandidate(
    url: url.trim(),
    name: AudioDownloader.sanitize(name),
    format: 'URL directa',
  );
}
