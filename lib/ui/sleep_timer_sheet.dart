import 'package:material_ui/material_ui.dart';

import '../core/sleep_timer.dart';
import '../theme.dart';
import 'kit/ch_kit.dart';

/// Panel del temporizador para dormir.
///
/// Se apoya en [SleepTimer], que vive en el armazón: cerrar este panel no
/// cancela la cuenta atrás.
class SleepTimerSheet extends StatelessWidget {
  const SleepTimerSheet({super.key, required this.timer});

  final SleepTimer timer;

  static const List<int> _presets = <int>[5, 10, 15, 30, 45, 60, 90];

  static Future<void> show(BuildContext context, SleepTimer timer) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SleepTimerSheet(timer: timer),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = paletteOf(context);
    return Material(
      color: palette.surfaceHigh,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
        child: ListenableBuilder(
          listenable: timer,
          builder: (context, _) {
            final active = timer.active;
            final remaining = timer.endOfTrack
                ? timer.trackRemaining
                : timer.remaining;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: palette.muted.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: ChSpace.md),
                Row(
                  children: <Widget>[
                    Icon(
                      Icons.bedtime_rounded,
                      color: active ? palette.accent : palette.muted,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Temporizador para dormir',
                        style: chTitle(palette, size: 16),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: ChSpace.sm),
                if (active)
                  _activeBody(context, palette, remaining)
                else
                  _idleBody(context, palette),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _activeBody(
    BuildContext context,
    CyberHexPalette palette,
    Duration? remaining,
  ) {
    final label = timer.endOfTrack
        ? (remaining == null
              ? 'Al terminar la pista'
              : 'Pista: ${formatSleepDuration(remaining)}')
        : formatSleepDuration(remaining ?? Duration.zero);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          padding: const EdgeInsets.symmetric(vertical: 18),
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: <Widget>[
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: timer.endOfTrack ? 22 : 34,
                  fontWeight: FontWeight.w700,
                  color: palette.foreground,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Text(
                timer.endOfTrack
                    ? 'La música se pausará sola al acabar esta canción.'
                    : 'La música se pausará sola cuando llegue a cero.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11.5, color: palette.muted),
              ),
            ],
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: timer.fadeOut,
          activeThumbColor: palette.accent,
          title: const Text('Desvanecer el volumen'),
          subtitle: const Text('Baja el sonido en los últimos 8 segundos'),
          onChanged: timer.setFadeOut,
        ),
        const SizedBox(height: ChSpace.xs),
        FilledButton.tonalIcon(
          onPressed: timer.cancel,
          icon: const Icon(Icons.timer_off_rounded),
          label: const Text('Cancelar temporizador'),
        ),
      ],
    );
  }

  Widget _idleBody(BuildContext context, CyberHexPalette palette) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          'Elige cuánto debe sonar. Al acabar, la reproducción se pausa.',
          style: TextStyle(fontSize: 11.5, height: 1.35, color: palette.muted),
        ),
        const SizedBox(height: ChSpace.sm),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            for (final minutes in _presets)
              OutlinedButton(
                onPressed: () =>
                    timer.startDuration(Duration(minutes: minutes)),
                child: Text('$minutes min'),
              ),
          ],
        ),
        const SizedBox(height: ChSpace.sm),
        OutlinedButton.icon(
          onPressed: () => timer.startEndOfTrack(),
          icon: const Icon(Icons.music_off_rounded),
          label: const Text('Al terminar la pista'),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: timer.fadeOut,
          activeThumbColor: palette.accent,
          title: const Text('Desvanecer el volumen'),
          subtitle: const Text('Baja el sonido en los últimos 8 segundos'),
          onChanged: timer.setFadeOut,
        ),
      ],
    );
  }
}

/// `m:ss` o `h:mm:ss` según haga falta.
String formatSleepDuration(Duration duration) {
  final total = duration.inSeconds < 0 ? 0 : duration.inSeconds;
  final hours = total ~/ 3600;
  final minutes = (total % 3600) ~/ 60;
  final seconds = total % 60;
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}
