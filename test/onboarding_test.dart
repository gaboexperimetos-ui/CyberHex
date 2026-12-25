import 'dart:io';

import 'package:cyberhex/core/audio_downloader.dart';
import 'package:cyberhex/core/onboarding_store.dart';
import 'package:cyberhex/core/player_controller.dart';
import 'package:cyberhex/theme.dart';
import 'package:cyberhex/ui/onboarding_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_player.dart';

Widget _app(Widget child) =>
    MaterialApp(theme: buildCyberHexTheme(), home: child);

/// Descargador falso: sin red, devuelve un ítem con una sola canción.
class _FakeDownloader extends AudioDownloader {
  _FakeDownloader() : super(directory: Directory.systemTemp.path);

  @override
  Future<List<ArchiveItem>> search(
    String query, {
    int rows = 12,
    bool byDownloads = false,
  }) async {
    return const <ArchiveItem>[
      ArchiveItem(
        identifier: 'item1',
        title: 'Sesión de prueba',
        creator: 'Alguien',
      ),
    ];
  }

  @override
  Future<List<AudioCandidate>> files(String identifier) async {
    return const <AudioCandidate>[
      AudioCandidate(
        url: 'https://example.org/03%20-%20Blue_Moon.mp3',
        name: '03 - Blue_Moon.mp3',
        format: 'VBR MP3',
        size: 2048,
      ),
    ];
  }

  @override
  Future<File?> download(
    AudioCandidate candidate, {
    void Function(DownloadProgress progress)? onProgress,
    String? directory,
    String? fileName,
    bool overwrite = false,
  }) async {
    onProgress?.call(const DownloadProgress(received: 2048, total: 2048));
    return File('${Directory.systemTemp.path}/Blue Moon.mp3');
  }
}

void main() {
  test('OnboardingStore guarda, carga y reinicia', () async {
    final store = OnboardingStore.memory();
    expect(await store.load(), isFalse);

    await store.save(genres: <String>['Jazz', 'Blues']);
    expect(store.done, isTrue);
    expect(store.genres, <String>['Jazz', 'Blues']);

    expect(await store.load(), isTrue);
    expect(store.genres, <String>['Jazz', 'Blues']);

    await store.reset();
    expect(store.done, isFalse);
    expect(await store.load(), isFalse);
  });

  testWidgets('elige gustos, confirma diez y descarga', (tester) async {
    final controller = PlayerController(FakePlayer());
    addTearDown(controller.dispose);
    var done = false;

    await tester.pumpWidget(
      _app(
        OnboardingPage(
          controller: controller,
          onDone: () => done = true,
          store: OnboardingStore.memory(),
          downloader: _FakeDownloader(),
          downloadDirectory: Directory.systemTemp.path,
        ),
      ),
    );
    await tester.pump();

    expect(find.text('¿Qué música te gusta?'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilterChip, 'Jazz'));
    await tester.pump();
    await tester.tap(find.text('Buscar mis canciones'));
    await tester.pumpAndSettle();

    expect(find.text('Tu canción'), findsOneWidget);
    expect(find.text('Blue Moon'), findsOneWidget);

    await tester.tap(find.textContaining('Descargar'));
    await tester.pumpAndSettle();

    expect(find.text('Todo listo'), findsOneWidget);
    await tester.tap(find.text('Entrar a CyberHex'));
    await tester.pump();
    expect(done, isTrue);
  });
}
