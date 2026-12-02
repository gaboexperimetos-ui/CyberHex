import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../enrichment_store.dart';
import '../local_cache.dart';
import '../player_api.dart';
import '../session_store.dart';
import 'lyrics_service.dart';

/// Avance del enriquecimiento, para pintar la barra de progreso.
class EnrichmentProgress {
  const EnrichmentProgress({
    required this.done,
    required this.total,
    required this.matched,
    required this.covers,
    required this.lyrics,
    this.current = '',
  });

  final int done;
  final int total;
  final int matched;
  final int covers;
  final int lyrics;
  final String current;

  double get fraction => total <= 0 ? 0 : (done / total).clamp(0.0, 1.0);
}

/// Resultado final de una pasada.
class EnrichmentReport {
  const EnrichmentReport({
    required this.scanned,
    required this.matched,
    required this.covers,
    required this.lyrics,
    required this.failed,
  });

  final int scanned;
  final int matched;
  final int covers;
  final int lyrics;
  final int failed;

  @override
  String toString() =>
      'EnrichmentReport($scanned pistas, $matched coincidencias, '
      '$covers portadas, $lyrics letras, $failed fallos)';
}

/// Busca título, artista, álbum y portada en **Deezer** (API pública, sin
/// clave) y la letra en **LRCLIB**. No descarga audio ni toca los archivos
/// originales: guarda portadas y `.lrc` en la carpeta privada de la app.
class LibraryEnricher {
  LibraryEnricher({
    http.Client? client,
    EnrichmentStore? store,
    LyricsService? lyrics,
    String? directory,
  }) : _client = client ?? http.Client(),
       store = store ?? EnrichmentStore(),
       _lyrics = lyrics ?? LyricsService(),
       directory = directory ?? StorageDirectory.current.path;

  final http.Client _client;
  final EnrichmentStore store;
  final LyricsService _lyrics;
  final String directory;

  /// Pausa entre pistas: Deezer limita a ~50 peticiones cada 5 s.
  static const Duration _pause = Duration(milliseconds: 130);

  /// Versión del criterio de emparejado. Al cambiarla, las entradas viejas se
  /// vuelven a buscar: antes se aceptaba el primer resultado de Deezer sin
  /// comprobar que fuera la misma canción.
  static const String _source = 'deezer+itunes+lrclib/v4';

  /// Puntuación mínima para aceptar una coincidencia. Por debajo se deja el
  /// nombre local en vez de escribir uno equivocado.
  static const double _threshold = 0.62;

  /// Umbral para aceptar la portada de un álbum cuando el título de la pista
  /// no se pudo emparejar. Es más alto: preferimos dejar sin portada antes
  /// que poner la de otro disco.
  static const double _albumThreshold = 0.7;

