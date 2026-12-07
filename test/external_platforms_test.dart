import 'package:cyberhex/core/services/external_platforms.dart';
import 'package:cyberhex/theme.dart';
import 'package:cyberhex/ui/platforms_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('externalSearchUri', () {
    test('cada plataforma tiene nombre propio y URL distinta', () {
      expect(ExternalPlatform.values.length, greaterThanOrEqualTo(12));
      final labels = ExternalPlatform.values.map((p) => p.label).toSet();
      final templates = ExternalPlatform.values
          .map((p) => p.searchTemplate)
          .toSet();
      expect(labels.length, ExternalPlatform.values.length);
      expect(templates.length, ExternalPlatform.values.length);
    });

    test('Spotify codifica la consulta en la ruta', () {
      final uri = externalSearchUri(ExternalPlatform.spotify, 'daft punk');
      expect(uri.host, 'open.spotify.com');
      expect(uri.path, '/search/daft%20punk');
    });

    test('YouTube Music usa el parámetro q', () {
      final uri = externalSearchUri(
        ExternalPlatform.youtubeMusic,
        'instant crush',
      );
      expect(uri.host, 'music.youtube.com');
      expect(uri.queryParameters['q'], 'instant crush');
    });

    test('Apple Music usa el parámetro term', () {
      final uri = externalSearchUri(ExternalPlatform.appleMusic, 'rosalía');
      expect(uri.queryParameters['term'], 'rosalía');
    });

    test('tildes y símbolos no rompen el enlace', () {
      final uri = externalSearchUri(ExternalPlatform.deezer, 'ñandú & café');
      expect(uri.toString(), contains('search/'));
      expect(uri.toString(), isNot(contains(' ')));
      expect(uri.pathSegments.last, 'ñandú & café');
    });

    test('consulta vacía sigue siendo una URL válida', () {
      for (final platform in ExternalPlatform.values) {
        final uri = externalSearchUri(platform, '  ');
        expect(uri.hasScheme, isTrue, reason: platform.label);
        expect(uri.host, isNotEmpty, reason: platform.label);
      }
    });
  });

  group('openExternalUrl', () {
    test('delega en el abridor inyectado y devuelve su resultado', () async {
      Uri? seen;
      final opened = await openExternalUrl(
        Uri.parse('https://example.test/x'),
        opener: (uri) async {
          seen = uri;
          return true;
        },
      );
      expect(opened, isTrue);
      expect(seen.toString(), 'https://example.test/x');
    });

    test('propaga el fallo sin lanzar', () async {
      final opened = await openExternalUrl(
        Uri.parse('https://example.test/y'),
        opener: (_) async => false,
      );
      expect(opened, isFalse);
    });
  });

  group('PlatformsPage', () {
    testWidgets('lista las plataformas y abre la búsqueda al tocar', (
      tester,
    ) async {
      final opened = <Uri>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: buildCyberHexTheme(),
          home: PlatformsPage(
            initialQuery: 'daft punk',
            opener: (uri) async {
              opened.add(uri);
              return true;
            },
          ),
        ),
      );
      expect(find.text('Spotify'), findsOneWidget);
      expect(find.text('YouTube Music'), findsOneWidget);
      expect(find.text('Buscar «daft punk» en Spotify'), findsOneWidget);
      await tester.tap(find.text('Spotify'));
      await tester.pumpAndSettle();
      expect(opened, hasLength(1));
      expect(opened.single.host, 'open.spotify.com');
      expect(opened.single.path, '/search/daft%20punk');
    });
  });
}
