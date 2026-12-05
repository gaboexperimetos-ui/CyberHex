import 'dart:io';

import 'package:cyberhex/core/library_cache_store.dart';
import 'package:cyberhex/core/player_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('cyberhex_cache_');
  });

  tearDown(() {
    try {
      directory.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('guarda y recupera la carpeta y sus pistas', () async {
    final file = File('${directory.path}/library_cache.json');
    final tracks = <LibraryTrack>[
      const LibraryTrack(
        path: '/m/Rock/Uno.flac',
        title: 'Uno',
        extension: 'flac',
        artist: 'Banda',
        album: 'Álbum',
        hasTags: true,
        modifiedMs: 1234,
        coverPath: '/data/covers/abc.img',
      ),
      LibraryTrack.fromPath('/m/suelta.mp3'),
    ];

    final first = LibraryCacheStore(file: file);
    await first.save('/m', tracks);
    expect(first.scannedAtMs, greaterThan(0));

    final second = LibraryCacheStore(file: file);
    await second.load();
    expect(second.root, '/m');
    expect(second.scannedAtMs, first.scannedAtMs);
    expect(second.tracks.length, 2);
    expect(second.tracks.first.title, 'Uno');
    expect(second.tracks.first.artist, 'Banda');
    expect(second.tracks.first.hasTags, isTrue);
    expect(second.tracks.first.modifiedMs, 1234);
    expect(second.tracks.first.coverPath, '/data/covers/abc.img');
    expect(second.tracks.last.path, '/m/suelta.mp3');
  });

  test('un archivo roto no impide arrancar', () async {
    final file = File('${directory.path}/library_cache.json');
    await file.writeAsString('{roto');

    final store = LibraryCacheStore(file: file);
    await store.load();
    expect(store.root, isEmpty);
    expect(store.tracks, isEmpty);
  });
}