  Future<EnrichmentReport> run(
    List<LibraryTrack> tracks, {
    void Function(EnrichmentProgress)? onProgress,
    bool Function()? cancelled,
  }) async {
    await store.ensureLoaded();
    final coversDir = Directory('$directory/covers');
    final lyricsDir = Directory('$directory/lyrics');
    try {
      coversDir.createSync(recursive: true);
      lyricsDir.createSync(recursive: true);
    } catch (_) {
      // Sin disco no se puede cachear; se sigue intentando igual.
    }

    var matched = 0;
    var coverCount = 0;
    var lyricCount = 0;
    var failed = 0;
    var done = 0;
    final pending = <String, Enrichment>{};

    // Portada ya conocida por álbum: si otra pista de la misma carpeta o del
    // mismo disco ya tiene carátula, se reutiliza para las que Deezer no sepa
    // emparejar. Evita dejar un disco entero sin portada por una pista rara.
    final albumCovers = <String, String>{};
    final folderCovers = <String, String>{};
    for (final track in tracks) {
      final key = _albumKey(track);
      if (key.isEmpty) continue;
      final saved = store.forPath(track.path);
      if (saved != null &&
          saved.coverPath.isNotEmpty &&
          File(saved.coverPath).existsSync()) {
        albumCovers[key] = saved.coverPath;
        final folderKey = _folderKey(track.path);
        if (folderKey.isNotEmpty) folderCovers[folderKey] = saved.coverPath;
      }
    }

    // Caché de arte local por carpeta: evita listar el mismo directorio una
    // vez por pista.
    final localArtCache = <String, String>{};

    for (final track in tracks) {
      if (cancelled?.call() ?? false) break;
      done++;

      final existing = store.forPath(track.path);
      if (existing != null &&
          existing.source == _source &&
          existing.coverPath.isNotEmpty &&
          File(existing.coverPath).existsSync() &&
          (existing.lyricsPath.isEmpty ||
              File(existing.lyricsPath).existsSync())) {
        matched++;
        coverCount++;
        if (existing.lyricsPath.isNotEmpty) lyricCount++;
        onProgress?.call(
          EnrichmentProgress(
            done: done,
            total: tracks.length,
            matched: matched,
            covers: coverCount,
            lyrics: lyricCount,
            current: track.title,
          ),
        );
        continue;
      }

      try {
        // Portada que ya conocemos sin salir a la red: mismo álbum, misma
        // carpeta con nombre de disco, o un cover.jpg dentro de la carpeta.
        var reusedCover = _knownCover(
          track,
          albumCovers,
          folderCovers,
          localArtCache,
        );
        var hit = await _search(track);
        // Respaldo en otro catálogo: Deezer no tiene todo el catálogo.
        if (hit == null) hit = await _searchItunes(track);
        // Sin coincidencia de canción, se busca solo el disco.
        if (hit == null && reusedCover.isEmpty) hit = await _albumHit(track);
        if (hit == null && reusedCover.isEmpty) {
          failed++;
        } else {
          matched++;
          final hitTitle = hit == null ? '' : _text(hit['title']);
          final hitArtist = _text((hit?['artist'] as Map?)?['name']);
          final albumMap = hit?['album'] as Map?;
          final hitAlbum = _text(albumMap?['title']);
          // El título emparejado se guarda como metadato, pero la biblioteca
          // enseña el título local ([title] en `_decorate`): así la lista no se
          // reordena sola al enriquecer. El título del resultado sí se usa para
          // buscar la letra, porque suele estar mejor escrito que el archivo.
          final title = track.hasTags && track.title.isNotEmpty
              ? track.title
              : (hitTitle.isNotEmpty ? hitTitle : track.title);
          final searchTitle = hitTitle.isNotEmpty ? hitTitle : track.title;
          final artist = track.hasTags && track.artist.isNotEmpty
              ? track.artist
              : hitArtist;
          final album = track.hasTags && track.album.isNotEmpty
              ? track.album
              : hitAlbum;
          final coverUrl = await _coverUrl(albumMap);
          // Si el resultado de la canción no trae arte, se prueba el disco
          // como respaldo aunque el título sí haya emparejado.
          var finalCoverUrl = coverUrl;
          if (finalCoverUrl.isEmpty && reusedCover.isEmpty) {
            final albumHit = await _albumHit(track);
            final albumMap2 = albumHit?['album'] as Map?;
            finalCoverUrl = await _coverUrl(albumMap2);
          }

          var coverPath = existing?.coverPath ?? '';
          if (reusedCover.isNotEmpty) {
            coverPath = reusedCover;
            coverCount++;
          } else if (finalCoverUrl.isNotEmpty) {
            final saved = await _downloadCover(
              finalCoverUrl,
              track.path,
              coversDir,
            );
            if (saved != null) {
              coverPath = saved;
              coverCount++;
            }
          }

          var lyricsPath = existing?.lyricsPath ?? '';
          final lyric = await _lyrics.fetch(
            title: searchTitle,
            artist: artist.isNotEmpty ? artist : track.artist,
            album: album,
          );
          if (lyric != null && lyric.plain.trim().isNotEmpty) {
            final body = lyric.rawLrc.trim().isNotEmpty
                ? lyric.rawLrc
                : lyric.plain;
            final file = File(
              '${lyricsDir.path}/${stableHash(track.path)}.lrc',
            );
            await file.writeAsString(body, flush: true);
            lyricsPath = file.path;
            lyricCount++;
          }

          pending[track.path] = Enrichment(
            title: title,
            artist: artist,
            album: album,
            coverPath: coverPath,
            lyricsPath: lyricsPath,
            source: _source,
          );
          final key = _albumKey(track);
          if (key.isNotEmpty && coverPath.isNotEmpty) {
            albumCovers[key] = coverPath;
          }
          final folderKey = _folderKey(track.path);
          if (folderKey.isNotEmpty && coverPath.isNotEmpty) {
            folderCovers[folderKey] = coverPath;
          }
        }
      } catch (_) {
        failed++;
      }

      onProgress?.call(
        EnrichmentProgress(
          done: done,
          total: tracks.length,
          matched: matched,
          covers: coverCount,
          lyrics: lyricCount,
          current: track.title,
        ),
      );

      if (pending.length >= 10) {
        await store.putAll(Map<String, Enrichment>.of(pending));
        pending.clear();
      }
      await Future<void>.delayed(_pause);
    }

    await store.putAll(Map<String, Enrichment>.of(pending));
    return EnrichmentReport(
      scanned: done,
      matched: matched,
      covers: coverCount,
      lyrics: lyricCount,
      failed: failed,
    );
  }

