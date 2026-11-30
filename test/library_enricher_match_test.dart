import 'dart:convert';
import 'dart:io';

import 'package:cyberhex/core/enrichment_store.dart';
import 'package:cyberhex/core/player_api.dart';
import 'package:cyberhex/core/services/library_enricher.dart';
import 'package:cyberhex/core/services/lyrics_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Letra nula: estas pruebas solo miran el emparejado de metadatos, no la red.
class _NoLyrics extends LyricsService {
  @override
  Future<LyricsResult?> fetch({
    required String title,
    required String artist,
    String album = '',
    double durationSeconds = 0,
    bool useAiFallback = false,
  }) async => null;
}

http.Client _deezer(List<Map<String, dynamic>> data) {
  return MockClient((request) async {
    if (request.url.host == 'api.deezer.com') {
      return http.Response(
        jsonEncode(<String, dynamic>{'data': data}),
        200,
        headers: <String, String>{'content-type': 'application/json'},
      );
    }
    return http.Response('', 404);
  });
}

Map<String, dynamic> _candidate(String title, String artist) =>
    <String, dynamic>{
      'title': title,
      'artist': <String, dynamic>{'name': artist},
      'album': <String, dynamic>{'title': 'Album'},
    };

Future<EnrichmentReport> _run(
  http.Client client,
  List<LibraryTrack> tracks,
  EnrichmentStore store,
  Directory directory,
) {
  return LibraryEnricher(
    client: client,
    store: store,
    lyrics: _NoLyrics(),
    directory: directory.path,
  ).run(tracks);
}

void main() {
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('cyberhex_enrich_');
  });

  tearDown(() {
    try {
      directory.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('elige el resultado correcto, no el primero', () async {
    final store = EnrichmentStore.memory();
    final track = LibraryTrack.fromPath('/m/Artista - Canción Real.mp3');
    final client = _deezer(<Map<String, dynamic>>[
      _candidate('Otra Canción', 'Nadie'),
      _candidate('Canción Real', 'Artista'),
      _candidate('Canción Real (Live)', 'Artista'),
    ]);

    final report = await _run(client, <LibraryTrack>[track], store, directory);

    expect(report.matched, 1);
    final saved = store.forPath(track.path);
    expect(saved, isNotNull);
    expect(saved!.title, 'Canción Real');
    expect(saved.artist, 'Artista');
  });

  test('sin coincidencia buena no escribe un título ajeno', () async {
    final store = EnrichmentStore.memory();
    final track = LibraryTrack.fromPath('/m/Artista - Canción Real.mp3');
    final client = _deezer(<Map<String, dynamic>>[
      _candidate('Bohemian Rhapsody', 'Queen'),
      _candidate('Noche de Paz', 'Un Coro'),
    ]);

    final report = await _run(client, <LibraryTrack>[track], store, directory);

    expect(report.matched, 0);
    expect(store.forPath(track.path), isNull);
  });

  test(
    'con etiquetas propias no se pisa el título aunque la API coincida',
    () async {
      final store = EnrichmentStore.memory();
      const track = LibraryTrack(
        path: '/m/x.mp3',
        title: 'Título Correcto',
        extension: 'mp3',
        artist: 'Artista Correcto',
        album: 'Álbum Correcto',
        hasTags: true,
      );
      final client = _deezer(<Map<String, dynamic>>[
        _candidate('Título Correcto (Remastered 2011)', 'Artista Correcto'),
      ]);

      final report = await _run(
        client,
        <LibraryTrack>[track],
        store,
        directory,
      );

      expect(report.matched, 1);
      final saved = store.forPath(track.path);
      expect(saved!.title, 'Título Correcto');
      expect(saved.artist, 'Artista Correcto');
      expect(saved.album, 'Álbum Correcto');
    },
  );
}
