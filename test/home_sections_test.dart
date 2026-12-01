import 'package:cyberhex/core/player_api.dart';
import 'package:cyberhex/core/player_controller.dart';
import 'package:cyberhex/core/stats_store.dart';
import 'package:cyberhex/core/theme_controller.dart';
import 'package:cyberhex/ui/home_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_player.dart';

void main() {
  Widget mount(
    PlayerController controller,
    ThemeController theme,
    StatsStore stats, {
    void Function(String album)? onOpenAlbum,
  }) {
    return MaterialApp(
      theme: theme.themeData,
      home: HomePage(
        controller: controller,
        theme: theme,
        stats: stats,
        onOpenPlayer: () {},
        onOpenLibrary: () {},
        onOpenPlaylists: () {},
        onOpenRadio: () {},
        onOpenStats: () {},
        onOpenAlbum: onOpenAlbum,
      ),
    );
  }

  testWidgets('inicio muestra recientes y lo más escuchado', (tester) async {
    final fake = FakePlayer()
      ..hasTrack = true
      ..title = 'Ahora'
      ..artist = 'Alguien'
      ..queuePaths.add('/m/ahora.flac');
    fake.queueIndexValue = 0;
    final controller = PlayerController(fake);
    final theme = ThemeController();
    final stats = StatsStore.memory()
      ..record(
        path: '/m/otra.flac',
        title: 'Otra',
        artist: 'Banda',
        seconds: 200,
      )
      ..record(path: '/m/tercera.flac', title: 'Tercera', artist: 'Grupo')
      ..record(path: '/m/otra.flac', title: 'Otra', artist: 'Banda');
    addTearDown(controller.dispose);
    addTearDown(theme.dispose);
    addTearDown(stats.dispose);

    await tester.pumpWidget(mount(controller, theme, stats));
    await tester.pumpAndSettle();

    expect(find.text('Sigue escuchando'), findsOneWidget);
    expect(find.text('Otra'), findsWidgets);
    expect(find.text('Tercera'), findsOneWidget);

    await tester.drag(find.byType(ListView).first, const Offset(0, -500));
    await tester.pumpAndSettle();

    expect(find.text('Lo que más suena'), findsOneWidget);
    expect(find.text('01'), findsOneWidget);
    expect(find.text('2×'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('sin historial las secciones no ocupan espacio', (tester) async {
    final fake = FakePlayer();
    final controller = PlayerController(fake);
    final theme = ThemeController();
    final stats = StatsStore.memory();
    addTearDown(controller.dispose);
    addTearDown(theme.dispose);
    addTearDown(stats.dispose);

    await tester.pumpWidget(mount(controller, theme, stats));
    await tester.pumpAndSettle();

    expect(find.text('Sigue escuchando'), findsNothing);
    expect(find.text('Lo que más suena'), findsNothing);
    expect(find.text('Explorar'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('inicio enseña lo recién añadido y lo reproduce en cola', (
    tester,
  ) async {
    final fake = FakePlayer()
      ..library = <LibraryTrack>[
        const LibraryTrack(
          path: '/m/vieja.mp3',
          title: 'Vieja',
          extension: 'mp3',
          modifiedMs: 1000,
        ),
        const LibraryTrack(
          path: '/m/nueva.mp3',
          title: 'Nueva',
          extension: 'mp3',
          modifiedMs: 3000,
        ),
      ];
    final controller = PlayerController(fake);
    await controller.scanDirectory('/m');
    final theme = ThemeController();
    final stats = StatsStore.memory();
    addTearDown(controller.dispose);
    addTearDown(theme.dispose);
    addTearDown(stats.dispose);

    await tester.pumpWidget(mount(controller, theme, stats));
    await tester.pumpAndSettle();

    expect(find.text('Recién añadido'), findsOneWidget);
    expect(find.text('Nueva'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Vieja'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vieja'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // La lista visible pasa a ser la cola; la pista tocada suena en su índice.
    expect(fake.queuePaths, <String>['/m/nueva.mp3', '/m/vieja.mp3']);
    expect(fake.queueIndexValue, 1);
    expect(controller.snapshot.hasTrack, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('inicio enseña los álbumes escaneados y avisa al tocarlos', (
    tester,
  ) async {
    final fake = FakePlayer()
      ..library = <LibraryTrack>[
        LibraryTrack.fromPath('/m/Artista/Álbum/01.flac'),
        LibraryTrack.fromPath('/m/Artista/Álbum/02.flac'),
      ];
    final controller = PlayerController(fake);
    await controller.scanDirectory('/m');
    final theme = ThemeController();
    final stats = StatsStore.memory();
    addTearDown(controller.dispose);
    addTearDown(theme.dispose);
    addTearDown(stats.dispose);

    String? tapped;
    await tester.pumpWidget(
      mount(controller, theme, stats, onOpenAlbum: (album) => tapped = album),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Álbumes'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Artista · 2'), findsOneWidget);

    await tester.ensureVisible(find.text('Álbum'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Álbum'));
    await tester.pumpAndSettle();
    expect(tapped, 'Álbum');

    await tester.pumpWidget(const SizedBox());
  });
}
