import 'dart:convert';
import 'dart:io';

import 'package:cyberhex/core/library_view_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('cyberhex_view_');
  });

  tearDown(() {
    try {
      directory.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('guarda y recupera el orden y el filtro de pistas cortas', () async {
    final file = File('${directory.path}/library_view.json');

    final first = LibraryViewStore(file: file);
    await first.load();
    expect(first.sort, 0);
    expect(first.hideShort, isFalse);

    await first.save(sort: 4, hideShort: true);

    final second = LibraryViewStore(file: file);
    await second.load();
    expect(second.sort, 4);
    expect(second.hideShort, isTrue);
  });

  test('un archivo roto no impide arrancar', () async {
    final file = File('${directory.path}/library_view.json');
    await file.writeAsString('{roto');

    final store = LibraryViewStore(file: file);
    await store.load();
    expect(store.sort, 0);
    expect(store.hideShort, isFalse);
  });

  test('acepta el formato anterior sin claves nuevas', () async {
    final file = File('${directory.path}/library_view.json');
    await file.writeAsString(jsonEncode(<String, Object>{'sort': 4}));

    final store = LibraryViewStore(file: file);
    await store.load();
    expect(store.sort, 4);
    expect(store.hideShort, isFalse);
  });
}
