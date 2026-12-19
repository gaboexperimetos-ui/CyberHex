import 'package:cyberhex/core/player_api.dart';
import 'package:cyberhex/core/player_controller.dart';
import 'package:cyberhex/core/stats_store.dart';
import 'package:cyberhex/core/theme_controller.dart';
import 'package:cyberhex/ui/home_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_player.dart';

/// La app real se usa en un teléfono alto; con la vista por defecto (800x600)
/// secciones que ahora quedan más abajo (p. ej. «Explorar») no se construyen.
void _phoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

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
    _phoneViewport(tester);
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
    expect(find.text('Tercera'), findsWidgets);

    await tester.drag(find.byType(ListView).first, const Offset(0, -500));
    await tester.pumpAndSettle();

    expect(find.text('Lo que más suena'), findsOneWidget);
    expect(find.text('01'), findsOneWidget);
    expect(find.text('2×'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('sin historial las secciones no ocupan espacio', (tester) async {
    _phoneViewport(tester);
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
    _phoneViewport(tester);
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

  testWidgets('el hero se desliza a las mezclas cuando hay biblioteca', (
    tester,
  ) async {
    final tracks = <LibraryTrack>[
      LibraryTrack.fromPath('/m/Uno/a.mp3'),
      LibraryTrack.fromPath('/m/Uno/b.mp3'),
      LibraryTrack.fromPath('/m/Dos/c.mp3'),
    ];
    final fake = FakePlayer()
      ..library = tracks
      ..hasTrack = true
      ..title = 'Ahora'
      ..artist = 'Alguien'
      ..queuePaths.add('/m/Uno/a.mp3');
    fake.queueIndexValue = 0;
    final controller = PlayerController(fake);
    await controller.scanDirectory('/m');
    final theme = ThemeController();
    final stats = StatsStore.memory();
    addTearDown(controller.dispose);
    addTearDown(theme.dispose);
    addTearDown(stats.dispose);

    await tester.pumpWidget(mount(controller, theme, stats));
    await tester.pumpAndSettle();

    final pager = find.byType(PageView);
    expect(pager, findsOneWidget);
    expect(
      tester.widget<PageView>(pager).controller!.page,
      moreOrLessEquals(0),
    );

    await tester.drag(pager, const Offset(-420, 0));
    await tester.pumpAndSettle();

    expect(
      tester.widget<PageView>(pager).controller!.page,
      moreOrLessEquals(1, epsilon: 0.01),
    );
    expect(find.text('MEZCLA'), findsWidgets);

    await tester.pumpWidget(const SizedBox());
  });
}
