import 'package:cyberhex/core/video_extractor.dart';
import 'package:cyberhex/theme.dart';
import 'package:cyberhex/ui/video_extractor_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(Widget child) =>
    MaterialApp(theme: buildCyberHexTheme(), home: child);

class _FakeExtractor extends VideoExtractor {
  _FakeExtractor(this.videos);

  final List<VideoFile> videos;
  final List<String> extracted = <String>[];

  @override
  bool get isSupported => true;

  @override
  Future<List<VideoFile>> list({required String outputDir}) async => videos;

  @override
  Future<VideoExtractionResult> extract({
    required VideoFile video,
    required String outputDir,
  }) async {
    extracted.add(video.source);
    return VideoExtractionResult(path: '$outputDir/${video.name}.m4a');
  }
}

void main() {
  test('VideoFile usa el uri de MediaStore si falta la ruta', () {
    final video = VideoFile.fromMap(<Object?, Object?>{
      'path': '',
      'uri': 'content://media/external/video/1',
      'name': 'Concierto.mp4',
      'durationMs': 90000,
    });

    expect(video.source, 'content://media/external/video/1');
    expect(video.name, 'Concierto.mp4');
    expect(video.durationMs, 90000);
  });

  testWidgets('lista los vídeos y extrae el seleccionado', (tester) async {
    final fake = _FakeExtractor(const <VideoFile>[
      VideoFile(
        path: '/videos/a.mp4',
        uri: 'content://a',
        name: 'Concierto.mp4',
        durationMs: 125000,
      ),
      VideoFile(
        path: '/videos/b.mp4',
        uri: 'content://b',
        name: 'Boda.mp4',
        durationMs: 60000,
      ),
    ]);

    await tester.pumpWidget(
      _app(
        VideoExtractorPage(outputDirectory: '/tmp/out', extractor: fake),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Concierto.mp4'), findsOneWidget);
    expect(find.text('Boda.mp4'), findsOneWidget);

    await tester.tap(find.text('Concierto.mp4'));
    await tester.pump();
    expect(find.textContaining('1 seleccionado'), findsOneWidget);

    await tester.tap(find.text('Extraer 1'));
    await tester.pumpAndSettle();

    expect(fake.extracted, <String>['/videos/a.mp4']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('sin vídeos lo dice en vez de dejar la lista vacía', (
    tester,
  ) async {
    final fake = _FakeExtractor(const <VideoFile>[]);

    await tester.pumpWidget(
      _app(
        VideoExtractorPage(outputDirectory: '/tmp/out', extractor: fake),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No encontré vídeos en el teléfono.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