  /// Busca hasta 10 resultados y devuelve el que más se parece a la pista
  /// local. Si ninguno pasa el umbral devuelve `null`: mejor dejar el nombre
  /// del archivo que escribir un título de otra canción.
  ///
  /// Se prueban dos consultas: «artista título» y, si la primera no basta,
  /// solo el título. Muchos archivos descargados traen un artista mal escrito
  /// o con el nombre del canal; el título sigue siendo suficiente para
  /// encontrar la canción.
  Future<Map<String, dynamic>?> _search(LibraryTrack track) async {
    final local = _artistTitle(track);
    final cleanTitle = _stripNoise(local.title);
    final cleanArtist = _stripNoise(local.artist);
    final queries = <({String q, bool withArtist})>[];
    void add(String value, {required bool withArtist}) {
      final query = value.trim();
      if (query.isEmpty) return;
      if (queries.any((item) => item.q == query)) return;
      queries.add((q: query, withArtist: withArtist));
    }

    add(
      [local.artist, local.title].where((p) => p.isNotEmpty).join(' '),
      withArtist: true,
    );
    add(
      [cleanArtist, cleanTitle].where((p) => p.isNotEmpty).join(' '),
      withArtist: true,
    );
    // Respaldo sin artista: muchos archivos traen el canal o un nombre mal
    // escrito, y el título limpio sigue bastando para encontrar la canción.
    add(local.title, withArtist: false);
    if (cleanTitle != local.title) add(cleanTitle, withArtist: false);
    if (queries.isEmpty) return null;

    Map<String, dynamic>? best;
    var bestScore = 0.0;
    for (final item in queries) {
      final data = await _searchRaw('/search', item.q);
      final scoreArtist = item.withArtist ? local.artist : '';
      for (final candidate in data) {
        final score = _matchScore(
          localTitle: local.title,
          localArtist: scoreArtist,
          candidateTitle: _text(candidate['title']),
          candidateArtist: _text((candidate['artist'] as Map?)?['name']),
        );
        if (score > bestScore) {
          bestScore = score;
          best = candidate;
        }
      }
      if (bestScore >= _threshold) break;
    }
    if (best == null || bestScore < _threshold) return null;
    return best;
  }

