import 'dart:io';
import 'dart:math' as math;

import 'package:cyberhex/core/eq_bands.dart';
import 'package:cyberhex/core/eq_band_store.dart';
import 'package:cyberhex/core/eq_presets.dart';
import 'package:cyberhex/core/player_api.dart';
import 'package:cyberhex/core/player_controller.dart';
import 'package:cyberhex/theme.dart';
import 'package:cyberhex/ui/audio_lab_sheet.dart';
import 'package:cyberhex/ui/eq_sheet.dart';
import 'package:cyberhex/ui/hearing_test_sheet.dart';
import 'package:cyberhex/ui/visualizer_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_player.dart';

/// Las 36 frecuencias del contrato: 20 Hz a 20 kHz repartidas logarítmicamente.
List<double> _frequencies() =>
    List<double>.generate(36, (i) => 20 * math.pow(1000, i / 35).toDouble());

/// Envuelve un widget en la app mínima con el tema real.
Widget _app(Widget child) => MaterialApp(
  theme: buildCyberHexTheme(),
  home: Scaffold(body: child),
);

void main() {
  group('EqPreset', () {
    test('el preset plano deja todas las bandas a cero', () {
      final freqs = <double>[20, 100, 1000, 20000];
      expect(EqPreset.flat.gainsFor(freqs), everyElement(0));
    });

    test('interpola en logaritmo y recorta a ±18 dB', () {
      const preset = EqPreset(
        name: 'Prueba',
        description: '',
        anchors: <EqAnchor>[EqAnchor(100, 0), EqAnchor(1000, 12)],
      );
      final gains = preset.gainsFor(<double>[50, 100, 316.23, 1000, 5000]);
      expect(gains[0], 0, reason: 'por debajo del primer anclaje');
      expect(gains[1], 0);
      // 316 Hz es la mitad logarítmica entre 100 y 1000: 6 dB.
      expect(gains[2], closeTo(6, 0.1));
      expect(gains[3], 12);
      expect(gains[4], 12, reason: 'por encima del último anclaje');

      const hard = EqPreset(
        name: 'X',
        description: '',
        anchors: <EqAnchor>[EqAnchor(100, 40), EqAnchor(1000, -40)],
      );
      expect(hard.gainsFor(<double>[100, 1000]), <double>[18, -18]);
    });

    test('la compensación refuerza solo lo que no se oyó', () {
      final freqs = <double>[100, 1000, 10000];
      final preset = EqPreset.compensationFrom(
        frequencies: freqs,
        heard: <bool>[true, false],
      );
      final gains = preset.gainsFor(freqs);
      expect(gains[0], 0);
      expect(gains[1], 12);
      expect(preset.name, 'Mi oído');
    });

    test('los presets incluidos son 36 valores dentro del rango', () {
      final freqs = _frequencies();
      for (final preset in eqPresets) {
        final gains = preset.gainsFor(freqs);
        expect(gains.length, 36, reason: preset.name);
        for (final db in gains) {
          expect(db, inInclusiveRange(-18, 18), reason: preset.name);
        }
      }
    });

    test('maxBoostDb devuelve el mayor refuerzo de la curva', () {
      expect(EqPreset.flat.maxBoostDb, 0);
      const cuts = EqPreset(
        name: 'Solo cortes',
        description: '',
        anchors: <EqAnchor>[EqAnchor(100, -6), EqAnchor(1000, -2)],
      );
      expect(cuts.maxBoostDb, 0);
      const mixed = EqPreset(
        name: 'Mixto',
        description: '',
        anchors: <EqAnchor>[EqAnchor(100, -6), EqAnchor(1000, 9)],
      );
      expect(mixed.maxBoostDb, 9);
    });

    test('cascadePeakDb mide el solape real de las bandas', () {
      final freqs = _frequencies();
      // Un preset de graves que anuncia +9 dB, medido de verdad, se pasa de
      // largo porque las bandas vecinas se suman.
      final graves = eqPresets.firstWhere((p) => p.name == 'Graves');
      final raw = graves.gainsFor(freqs);
      final peak = EqPreset.cascadePeakDb(freqs, raw);
      expect(peak, greaterThan(graves.maxBoostDb + 2));
    });

    test('normalizedGainsFor deja el pico real en el refuerzo anunciado', () {
      final freqs = _frequencies();
      for (final preset in eqPresets) {
        if (preset.maxBoostDb <= 0) continue;
        final gains = preset.normalizedGainsFor(freqs);
        final peak = EqPreset.cascadePeakDb(freqs, gains);
        expect(peak, closeTo(preset.maxBoostDb, 0.5), reason: preset.name);
        // No se amplifica por encima del motor.
        for (final db in gains) {
          expect(db, inInclusiveRange(-18, 18), reason: preset.name);
        }
      }
    });

    test('el preamp deja el pico de la cascada por debajo de 0 dBFS', () {
      final freqs = _frequencies();
      for (final preset in eqPresets) {
        final gains = preset.normalizedGainsFor(freqs);
        final peak = EqPreset.cascadePeakDb(freqs, gains);
        // Misma cuenta que applyEqPreset: compensación = pico + 1 dB (o 0 si
        // la curva no refuerza nada).
        final compensation = peak > 0.05 ? (peak + 1).clamp(0.0, 24.0) : 0.0;
        expect(peak - compensation, lessThanOrEqualTo(0), reason: preset.name);
      }
    });
  });

  group('EqBandLayout', () {
    test('con 36 bandas es una por cada banda del núcleo', () {
      final freqs = _frequencies();
      final layout = buildEqLayout(36, freqs);
      expect(layout.count, 36);
      for (var i = 0; i < 36; i++) {
        expect(layout.engineIndices[i], <int>[i]);
        expect(layout.primaryIndex[i], i);
      }
    });

    test('con 10 bandas ninguna banda del núcleo se queda fuera', () {
      final freqs = _frequencies();
      final layout = buildEqLayout(10, freqs);
      expect(layout.count, 10);
      final all = <int>{};
      for (final group in layout.engineIndices) {
        expect(group, isNotEmpty);
        all.addAll(group);
      }
      expect(all.length, 36, reason: 'el reparto cubre las 36 del motor');
    });

    test('con 5 bandas la primera controla los graves', () {
      final layout = buildEqLayout(5, _frequencies());
      expect(layout.count, 5);
      expect(layout.engineIndices.first, contains(0));
      expect(layout.centersHz.first, 60);
    });

    test('un recuento inválido cae al valor por defecto', () {
      final layout = buildEqLayout(7, _frequencies());
      expect(layout.count, EqBandCounts.defaultCount);
    });
  });

  group('EqBandStore', () {
    test('recuerda el número de bandas entre instancias', () async {
      final dir = Directory.systemTemp.createTempSync('cyberhex_eqbands');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/eq_bands.json');

      final first = EqBandStore(file: file);
      await first.load();
      expect(first.bands, EqBandCounts.defaultCount);

      await first.save(31);
      final second = EqBandStore(file: file);
      await second.load();
      expect(second.bands, 31);
    });

    test('ignora un recuento no permitido', () async {
      final store = EqBandStore.memory();
      await store.load();
      await store.save(7);
      expect(store.bands, EqBandCounts.defaultCount);
    });
  });

  group('VisualizerWidget', () {
    testWidgets('dibuja el espectro y los medidores L/R', (tester) async {
      final fake = FakePlayer()
        ..levelsValue = const PlayerLevels(
          rmsLeft: 0.3,
          rmsRight: 0.2,
          peakLeft: 0.8,
          peakRight: 0.7,
        );
      final controller = PlayerController(fake);
      addTearDown(controller.dispose);

      await tester.pumpWidget(_app(VisualizerWidget(controller: controller)));
      await tester.pump();

      expect(find.byType(CustomPaint), findsWidgets);
      expect(find.text('L'), findsOneWidget);
      expect(find.text('R'), findsOneWidget);
      expect(fake.spectrumBands, 28);

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('el estilo hexágonos se pinta igual', (tester) async {
      final controller = PlayerController(FakePlayer());
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _app(
          VisualizerWidget(
            controller: controller,
            style: VisualizerStyle.hexagon,
            bands: 12,
            showMeters: false,
          ),
        ),
      );
      await tester.pump();

      final custom = tester.widgetList<CustomPaint>(find.byType(CustomPaint));
      expect(custom, isNotEmpty);
      expect(find.text('L'), findsNothing);
      expect(VisualizerStyle.hexagon.label, 'Hexágonos');
      expect(VisualizerStyle.bars.next, VisualizerStyle.hexagon);

      await tester.pumpWidget(const SizedBox());
    });
  });

  group('AudioLabSheet', () {
    testWidgets('enseña las secciones y el visualizador', (tester) async {
      final controller = PlayerController(FakePlayer());
      addTearDown(controller.dispose);

      await tester.pumpWidget(_app(AudioLabSheet(controller: controller)));
      await tester.pump();

      expect(find.text('Laboratorio de audio'), findsOneWidget);
      expect(find.text('Espacial'), findsOneWidget);
      expect(find.text('Mezcla y motor'), findsOneWidget);
      expect(find.text('Avance y temporizador'), findsOneWidget);
      expect(find.text('Paisaje sonoro'), findsOneWidget);
      expect(find.text('Herramientas'), findsOneWidget);
      expect(find.byType(VisualizerWidget), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('el interruptor de 9D llega al motor', (tester) async {
      final fake = FakePlayer();
      final controller = PlayerController(fake);
      addTearDown(controller.dispose);

      await tester.pumpWidget(_app(AudioLabSheet(controller: controller)));
      await tester.pump();

      final toggle = find.widgetWithText(SwitchListTile, 'Audio 9D');
      expect(toggle, findsOneWidget);
      await tester.tap(toggle);
      await tester.pump();

      expect(fake.nineDFlag, isTrue);
      expect(controller.snapshot.nineDEnabled, isTrue);

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('el chip de paisaje enciende la lluvia', (tester) async {
      final fake = FakePlayer();
      final controller = PlayerController(fake);
      addTearDown(controller.dispose);

      await tester.pumpWidget(_app(AudioLabSheet(controller: controller)));
      await tester.pump();

      // Despliega la sección de paisaje y toca «Lluvia».
      final scrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('Paisaje sonoro'),
        250,
        scrollable: scrollable,
      );
      await tester.tap(find.text('Paisaje sonoro'));
      await tester.pump();

      final chip = find.widgetWithText(ChoiceChip, 'Lluvia');
      await tester.scrollUntilVisible(chip, 120, scrollable: scrollable);
      expect(chip, findsOneWidget);
      await tester.tap(chip);
      await tester.pump();

      expect(fake.soundscape, SoundscapePreset.rain);
      expect(fake.soundscapeCalls, 1);

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('detectar BPM muestra el valor del motor', (tester) async {
      // Con cola: el panel saca la ruta de la pista actual del snapshot, y sin
      // ella ni siquiera llega a pedir los BPM.
      final fake = FakePlayer()
        ..bpmValue = 128.3
        ..queuePaths.add('/musica/tema.flac')
        ..queueIndexValue = 0;
      final controller = PlayerController(fake);
      addTearDown(controller.dispose);
      await controller.openFile('/musica/tema.flac');

      await tester.pumpWidget(_app(AudioLabSheet(controller: controller)));
      await tester.pump();

      // La sección está plegada: primero se abre y luego se baja hasta el
      // botón (el panel es un `SingleChildScrollView`, así que existe en el
      // árbol en cuanto la sección se despliega).
      await tester.ensureVisible(find.text('Herramientas'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Herramientas'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Detectar BPM'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Detectar BPM'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(fake.bpmCalls, 1);
      expect(fake.bpmPath, '/musica/tema.flac');
      expect(find.text('128 BPM'), findsOneWidget);
      expect(find.textContaining('128.3'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    });
  });

  group('HearingTestSheet', () {
    testWidgets('recorre las bandas y restaura el EQ al cancelar', (
      tester,
    ) async {
      final fake = FakePlayer();
      final controller = PlayerController(fake);
      addTearDown(controller.dispose);

      final before = List<double>.of(controller.eqGains);

      await tester.pumpWidget(_app(HearingTestSheet(controller: controller)));
      await tester.pump();

      expect(find.text('Prueba de audición'), findsOneWidget);
      expect(find.text('¿Oyes este tono sobre la música?'), findsOneWidget);
      // Al empezar, todas las bandas quedan fuera menos la primera.
      expect(controller.eqGains.first, 12);

      await tester.tap(find.text('Cancelar (restaura el EQ)'));
      await tester.pump();

      expect(controller.eqGains, before);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('10 respuestas terminan la prueba y compensan lo perdido', (
      tester,
    ) async {
      final fake = FakePlayer();
      final controller = PlayerController(fake);
      addTearDown(controller.dispose);

      await tester.pumpWidget(_app(HearingTestSheet(controller: controller)));
      await tester.pump();

      // El primer tercio se oye, el resto no.
      for (var i = 0; i < 10; i++) {
        final label = i < 3 ? 'Lo oigo' : 'No lo oigo';
        await tester.tap(find.text(label));
        await tester.pump();
      }

      expect(find.textContaining('No has oído'), findsOneWidget);

      await tester.tap(find.text('Aplicar «Mi oído»'));
      await tester.pump();

      final gains = controller.eqGains;
      expect(gains.length, 36);
      // Las bandas altas (no oídas) quedan reforzadas; las de abajo, planas.
      expect(gains.first, 0);
      // Las bandas que la prueba no toca no se refuerzan (antes se iban a +12).
      expect(gains[2], 0);
      expect(gains.last, greaterThan(0));

      await tester.pumpWidget(const SizedBox());
    });

    test('describeEqPreset resume la curva', () {
      final frequencies = _frequencies();
      final text = describeEqPreset(eqPresets.first, frequencies);
      expect(text.startsWith('Plano'), isTrue);
      expect(bandLabel(frequencies, 0), '20');
      expect(bandLabel(frequencies, 35), '20k');
    });
  });

  group('EqualizerSheet', () {
    testWidgets('lista los presets y aplica uno al tocarlo', (tester) async {
      final fake = FakePlayer();
      final controller = PlayerController(fake);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _app(
          EqualizerSheet(
            controller: controller,
            bandStore: EqBandStore.memory(),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Ecualizador'), findsOneWidget);
      expect(find.text('Bandas'), findsOneWidget);
      expect(find.widgetWithText(ActionChip, 'Plano'), findsOneWidget);

      final rock = find.widgetWithText(ActionChip, 'Rock');
      await tester.tap(rock);
      await tester.pump();

      // Rock sube los graves: la primera banda deja de ser cero.
      expect(controller.eqGains.first, greaterThan(0));
      // El preamp compensa todo el pico de la cascada (más 1 dB de margen),
      // así que no recorta ni hace falta limitador (que bombeaba en graves).
      final peak = EqPreset.cascadePeakDb(
        controller.eqBandFrequencies,
        controller.eqGains,
      );
      expect(fake.eqPreamp, lessThanOrEqualTo(-peak));
      expect(fake.eqLimiter, isFalse);

      await tester.tap(find.widgetWithText(ActionChip, 'Plano'));
      await tester.pump();
      expect(controller.eqGains.first, 0);
      expect(fake.eqPreamp, 0);
      expect(fake.eqLimiter, isFalse);

      // Se puede elegir cuántas bandas se ven, sin tocar las 36 del motor.
      await tester.tap(find.widgetWithText(ChoiceChip, '5'));
      await tester.pump();
      expect(find.textContaining('5 bandas'), findsOneWidget);
      expect(controller.eqGains.length, 36);

      await tester.pumpWidget(const SizedBox());
    });
  });
}
