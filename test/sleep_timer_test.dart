import 'package:cyberhex/core/player_controller.dart';
import 'package:cyberhex/core/sleep_timer.dart';
import 'package:cyberhex/theme.dart';
import 'package:cyberhex/ui/sleep_timer_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_player.dart';

void main() {
  group('SleepTimer', () {
    test('modo duración pausa al vencer, no antes', () {
      final player = FakePlayer();
      final controller = PlayerController(player);
      var now = DateTime(2026, 1, 1, 22);
      final timer = SleepTimer(controller, autoTick: false, clock: () => now);

      timer.startDuration(const Duration(minutes: 1), fadeOut: false);
      expect(timer.active, isTrue);
      expect(timer.remaining, const Duration(minutes: 1));

      now = now.add(const Duration(seconds: 30));
      timer.tick();
      expect(player.pauseCalls, 0);
      expect(timer.remaining, const Duration(seconds: 30));

      now = now.add(const Duration(seconds: 31));
      timer.tick();
      expect(player.pauseCalls, 1);
      expect(timer.active, isFalse);

      timer.dispose();
      controller.dispose();
    });

    test('fin de pista pausa al llegar al final', () {
      final player = FakePlayer()
        ..duration = 120
        ..position = 60;
      final controller = PlayerController(player);
      final timer = SleepTimer(controller, autoTick: false);

      timer.startEndOfTrack(fadeOut: false);
      timer.tick();
      expect(player.pauseCalls, 0);

      player.position = 119.8;
      controller.position.value = 119.8;
      timer.tick();
      expect(player.pauseCalls, 1);
      expect(timer.active, isFalse);

      timer.dispose();
      controller.dispose();
    });

    test('fin de pista detecta el cambio de canción sin duración', () {
      final player = FakePlayer()
        ..title = 'Uno'
        ..duration = 0;
      final controller = PlayerController(player);
      final timer = SleepTimer(controller, autoTick: false);

      timer.startEndOfTrack(fadeOut: false);
      timer.tick();
      expect(player.pauseCalls, 0);

      player.title = 'Dos';
      controller.play();
      timer.tick();
      expect(player.pauseCalls, 1);

      timer.dispose();
      controller.dispose();
    });

    test('desvanece el volumen y lo restaura al pausar', () {
      final player = FakePlayer();
      final controller = PlayerController(player);
      controller.setVolume(0.8);
      var now = DateTime(2026, 1, 1);
      final timer = SleepTimer(controller, autoTick: false, clock: () => now);

      timer.startDuration(const Duration(seconds: 20));
      timer.tick();
      expect(controller.snapshot.volume, 0.8);

      now = now.add(const Duration(seconds: 16));
      timer.tick();
      expect(controller.snapshot.volume, lessThan(0.8));
      expect(controller.snapshot.volume, greaterThan(0));

      now = now.add(const Duration(seconds: 5));
      timer.tick();
      expect(player.pauseCalls, 1);
      expect(controller.snapshot.volume, 0.8);

      timer.dispose();
      controller.dispose();
    });

    test('cancelar devuelve el volumen y desarma', () {
      final player = FakePlayer();
      final controller = PlayerController(player);
      controller.setVolume(0.7);
      var now = DateTime(2026, 1, 1);
      final timer = SleepTimer(controller, autoTick: false, clock: () => now);

      timer.startDuration(const Duration(seconds: 20));
      now = now.add(const Duration(seconds: 16));
      timer.tick();
      expect(controller.snapshot.volume, lessThan(0.7));

      timer.cancel();
      expect(timer.active, isFalse);
      expect(controller.snapshot.volume, 0.7);

      timer.dispose();
      controller.dispose();
    });
  });

  group('formatSleepDuration', () {
    test('mm:ss y h:mm:ss', () {
      expect(formatSleepDuration(Duration.zero), '0:00');
      expect(formatSleepDuration(const Duration(seconds: 65)), '1:05');
      expect(
        formatSleepDuration(const Duration(hours: 1, minutes: 1, seconds: 1)),
        '1:01:01',
      );
    });
  });

  group('SleepTimerSheet', () {
    testWidgets('tocar un preset arma la cuenta atrás', (tester) async {
      final controller = PlayerController(FakePlayer());
      final timer = SleepTimer(controller, autoTick: false);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildCyberHexTheme(),
          home: Scaffold(body: SleepTimerSheet(timer: timer)),
        ),
      );

      expect(find.text('Temporizador para dormir'), findsOneWidget);
      await tester.tap(find.text('5 min'));
      await tester.pump();

      expect(timer.active, isTrue);
      expect(timer.remaining!.inMinutes, inInclusiveRange(4, 5));

      timer.dispose();
      controller.dispose();
    });
  });
}
