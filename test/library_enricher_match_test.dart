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

  test('si falla la consulta con artista, prueba solo el título', () async {
    final store = EnrichmentStore.memory();
    final track = LibraryTrack.fromPath(
      '/m/Canal Equivocado - Canción Real.mp3',
    );
    final client = MockClient((request) async {
      final query = request.url.queryParameters['q'] ?? '';
      final data = query == 'Canción Real'
          ? <Map<String, dynamic>>[_candidate('Canción Real', 'Artista')]
          : <Map<String, dynamic>>[_candidate('Otra Cosa', 'Nadie')];
      return http.Response(
        jsonEncode(<String, dynamic>{'data': data}),
        200,
        headers: <String, String>{'content-type': 'application/json'},
      );
    });

    final report = await _run(client, <LibraryTrack>[track], store, directory);

    expect(report.matched, 1);
    final saved = store.forPath(track.path);
    expect(saved!.title, 'Canción Real');
    expect(saved.artist, 'Artista');
  });

  test('sin emparejar la pista, usa la portada del álbum', () async {
    final store = EnrichmentStore.memory();
    const track = LibraryTrack(
      path: '/m/tema_raro.mp3',
      title: 'Tema Raro',
      extension: 'mp3',
      artist: 'Artista',
      album: 'Disco',
      hasTags: true,
    );
    final client = MockClient((request) async {
      if (request.url.host == 'cdn.example') {
        return http.Response.bytes(
          <int>[1, 2, 3, 4],
          200,
          headers: <String, String>{'content-type': 'image/jpeg'},
        );
      }
      final isAlbum = request.url.path == '/search/album';
      final data = isAlbum
          ? <Map<String, dynamic>>[
              <String, dynamic>{
                'title': 'Disco',
                'artist': <String, dynamic>{'name': 'Artista'},
                'cover_xl': 'https://cdn.example/cover.jpg',
              },
            ]
          : <Map<String, dynamic>>[];
      return http.Response(
        jsonEncode(<String, dynamic>{'data': data}),
        200,
        headers: <String, String>{'content-type': 'application/json'},
      );
    });

    final report = await _run(client, <LibraryTrack>[track], store, directory);

    expect(report.matched, 1);
    expect(report.covers, 1);
    final saved = store.forPath(track.path);
    expect(saved!.title, 'Tema Raro');
    expect(saved.coverPath, isNotEmpty);
    expect(File(saved.coverPath).existsSync(), isTrue);
  });

  test('si Deezer no la tiene, usa iTunes para la portada', () async {
    final store = EnrichmentStore.memory();
    const track = LibraryTrack(
      path: '/m/Artista - Canción.mp3',
      title: 'Artista - Canción',
      extension: 'mp3',
    );
    final client = MockClient((request) async {
      if (request.url.host == 'itunes.apple.com') {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'results': <Map<String, dynamic>>[
              <String, dynamic>{
                'trackName': 'Canción',
                'artistName': 'Artista',
                'collectionName': 'Disco',
                'artworkUrl100': 'https://cdn.example/100x100bb.jpg',
              },
            ],
          }),
          200,
          headers: <String, String>{'content-type': 'application/json'},
        );
      }
      if (request.url.host == 'cdn.example') {
        return http.Response.bytes(
          <int>[1, 2, 3, 4],
          200,
          headers: <String, String>{'content-type': 'image/jpeg'},
        );
      }
      return http.Response(
        jsonEncode(<String, dynamic>{'data': <Map<String, dynamic>>[]}),
        200,
        headers: <String, String>{'content-type': 'application/json'},
      );
    });

    final report = await _run(client, <LibraryTrack>[track], store, directory);

    expect(report.matched, 1);
    expect(report.covers, 1);
    final saved = store.forPath(track.path);
    expect(saved!.coverPath, isNotEmpty);
    expect(File(saved.coverPath).existsSync(), isTrue);
  });

  test('usa el cover.jpg de la carpeta sin salir a la red', () async {
    final store = EnrichmentStore.memory();
    final folder = Directory('${directory.path}/Disco')..createSync();
    File('${folder.path}/cover.jpg').writeAsBytesSync(<int>[9, 8, 7]);
    final track = LibraryTrack.fromPath('${folder.path}/Artista - Tema.mp3');
    final client = MockClient(
      (request) async => http.Response(
        jsonEncode(<String, dynamic>{'data': <Map<String, dynamic>>[]}),
        200,
        headers: <String, String>{'content-type': 'application/json'},
      ),
    );

    final report = await _run(client, <LibraryTrack>[track], store, directory);

    expect(report.matched, 1);
    expect(report.covers, 1);
    expect(store.forPath(track.path)!.coverPath, '${folder.path}/cover.jpg');
  });

  test('no comparte portada entre artistas de una carpeta plana', () async {
    final store = EnrichmentStore.memory();
    const trackA = LibraryTrack(
      path: '/m/Desde_Telefono/Artista Uno - Canción Uno.mp3',
      title: 'Artista Uno - Canción Uno',
      extension: 'mp3',
    );
    const trackB = LibraryTrack(
      path: '/m/Desde_Telefono/Artista Dos - Canción Dos.mp3',
      title: 'Artista Dos - Canción Dos',
      extension: 'mp3',
    );
    final client = MockClient((request) async {
      if (request.url.host == 'cdn.example') {
        final bytes = request.url.path.contains('uno')
            ? <int>[1, 2, 3]
            : <int>[4, 5, 6];
        return http.Response.bytes(
          bytes,
          200,
          headers: <String, String>{'content-type': 'image/jpeg'},
        );
      }
      final data = <Map<String, dynamic>>[
        <String, dynamic>{
          'title': 'Canción Uno',
          'artist': <String, dynamic>{'name': 'Artista Uno'},
          'album': <String, dynamic>{
            'title': 'Disco Uno',
            'cover_xl': 'https://cdn.example/uno.jpg',
          },
        },
        <String, dynamic>{
          'title': 'Canción Dos',
          'artist': <String, dynamic>{'name': 'Artista Dos'},
          'album': <String, dynamic>{
            'title': 'Disco Dos',
            'cover_xl': 'https://cdn.example/dos.jpg',
          },
        },
      ];
      return http.Response(
        jsonEncode(<String, dynamic>{'data': data}),
        200,
        headers: <String, String>{'content-type': 'application/json'},
      );
    });

    final report = await _run(
      client,
      <LibraryTrack>[trackA, trackB],
      store,
      directory,
    );

    expect(report.covers, 2);
    final coverA = store.forPath(trackA.path)!.coverPath;
    final coverB = store.forPath(trackB.path)!.coverPath;
    expect(coverA, isNotEmpty);
    expect(coverB, isNotEmpty);
    expect(coverA, isNot(coverB));
  });
}
