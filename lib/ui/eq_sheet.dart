import 'package:material_ui/material_ui.dart';

import '../core/eq_bands.dart';
import '../core/eq_band_store.dart';
import '../core/eq_presets.dart';
import '../core/player_controller.dart';
import '../theme.dart';
import 'hearing_test_sheet.dart';
import 'kit/ch_kit.dart';

/// Ecualizador real del núcleo: 36 bandas logarítmicas de 20 Hz a 20 kHz,
/// con ±18 dB de recorrido. Las etiquetas salen de `ch_engine_eq_band_freq`,
/// no de una tabla fija, para que no vuelvan a desincronizarse.
///
/// El usuario puede elegir cuántas bandas ve (5, 10, 16, 31 o 36) y el reparto
/// se hace agrupando las 36 del motor; el sonido siempre pasa por las 36.
class EqualizerSheet extends StatefulWidget {
  const EqualizerSheet({super.key, required this.controller, this.bandStore});

  final PlayerController controller;

  /// Almacén del número de bandas; `null` usa el archivo de datos normal.
  final EqBandStore? bandStore;

  @override
  State<EqualizerSheet> createState() => _EqualizerSheetState();
}

class _EqualizerSheetState extends State<EqualizerSheet> {
  static const double _bandWidth = 46;

  final ScrollController _scroll = ScrollController();
  late final EqBandStore _store = widget.bandStore ?? EqBandStore();

  int _bands = EqBandCounts.defaultCount;
  bool _choseBands = false;

  @override
  void initState() {
    super.initState();
    _store.load().then((_) {
      if (!mounted || _choseBands) return;
      setState(() => _bands = _store.bands);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _setBands(int count) {
    if (count == _bands) return;
    _choseBands = true;
    chHaptic();
    setState(() => _bands = count);
    _store.save(count);
  }

  @override
  Widget build(BuildContext context) {
    final palette = paletteOf(context);
    final gains = widget.controller.eqGains;
    final frequencies = widget.controller.eqBandFrequencies;
    final layout = buildEqLayout(_bands, frequencies);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          ChSpace.lg,
          ChSpace.md,
          ChSpace.lg,
          ChSpace.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ChSectionHeader(
              'Ecualizador',
              palette: palette,
              count: layout.count,
            ),
            const SizedBox(height: ChSpace.xs),
            Text(
              '${layout.count} bandas · 20 Hz – 20 kHz · ±18 dB',
              style: TextStyle(fontSize: 11.5, color: palette.muted),
            ),
            const SizedBox(height: ChSpace.md),
            SizedBox(
              height: 34,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: eqPresets.length,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (context, index) {
                  final preset = eqPresets[index];
                  return ActionChip(
                    label: Text(
                      preset.name,
                      style: const TextStyle(fontSize: 11),
                    ),
                    tooltip: preset.description,
                    backgroundColor: palette.surfaceHigh,
                    side: BorderSide(color: palette.border),
                    onPressed: () {
                      chHaptic();
                      applyEqPreset(widget.controller, preset);
                      setState(() {});
                    },
                  );
                },
              ),
            ),
            const SizedBox(height: ChSpace.xs),
            Row(
              children: [
                Text(
                  'Bandas',
                  style: TextStyle(fontSize: 11.5, color: palette.muted),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SizedBox(
                    height: 36,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: EqBandCounts.options.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 6),
                      itemBuilder: (context, index) {
                        final count = EqBandCounts.options[index];
                        final selected = count == _bands;
                        return ChoiceChip(
                          label: Text(
                            '$count',
                            style: TextStyle(
                              fontSize: 11,
                              color: selected
                                  ? palette.onAccent
                                  : palette.foreground,
                            ),
                          ),
                          selected: selected,
                          selectedColor: palette.accent,
                          backgroundColor: palette.surfaceHigh,
                          side: BorderSide(
                            color: selected ? palette.accent : palette.border,
                          ),
                          onSelected: (_) => _setBands(count),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: ChSpace.xs),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () {
                    chHaptic();
                    widget.controller.resetEq();
                    setState(() {});
                  },
                  style: TextButton.styleFrom(foregroundColor: palette.muted),
                  icon: const Icon(Icons.restart_alt_rounded, size: 16),
                  label: const Text(
                    'Restablecer',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: () async {
                    await HearingTestSheet.show(context, widget.controller);
                    if (mounted) setState(() {});
                  },
                  style: TextButton.styleFrom(foregroundColor: palette.accent),
                  icon: const Icon(Icons.hearing_rounded, size: 16),
                  label: const Text(
                    'EQ según tu oído',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
            ChSurface(
              radius: ChRadius.lg,
              padding: const EdgeInsets.symmetric(
                horizontal: ChSpace.xs,
                vertical: ChSpace.sm,
              ),
              child: SizedBox(
                height: 236,
                child: Scrollbar(
                  controller: _scroll,
                  child: SingleChildScrollView(
                    controller: _scroll,
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (var i = 0; i < layout.count; i++)
                          SizedBox(
                            width: _bandWidth,
                            child: _Band(
                              label: _formatHz(layout.centersHz[i]),
                              value: gains[layout.primaryIndex[i]],
                              onChanged: (value) {
                                for (final band in layout.engineIndices[i]) {
                                  widget.controller.setBand(band, value);
                                }
                                setState(() {});
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: ChSpace.sm),
            Text(
              layout.count > 12
                  ? 'Desliza en horizontal para recorrer todo el espectro. '
                        'Sube el número de bandas solo si quieres ajuste fino.'
                  : 'Menos bandas mueven una zona más ancha del sonido.',
              style: TextStyle(fontSize: 11, color: palette.muted),
            ),
          ],
        ),
      ),
    );
  }
}

String _formatHz(double hz) {
  if (!hz.isFinite || hz <= 0) return '';
  if (hz >= 1000) {
    final k = hz / 1000;
    final digits = k >= 10 ? 0 : 1;
    final text = k.toStringAsFixed(digits);
    return '${text.endsWith('.0') ? text.substring(0, text.length - 2) : text}k';
  }
  return hz.round().toString();
}

class _Band extends StatelessWidget {
  const _Band({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = paletteOf(context);
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        SizedBox(
          height: 14,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value.abs() < 0.05 ? '' : value.toStringAsFixed(0),
              style: TextStyle(fontSize: 10, color: palette.muted),
            ),
          ),
        ),
        SizedBox(
          height: 168,
          child: RotatedBox(
            quarterTurns: 3,
            child: Slider(
              value: value.clamp(-18, 18).toDouble(),
              min: -18,
              max: 18,
              onChanged: onChanged,
            ),
          ),
        ),
        SizedBox(
          height: 14,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: TextStyle(fontSize: 9, color: palette.muted),
            ),
          ),
        ),
      ],
    );
  }
}
