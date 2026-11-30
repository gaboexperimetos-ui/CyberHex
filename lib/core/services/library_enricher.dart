import 'dart:convert';
import 'dart:io';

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

    for (final track in tracks) {
      if (cancelled?.call() ?? false) break;
      done++;

      final existing = store.forPath(track.path);
      if (existing != null &&
          existing.coverPath.isNotEmpty &&
          File(existing.coverPath).existsSync() &&
          (existing.lyricsPath.isEmpty || File(existing.lyricsPath).existsSync())) {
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
        final hit = await _search(track);
        if (hit == null) {
          failed++;
        } else {
          matched++;
          final title = _text(hit['title']);
          final artist = _text((hit['artist'] as Map?)?['name']);
          final albumMap = hit['album'] as Map?;
          final album = _text(albumMap?['title']);
          final coverUrl = _text(albumMap?['cover_xl']).isNotEmpty
              ? _text(albumMap?['cover_xl'])
              : _text(albumMap?['cover_big']);

          var coverPath = existing?.coverPath ?? '';
          if (coverUrl.isNotEmpty) {
            final saved = await _downloadCover(coverUrl, track.path, coversDir);
            if (saved != null) {
              coverPath = saved;
              coverCount++;
            }
          }

          var lyricsPath = existing?.lyricsPath ?? '';
          final lyric = await _lyrics.fetch(
            title: title.isNotEmpty ? title : track.title,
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
            source: 'deezer+lrclib',
          );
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

  Future<Map<String, dynamic>?> _search(LibraryTrack track) async {
    final query = _queryFor(track);
    if (query.isEmpty) return null;
    final uri = Uri.https('api.deezer.com', '/search', <String, String>{
      'q': query,
      'limit': '1',
    });
    final res = await _client.get(uri).timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) return null;
    final decoded = jsonDecode(res.body);
    if (decoded is! Map) return null;
    final data = decoded['data'];
    if (data is! List || data.isEmpty) return null;
    final first = data.first;
    return first is Map ? Map<String, dynamic>.from(first) : null;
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
    final file = File('${directory.path}/${stableHash(trackPath)}$ext');
    await file.writeAsBytes(res.bodyBytes, flush: true);
    return file.path;
  }

  static String _queryFor(LibraryTrack track) {
    final title = _clean(track.title);
    if (title.isEmpty) return '';
    final artist = _clean(track.artist);
    return artist.isEmpty ? title : '$artist $title';
  }

  /// Limpia nombres de archivo: guiones bajos, «(Official Video)», corchetes…
  static String _clean(String raw) {
    var text = raw.replaceAll(RegExp(r'[_]+'), ' ');
    text = text.replaceAll(
      RegExp(
        r'\((?:official|video|audio|lyrics?|letra|hd|4k|remaster(?:ed)?)[^)]*\)',
        caseSensitive: false,
      ),
      ' ',
    );
    text = text.replaceAll(RegExp(r'\[[^\]]*\]'), ' ');
    return text.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _text(Object? value) => value is String ? value.trim() : '';

  static String _imageExtension(String? contentType) {
    final type = (contentType ?? '').toLowerCase();
    if (type.contains('png')) return '.png';
    if (type.contains('webp')) return '.webp';
    return '.jpg';
  }
}
