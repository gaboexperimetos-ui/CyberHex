import 'dart:io';

import 'package:cyberhex/core/local_cache.dart';
import 'package:cyberhex/core/services/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

void main() {
  group('StreamingServer JSON', () {
    test('ida y vuelta conserva los campos', () {
      const server = StreamingServer(
        id: 's1',
        name: 'Casa',
        kind: StreamingKind.jellyfin,
        baseUrl: 'https://jelly.example',
        username: 'gabo',
        password: 'secreto',
        token: 'abc',
      );
      final again = StreamingServer.fromJson(server.toJson());
      expect(again, isNotNull);
      expect(again!.id, 's1');
      expect(again.kind, StreamingKind.jellyfin);
      expect(again.baseUrl, 'https://jelly.example');
      expect(again.username, 'gabo');
      expect(again.token, 'abc');
      expect(again.trimmedBase, 'https://jelly.example');
    });

    test('sin URL se descarta', () {
      expect(StreamingServer.fromJson({'id': 'x'}), isNull);
    });
  });

  group('Subsonic', () {
    test('parsea search3 y descarta pistas sin id o título', () {
      const body = '''
{"subsonic-response":{"status":"ok","version":"1.16.1",
"searchResult3":{"song":[
 {"id":"42","title":"Cancion","artist":"Artista","album":"Album","duration":215},
 {"id":"","title":"Sin id","artist":"X"},
 {"id":"7","title":""}
]}}}
''';
      final tracks = StreamingClient.parseSubsonicSearch(body);
      expect(tracks.length, 1);
      expect(tracks.first.id, '42');
      expect(tracks.first.title, 'Cancion');
      expect(tracks.first.artist, 'Artista');
      expect(tracks.first.durationSeconds, 215);
    });

    test('construye la URL de streaming con el id', () async {
      const server = StreamingServer(
        id: 's',
        name: 'Navi',
        kind: StreamingKind.subsonic,
        baseUrl: 'https://navi.example/',
        username: 'gabo',
        password: 'pw',
      );
      final client = StreamingClient(server);
      final uri = await client.streamUri(
        const StreamingTrack(id: '9', title: 'Tema'),
      );
      expect(uri.path, '/rest/stream.view');
      expect(uri.queryParameters['id'], '9');
      expect(uri.queryParameters['u'], 'gabo');
      expect(uri.queryParameters['c'], 'CyberHex');
      client.close();
    });
  });

  group('Jellyfin', () {
    test('lee el token y las pistas con duración en ticks', () {
      expect(
        StreamingClient.parseJellyfinToken('{"AccessToken":"tok-123"}'),
        'tok-123',
      );
      const body = '''
{"Items":[
 {"Id":"a1","Name":"Uno","Album":"LP","Artists":["Ana"],"RunTimeTicks":1800000000},
 {"Id":"","Name":"Sin id"},
 {"Id":"a2","Name":"Dos","AlbumArtist":"Beto","RunTimeTicks":0}
]}
''';
      final tracks = StreamingClient.parseJellyfinItems(body);
      expect(tracks.length, 2);
      expect(tracks.first.artist, 'Ana');
      expect(tracks.first.durationSeconds, 180);
      expect(tracks.last.artist, 'Beto');
    });

    test('con token fijo arma la URL universal', () async {
      const server = StreamingServer(
        id: 's',
        name: 'Jelly',
        kind: StreamingKind.jellyfin,
        baseUrl: 'https://jelly.example',
        token: 'tok-9',
      );
      final client = StreamingClient(server);
      final uri = await client.streamUri(
        const StreamingTrack(id: 'abc', title: 'Tema'),
      );
      expect(uri.path, '/Audio/abc/universal');
      expect(uri.queryParameters['api_key'], 'tok-9');
      client.close();
    });
  });

  group('Plex', () {
    test('parsea pistas y decodifica entidades XML', () {
      const xml = '''
<MediaContainer>
<Track ratingKey="100" title="Rock &amp; Roll" grandparentTitle="Banda"
 parentTitle="Disco" duration="213000"/>
<Track title="Sin clave"/>
</MediaContainer>
''';
      final tracks = StreamingClient.parsePlexTracks(xml);
      expect(tracks.length, 1);
      expect(tracks.first.id, '100');
      expect(tracks.first.title, 'Rock & Roll');
      expect(tracks.first.artist, 'Banda');
      expect(tracks.first.album, 'Disco');
      expect(tracks.first.durationSeconds, 213);
    });

    test('extrae la clave del Part', () {
      const xml =
          '<Track><Media><Part id="1" key="/library/parts/5/file.flac" '
          'container="flac"/></Media></Track>';
      expect(StreamingClient.parsePlexPart(xml), '/library/parts/5/file.flac');
      expect(StreamingClient.parsePlexPart('<Track/>'), isNull);
    });
  });

  group('StreamingStore', () {
    test('añade y quita servidores en memoria', () async {
      final store = StreamingStore.memory();
      await store.load();
      final server = await store.add(
        name: 'Casa',
        kind: StreamingKind.subsonic,
        baseUrl: 'https://navi.example',
        username: 'gabo',
        password: 'pw',
      );
      expect(store.servers.length, 1);
      expect(store.servers.first.name, 'Casa');
      await store.remove(server.id);
      expect(store.servers, isEmpty);
      store.dispose();
    });
  });

  group('Descarga', () {
    test('reutiliza la caché sin tocar la red', () async {
      const server = StreamingServer(
        id: 's1',
        name: 'Casa',
        kind: StreamingKind.subsonic,
        baseUrl: 'https://navi.example',
        username: 'u',
        password: 'p',
      );
      const track = StreamingTrack(id: '77', title: 'Tema');
      final dir = await Directory.systemTemp.createTemp('cybhex-stream-');
      addTearDown(() => dir.delete(recursive: true));

      final hash = stableHash('s1|77');
      final cached = File('${dir.path}/stream-$hash.m4a')
        ..writeAsBytesSync(<int>[1, 2, 3, 4, 5]);

      // El cliente falla si se usa: la caché debe evitar toda petición.
      final client = StreamingClient(server, client: _NoNetworkClient());
      final got = await client.download(track, directory: dir);
      expect(got.path, cached.path);
      client.close();
    });
  });
}

/// Cliente HTTP que revienta si alguien intenta salir a la red.
class _NoNetworkClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    throw StateError('no debería usar la red');
  }
}
