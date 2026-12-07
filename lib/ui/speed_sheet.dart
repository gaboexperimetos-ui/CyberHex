import 'package:material_ui/material_ui.dart';

import '../core/player_controller.dart';
import '../theme.dart';
import 'kit/ch_kit.dart';

/// Selector rápido de velocidad de reproducción.
///
/// El motor ya sabe estirar el tiempo sin cambiar el tono (0.5×–2×, ver
/// Laboratorio de audio). Esta hoja lo expone a un toque desde el reproductor,
/// que es donde uno quiere cambiar de ritmo sin bucear en ajustes. La velocidad
/// forma parte de `AudioSettings`, así que la sesión la recuerda.
class SpeedSheet extends StatelessWidget {
  const SpeedSheet({super.key, required this.controller});

  final PlayerController controller;

  static const List<double> presets = <double>[
    0.5,
    0.75,
    1,
    1.25,
    1.5,
    1.75,
    2,
  ];

  static Future<void> show(BuildContext context, PlayerController controller) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SpeedSheet(controller: controller),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = paletteOf(context);
    return Container(
      decoration: BoxDecoration(
        color: palette.surfaceHigh,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      ),
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 20),
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final current = controller.speed;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(Icons.speed_rounded, color: palette.accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Velocidad de reproducción',
                      style: chTitle(palette, size: 16),
                    ),
                  ),
                  Text(
                    formatSpeed(current),
                    style: chMono(palette, size: 18).copyWith(
                      color: palette.accent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: ChSpace.xs),
              Text(
                'Cambia el ritmo sin alterar el tono. 1× es la velocidad original.',
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.35,
                  color: palette.muted,
                ),
              ),
              const SizedBox(height: ChSpace.md),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final preset in presets)
                    ChoiceChip(
                      label: Text(formatSpeed(preset)),
                      selected: (current - preset).abs() < 0.001,
                      selectedColor: palette.accent.withValues(alpha: 0.22),
                      labelStyle: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: (current - preset).abs() < 0.001
                            ? palette.accent
                            : palette.foreground,
                      ),
                      onSelected: (_) => controller.setSpeed(preset),
                    ),
                ],
              ),
              const SizedBox(height: ChSpace.md),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: current == 1
                          ? null
                          : () => controller.setSpeed(1),
                      icon: const Icon(Icons.restart_alt_rounded),
                      label: const Text('Volver a 1×'),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// `1×`, `1.25×`, `0.5×`… sin ceros de más.
String formatSpeed(double value) {
  var text = value.toStringAsFixed(2);
  if (text.endsWith('0')) text = text.substring(0, text.length - 1);
  if (text.endsWith('0')) text = text.substring(0, text.length - 1);
  if (text.endsWith('.')) text = text.substring(0, text.length - 1);
  return '$text×';
}