  /// Quita paréntesis, corchetes y coletillas que Deezer no necesita para
  /// encontrar la canción («feat.», «remix», «en vivo», «official video»…).
  static String _stripNoise(String raw) {
    var text = raw;
    text = text.replaceAll(RegExp(r'\([^)]*\)'), ' ');
    text = text.replaceAll(RegExp(r'\[[^\]]*\]'), ' ');
    text = text.replaceAll(
      RegExp(
        r'\s*[-–]\s*(?:official|video|audio|lyric|letra|hd|hq|4k|'
        r'remaster|visualizer|music video).*$',
        caseSensitive: false,
      ),
      ' ',
    );
    text = text.replaceAll(
      RegExp(r'\s+(?:feat\.?|ft\.?)\s+.*$', caseSensitive: false),
      ' ',
    );
    return text.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Respaldo para la portada: busca el disco por artista+álbum y devuelve un
  /// resultado con la forma que espera el bucle principal. El título va vacío
  /// para no pisar el de la pista; solo se usa la portada.
  Future<Map<String, dynamic>?> _albumHit(LibraryTrack track) async {
    final artist = _clean(_stripNoise(track.artist));
    var album = _clean(_stripNoise(track.album));
    // Sin etiqueta de disco, la carpeta suele llevar el nombre del álbum.
    if (album.isEmpty) album = _clean(_albumFromFolder(track.path));
    if (album.isEmpty) return null;

    final queries = <String>[];
    void add(String value) {
      final query = value.trim();
      if (query.isNotEmpty && !queries.contains(query)) queries.add(query);
    }

    add([artist, album].where((p) => p.isNotEmpty).join(' '));
    add(album);

    Map<String, dynamic>? best;
    var bestScore = 0.0;
    for (final query in queries) {
      final data = await _searchRaw('/search/album', query);
      for (final item in data) {
        final score = _matchScore(
          localTitle: album,
          localArtist: artist,
          candidateTitle: _text(item['title']),
          candidateArtist: _text((item['artist'] as Map?)?['name']),
        );
        if (score > bestScore) {
          bestScore = score;
          best = item;
        }
      }
      if (bestScore >= _albumThreshold) break;
    }
    if (best == null || bestScore < _albumThreshold) {
      // Segundo catálogo: iTunes suele tener discos que Deezer no indexa.
      Map<String, dynamic>? itunesBest;
      var itunesScore = 0.0;
      for (final query in queries) {
        final results = await _itunesSearch(query, entity: 'album');
        for (final raw in results) {
          final title = _text(raw['collectionName']);
          final candidateArtist = _text(raw['artistName']);
          final score = _matchScore(
            localTitle: album,
            localArtist: artist,
            candidateTitle: title,
            candidateArtist: candidateArtist,
          );
          if (score > itunesScore) {
            final art = _itunesArtwork(raw);
            itunesScore = score;
            itunesBest = <String, dynamic>{
              'title': title,
              'artist': <String, dynamic>{'name': candidateArtist},
              if (art.isNotEmpty) 'cover_xl': art,
            };
          }
        }
        if (itunesScore >= _albumThreshold) break;
      }
      if (itunesBest == null || itunesScore < _albumThreshold) return null;
      return <String, dynamic>{
        'title': '',
        'artist': itunesBest['artist'],
        'album': itunesBest,
      };
    }
    return <String, dynamic>{
      'title': '',
      'artist': best['artist'],
      'album': best,
    };
  }

  /// Nombre de la carpeta contenedora, si no es una raíz genérica.
  static String _albumFromFolder(String path) {
    final cut = path.lastIndexOf(RegExp(r'[/\\]'));
    if (cut <= 0) return '';
    final parent = path.substring(0, cut);
    final parts = parent.split(RegExp(r'[/\\]'))
      ..removeWhere((part) => part.isEmpty);
    if (parts.isEmpty) return '';
    final name = parts.last;
    const generic = <String>{
      'music',
      'musica',
      'música',
      'download',
      'downloads',
      'descargas',
      'audio',
      'audios',
      'songs',
      'canciones',
      'albums',
      'album',
      'emulated',
      'sdcard',
      'storage',
      '0',
    };
    return generic.contains(name.toLowerCase()) ? '' : name;
  }

  /// Portada del disco: primero los tamaños del resultado y, si no hay,
  /// pregunta por el álbum concreto (Deezer suele devolverla ahí).
  Future<String> _coverUrl(Map? album) async {
    for (final key in const <String>[
      'cover_xl',
      'cover_big',
      'cover_medium',
      'cover_small',
    ]) {
      final url = _text(album?[key]);
      if (url.isNotEmpty) return url;
    }
    final id = album?['id'];
    if (id is! num) return '';
    final full = await _albumById(id);
    if (full == null) return '';
    for (final key in const <String>[
      'cover_xl',
      'cover_big',
      'cover_medium',
      'cover_small',
    ]) {
      final url = _text(full[key]);
      if (url.isNotEmpty) return url;
    }
    return '';
  }

  Future<Map<String, dynamic>?> _albumById(num id) async {
    final uri = Uri.https('api.deezer.com', '/album/$id');
    final res = await _client.get(uri).timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) return null;
    final decoded = jsonDecode(res.body);
    if (decoded is! Map) return null;
    return Map<String, dynamic>.from(decoded);
  }

