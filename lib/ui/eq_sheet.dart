import 'package:material_ui/material_ui.dart';

import '../core/eq_presets.dart';
import '../core/player_controller.dart';
import '../theme.dart';
import 'hearing_test_sheet.dart';
import 'kit/ch_kit.dart';

/// Ecualizador real del núcleo: 36 bandas logarítmicas de 20 Hz a 20 kHz,
/// con ±18 dB de recorrido. Las etiquetas salen de `ch_engine_eq_band_freq`,
/// no de una tabla fija, para que no vuelvan a desincronizarse.
class EqualizerSheet extends StatefulWidget {
  const EqualizerSheet({super.key, required this.controller});

  final PlayerController controller;

  @override
  State<EqualizerSheet> createState() => _EqualizerSheetState();
}

class _EqualizerSheetState extends State<EqualizerSheet> {
  static const double _bandWidth = 46;

  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = paletteOf(context);
    final gains = widget.controller.eqGains;
    final frequencies = widget.controller.eqBandFrequencies;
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
              count: gains.length,
            ),
            const SizedBox(height: ChSpace.xs),
            Text(
              '${gains.length} bandas · 20 Hz – 20 kHz · ±18 dB',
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
                    'Prueba de audición',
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
                        for (var i = 0; i < gains.length; i++)
                          SizedBox(
                            width: _bandWidth,
                            child: _Band(
                              label: _formatHz(frequencies[i]),
                              value: gains[i],
                              onChanged: (value) => setState(
                                () => widget.controller.setBand(i, value),
                              ),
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
              'Desliza en horizontal para recorrer todo el espectro.',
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
