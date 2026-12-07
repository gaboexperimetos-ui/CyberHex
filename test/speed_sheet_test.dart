import 'package:cyberhex/core/player_controller.dart';
import 'package:cyberhex/theme.dart';
import 'package:cyberhex/ui/speed_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_player.dart';

void main() {
  group('formatSpeed', () {
    test('quita ceros y conserva lo necesario', () {
      expect(formatSpeed(1), '1×');
      expect(formatSpeed(1.5), '1.5×');
      expect(formatSpeed(1.25), '1.25×');
      expect(formatSpeed(0.5), '0.5×');
      expect(formatSpeed(2), '2×');
    });
  });

  group('SpeedSheet', () {
    testWidgets('tocar un preset cambia la velocidad del motor', (
      tester,
    ) async {
      final player = FakePlayer();
      final controller = PlayerController(player);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildCyberHexTheme(),
          home: Scaffold(body: SpeedSheet(controller: controller)),
        ),
      );

      expect(find.text('Velocidad de reproducción'), findsOneWidget);
      expect(controller.speed, 1);

      await tester.tap(find.text('1.5×'));
      await tester.pump();

      expect(controller.speed, 1.5);
      expect(player.speed, 1.5);
      expect(player.speedCalls, 1);

      controller.dispose();
    });

    testWidgets('«Volver a 1×» restablece', (tester) async {
      final player = FakePlayer();
      final controller = PlayerController(player);
      controller.setSpeed(0.75);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildCyberHexTheme(),
          home: Scaffold(body: SpeedSheet(controller: controller)),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Volver a 1×'));
      await tester.pump();

      expect(controller.speed, 1);

      controller.dispose();
    });
  });
}