  Future<List<Map<String, dynamic>>> _searchRaw(
    String path,
    String query,
  ) async {
    final uri = Uri.https('api.deezer.com', path, <String, String>{
      'q': query,
      'limit': '10',
    });
    final res = await _client.get(uri).timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) return const <Map<String, dynamic>>[];
    final decoded = jsonDecode(res.body);
    if (decoded is! Map) return const <Map<String, dynamic>>[];
    final data = decoded['data'];
    if (data is! List || data.isEmpty) return const <Map<String, dynamic>>[];
    return <Map<String, dynamic>>[
      for (final item in data)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
  }

  /// Clave para compartir portada entre pistas del mismo artista y disco.
  /// Solo hay etiquetas fiables cuando artista y álbum vienen del archivo.
  static String _albumKey(LibraryTrack track) {
    final artist = _norm(track.artist);
    final album = _norm(track.album);
    if (artist.isEmpty || album.isEmpty) return '';
    return '$artist|$album';
  }

  /// Clave de carpeta cuando su nombre parece el de un disco (no una raíz
  /// genérica como «Music» o «Download»). Sirve para que todas las pistas de
  /// una carpeta compartan la portada aunque les falten etiquetas.
  static String _folderKey(String path) => _norm(_albumFromFolder(path));

  /// Portada conocida sin red: mismo álbum, misma carpeta o arte local.
  static String _knownCover(
    LibraryTrack track,
    Map<String, String> albumCovers,
    Map<String, String> folderCovers,
    Map<String, String> localArtCache,
  ) {
    final albumKey = _albumKey(track);
    if (albumKey.isNotEmpty) {
      final saved = albumCovers[albumKey];
      if (saved != null && saved.isNotEmpty) return saved;
    }
    final folderKey = _folderKey(track.path);
    if (folderKey.isNotEmpty) {
      final saved = folderCovers[folderKey];
      if (saved != null && saved.isNotEmpty) return saved;
    }
    return _localArtwork(track.path, localArtCache);
  }

  /// Busca `cover.jpg`, `folder.jpg`, `front.jpg`… en la carpeta de la pista.
  /// Es la portada que suele venir con los discos descargados: usarla evita
  /// una petición y acierta más que adivinar por el nombre.
  static String _localArtwork(String path, Map<String, String> cache) {
    final parent = File(path).parent.path;
    final cached = cache[parent];
    if (cached != null) return cached;

    const names = <String>{
      'cover',
      'folder',
      'front',
      'album',
      'artwork',
      'art',
      'portada',
      'caratula',
    };
    const exts = <String>{'.jpg', '.jpeg', '.png', '.webp'};

    var found = '';
    try {
      final files = File(path).parent.listSync().whereType<File>();
      for (final file in files) {
        final name = file.uri.pathSegments.last.toLowerCase();
        final dot = name.lastIndexOf('.');
        if (dot <= 0) continue;
        if (names.contains(name.substring(0, dot)) &&
            exts.contains(name.substring(dot))) {
          found = file.path;
          break;
        }
      }
      // Carpeta con nombre de disco y una sola imagen: casi seguro es la
      // portada aunque no se llame «cover».
      if (found.isEmpty && _albumFromFolder(path).isNotEmpty) {
        final images = files.where((file) {
          final name = file.path.toLowerCase();
          return exts.any(name.endsWith);
        }).toList();
        if (images.length == 1) found = images.first.path;
      }
    } catch (_) {
      // Sin permiso de lectura se sigue con la red.
    }
    cache[parent] = found;
    return found;
  }

