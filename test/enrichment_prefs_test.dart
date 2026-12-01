import 'dart:convert';
import 'dart:io';

import 'package:cyberhex/core/enrichment_prefs.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('cyberhex_prefs_');
  });

  tearDown(() {
    try {
      directory.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('una instalación nueva debe preguntar', () async {
    final prefs = EnrichmentPrefs(
      file: File('${directory.path}/enrichment_prefs.json'),
    );
    await prefs.ensureLoaded();
    expect(prefs.shouldAsk, isTrue);
  });

  test('una marca vieja sin versión vuelve a preguntar una vez', () async {
    final file = File('${directory.path}/enrichment_prefs.json');
    await file.writeAsString(jsonEncode(<String, Object>{'asked': true}));

    final prefs = EnrichmentPrefs(file: file);
    await prefs.ensureLoaded();
    expect(prefs.asked, isTrue);
    expect(prefs.shouldAsk, isTrue);

    await prefs.markAsked();

    final again = EnrichmentPrefs(file: file);
    await again.ensureLoaded();
    expect(again.shouldAsk, isFalse);
  });
}