  /// Busca la canción en el catálogo de **iTunes** (sin clave) cuando Deezer
  /// no la tiene. Devuelve un resultado con la forma de Deezer para reusar el
  /// mismo código de puntuación y descarga de portada.
  Future<Map<String, dynamic>?> _searchItunes(LibraryTrack track) async {
    final local = _artistTitle(track);
    final cleanTitle = _stripNoise(local.title);
    final cleanArtist = _stripNoise(local.artist);
    final queries = <({String q, bool withArtist})>[];
    void add(String value, {required bool withArtist}) {
      final query = value.trim();
      if (query.isEmpty) return;
      if (queries.any((item) => item.q == query)) return;
      queries.add((q: query, withArtist: withArtist));
    }

    add(
      [local.artist, local.title].where((p) => p.isNotEmpty).join(' '),
      withArtist: true,
    );
    add(
      [cleanArtist, cleanTitle].where((p) => p.isNotEmpty).join(' '),
      withArtist: true,
    );
    add(local.title, withArtist: false);
    if (cleanTitle != local.title) add(cleanTitle, withArtist: false);
    if (queries.isEmpty) return null;

    Map<String, dynamic>? best;
    var bestScore = 0.0;
    for (final item in queries) {
      final results = await _itunesSearch(item.q, entity: 'song');
      final scoreArtist = item.withArtist ? local.artist : '';
      for (final raw in results) {
        final candidateTitle = _text(raw['trackName']);
        final candidateArtist = _text(raw['artistName']);
        final score = _matchScore(
          localTitle: local.title,
          localArtist: scoreArtist,
          candidateTitle: candidateTitle,
          candidateArtist: candidateArtist,
        );
        if (score > bestScore) {
          bestScore = score;
          final art = _itunesArtwork(raw);
          best = <String, dynamic>{
            'title': candidateTitle,
            'artist': <String, dynamic>{'name': candidateArtist},
            'album': <String, dynamic>{
              'title': _text(raw['collectionName']),
              if (art.isNotEmpty) 'cover_xl': art,
            },
          };
        }
      }
      if (bestScore >= _threshold) break;
    }
    if (best == null || bestScore < _threshold) return null;
    return best;
  }

  Future<List<Map<String, dynamic>>> _itunesSearch(
    String term, {
    required String entity,
  }) async {
    try {
      final uri = Uri.https('itunes.apple.com', '/search', <String, String>{
        'term': term,
        'entity': entity,
        'limit': '10',
      });
      final res = await _client.get(uri).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return const <Map<String, dynamic>>[];
      final decoded = jsonDecode(res.body);
      if (decoded is! Map) return const <Map<String, dynamic>>[];
      final results = decoded['results'];
      if (results is! List) return const <Map<String, dynamic>>[];
      return <Map<String, dynamic>>[
        for (final item in results)
          if (item is Map) Map<String, dynamic>.from(item),
      ];
    } catch (_) {
      return const <Map<String, dynamic>>[];
    }
  }

  /// iTunes guarda el arte en 100×100; cambiar el sufijo lo pide en 600×600.
  static String _itunesArtwork(Map raw) {
    final url = _text(raw['artworkUrl100']);
    if (url.isEmpty) return '';
    return url
        .replaceAll('100x100bb', '600x600bb')
        .replaceAll('100x100-75', '600x600-75');
  }

  Future<String?> _downloadCover(
    String url,
    String trackPath,
    Directory directory,
  ) async {
    final res = await _client
        .get(Uri.parse(url))
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200 || res.bodyBytes.isEmpty) return null;
    final ext = _imageExtension(res.headers['content-type']);
    // Nombre ligado al contenido: si una pista cambia de portada, el archivo
    // nuevo tiene otra ruta y Flutter no reutiliza la imagen cacheada vieja.
    final tag =
        '${res.bodyBytes.length.toRadixString(16)}'
        '${_fnv1a(res.bodyBytes).toRadixString(16)}';
    final file = File('${directory.path}/${stableHash(trackPath)}-$tag$ext');
    await file.writeAsBytes(res.bodyBytes, flush: true);
    return file.path;
  }

  static int _fnv1a(List<int> bytes) {
    var hash = 0x811c9dc5;
    for (final byte in bytes) {
      hash ^= byte & 0xff;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash;
  }

  /// Separa artista y título de una pista.
  ///
  /// Con etiquetas son campos distintos. Sin etiquetas el título es el nombre
  /// del archivo, así que se prueba a partirlo por « - » («Artista - Título»),
  /// que es como suele venir la música descargada.
  static ({String artist, String title}) _artistTitle(LibraryTrack track) {
    final taggedArtist = _clean(track.artist);
    final taggedTitle = _clean(track.title);
    if (taggedArtist.isNotEmpty) {
      return (artist: taggedArtist, title: taggedTitle);
    }
    final dash = taggedTitle.indexOf(' - ');
    if (dash > 0) {
      final left = taggedTitle.substring(0, dash).trim();
      final right = taggedTitle.substring(dash + 3).trim();
      if (left.isNotEmpty && right.isNotEmpty) {
        return (artist: left, title: right);
      }
    }
    return (artist: '', title: taggedTitle);
  }

  /// Puntuación combinada título+artista. El título manda; un artista muy
  /// distinto solo pasa si el título es casi idéntico.
  static double _matchScore({
    required String localTitle,
    required String localArtist,
    required String candidateTitle,
    required String candidateArtist,
  }) {
    final lt = _norm(_stripNoise(localTitle));
    final ct = _norm(_stripNoise(candidateTitle));
    if (lt.isEmpty || ct.isEmpty) return 0;
    final titleScore = _textScore(lt, ct);
    final la = _norm(_stripNoise(localArtist));
    final ca = _norm(_stripNoise(candidateArtist));
    if (la.isEmpty || ca.isEmpty) return titleScore;
    final artistScore = _textScore(la, ca);
    final score = 0.72 * titleScore + 0.28 * artistScore;
    if (artistScore < 0.3) return math.min(score, titleScore * 0.6);
    return score;
  }

  /// Mezcla de similitud de edición y solapamiento de palabras. El
  /// solapamiento usa el conjunto más corto, para que «Song» puntúe alto
  /// contra «Song (feat. X)».
  static double _textScore(String a, String b) {
    final ratio = _ratio(a, b);
    final ta = a.split(' ').where((w) => w.isNotEmpty).toSet();
    final tb = b.split(' ').where((w) => w.isNotEmpty).toSet();
    var token = 0.0;
    if (ta.isNotEmpty && tb.isNotEmpty) {
      final shared = ta.intersection(tb).length;
      token = shared / math.min(ta.length, tb.length);
    }
    return 0.5 * ratio + 0.5 * token;
  }

  static double _ratio(String a, String b) {
    if (a == b) return 1;
    if (a.isEmpty || b.isEmpty) return 0;
    final distance = _editDistance(a, b);
    return 1 - distance / math.max(a.length, b.length);
  }

  static int _editDistance(String a, String b) {
    var previous = List<int>.generate(b.length + 1, (i) => i);
    var current = List<int>.filled(b.length + 1, 0);
    for (var i = 1; i <= a.length; i++) {
      current[0] = i;
      for (var j = 1; j <= b.length; j++) {
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        final insert = current[j - 1] + 1;
        final remove = previous[j] + 1;
        final replace = previous[j - 1] + cost;
        current[j] = math.min(math.min(insert, remove), replace);
      }
      final swap = previous;
      previous = current;
      current = swap;
    }
    return previous[b.length];
  }

  /// Minúsculas, sin tildes y sin puntuación, para comparar sin falsos
  /// negativos por mayúsculas o comas.
  static String _norm(String raw) {
    final lower = raw.toLowerCase();
    final buffer = StringBuffer();
    for (final rune in lower.runes) {
      final ch = String.fromCharCode(rune);
      buffer.write(_foldAccents[ch] ?? ch);
    }
    return buffer.toString().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
  }

  static const Map<String, String> _foldAccents = <String, String>{
    'á': 'a',
    'é': 'e',
    'í': 'i',
    'ó': 'o',
    'ú': 'u',
    'ü': 'u',
    'ñ': 'n',
    'à': 'a',
    'è': 'e',
    'ì': 'i',
    'ò': 'o',
    'ù': 'u',
    'â': 'a',
    'ê': 'e',
    'î': 'i',
    'ô': 'o',
    'û': 'u',
    'ç': 'c',
    'ä': 'a',
    'ë': 'e',
    'ï': 'i',
    'ö': 'o',
    'ã': 'a',
    'õ': 'o',
  };

  /// Limpia nombres de archivo: número de pista, guiones bajos, sufijos de
  /// calidad y corchetes. Reusa la misma limpieza que la biblioteca.
  static String _clean(String raw) => cleanTrackName(raw);

  static String _text(Object? value) => value is String ? value.trim() : '';

  static String _imageExtension(String? contentType) {
    final type = (contentType ?? '').toLowerCase();
    if (type.contains('png')) return '.png';
    if (type.contains('webp')) return '.webp';
    return '.jpg';
  }
}
