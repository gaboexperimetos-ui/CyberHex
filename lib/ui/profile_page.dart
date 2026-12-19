import 'package:material_ui/material_ui.dart';

import '../core/player_controller.dart';
import '../core/stats_store.dart';
import '../core/theme_controller.dart';
import '../theme.dart';
import 'design/ch_ambient.dart';
import 'kit/ch_kit.dart';

/// Perfil: la casa de todo lo que no es escuchar directamente.
///
/// Al estilo de Mochy, la cuarta pestaña agrupa tu actividad y las puertas a
/// listas, radio, streaming, estadísticas y ajustes. Así la barra inferior se
/// queda con lo esencial: Inicio, Buscar, Biblioteca y Perfil.
class ProfilePage extends StatelessWidget {
  const ProfilePage({
    super.key,
    required this.controller,
    required this.theme,
    required this.stats,
    required this.onOpenPlaylists,
    required this.onOpenRadio,
    required this.onOpenStats,
    required this.onOpenSettings,
    this.onOpenStreaming,
  });

  final PlayerController controller;
  final ThemeController theme;
  final StatsStore stats;
  final VoidCallback onOpenPlaylists;
  final VoidCallback onOpenRadio;
  final VoidCallback onOpenStats;
  final VoidCallback onOpenSettings;
  final VoidCallback? onOpenStreaming;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[controller, stats, theme]),
      builder: (context, _) {
        final palette = theme.palette;
        final tracks = controller.libraryTracks.length;
        final hours = stats.totalMinutes / 60;
        final items =
            <
              ({
                IconData icon,
                String label,
                String hint,
                VoidCallback onTap,
              })
            >[
              (
                icon: Icons.queue_music_rounded,
                label: 'Listas',
                hint: 'Colecciones y mezclas',
                onTap: onOpenPlaylists,
              ),
              (
                icon: Icons.radio_rounded,
                label: 'Radio',
                hint: 'Emisoras en directo',
                onTap: onOpenRadio,
              ),
              if (onOpenStreaming != null)
                (
                  icon: Icons.language_rounded,
                  label: 'Streaming',
                  hint: 'YouTube Music, Spotify y más',
                  onTap: onOpenStreaming!,
                ),
              (
                icon: Icons.insights_rounded,
                label: 'Estadísticas',
                hint: 'Historial y lo que más suena',
                onTap: onOpenStats,
              ),
              (
                icon: Icons.tune_rounded,
                label: 'Ajustes',
                hint: 'Reproductor, tema, audio',
                onTap: onOpenSettings,
              ),
            ];
        return Scaffold(
          backgroundColor: Colors.transparent,
          body: ChAmbient(
            palette: palette,
            child: SafeArea(
              bottom: false,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 34),
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      CyberHexMark(palette: palette, size: 62),
                      const SizedBox(width: ChSpace.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(
                              'TU PERFIL',
                              style: chEyebrow(
                                palette,
                                size: 9.5,
                                color: palette.accent,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'CyberHex',
                              style: chTitle(palette, size: 26),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Tu música, en tu máquina',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: palette.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: ChSpace.xl),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: _StatCard(
                          palette: palette,
                          label: 'PISTAS',
                          value: '$tracks',
                        ),
                      ),
                      const SizedBox(width: ChSpace.sm),
                      Expanded(
                        child: _StatCard(
                          palette: palette,
                          label: 'REPRODUCCIONES',
                          value: '${stats.totalPlays}',
                        ),
                      ),
                      const SizedBox(width: ChSpace.sm),
                      Expanded(
                        child: _StatCard(
                          palette: palette,
                          label: 'HORAS',
                          value: hours >= 10
                              ? hours.toStringAsFixed(0)
                              : hours.toStringAsFixed(1),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: ChSpace.xl),
                  ChSectionHeader('Tu espacio', palette: palette),
                  const SizedBox(height: ChSpace.md),
                  ChGlass(
                    radius: ChRadius.lg,
                    padding: EdgeInsets.zero,
                    blur: 12,
                    elevated: false,
                    child: Column(
                      children: <Widget>[
                        for (var i = 0; i < items.length; i++) ...<Widget>[
                          if (i > 0)
                            ChHairline(
                              palette: palette,
                              indent: 64,
                              opacity: 0.22,
                            ),
                          _ProfileRow(
                            palette: palette,
                            icon: items[i].icon,
                            label: items[i].label,
                            hint: items[i].hint,
                            onTap: items[i].onTap,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: ChSpace.xl),
                  ChSectionHeader(
                    'Motor nativo',
                    palette: palette,
                    count: null,
                  ),
                  const SizedBox(height: ChSpace.md),
                  ChGlass(
                    radius: ChRadius.lg,
                    blur: 10,
                    elevated: false,
                    child: Row(
                      children: <Widget>[
                        ChHexBadge(
                          icon: Icons.memory_rounded,
                          palette: palette,
                          size: 40,
                        ),
                        const SizedBox(width: ChSpace.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(
                                '48 kHz · 24 bit',
                                style: chMono(
                                  palette,
                                  size: 12,
                                  color: palette.foreground,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'FLAC · WAV · MP3 · OGG · OPUS',
                                style: chMono(palette, size: 9),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.palette,
    required this.label,
    required this.value,
  });

  final CyberHexPalette palette;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(ChRadius.lg),
        gradient: ChGradient.accentCard(palette, strength: 0.18),
        border: Border.all(color: palette.foreground.withValues(alpha: 0.07)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: chTitle(palette, size: 22, color: palette.accent),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: chEyebrow(palette, size: 7.5),
          ),
        ],
      ),
    );
  }
}

class _ProfileRow extends StatelessWidget {
  const _ProfileRow({
    required this.palette,
    required this.icon,
    required this.label,
    required this.hint,
    required this.onTap,
  });

  final CyberHexPalette palette;
  final IconData icon;
  final String label;
  final String hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
        child: Row(
          children: <Widget>[
            ChHexBadge(icon: icon, palette: palette, size: 36),
            const SizedBox(width: ChSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: palette.foreground,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    hint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: palette.muted),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: palette.muted,
            ),
          ],
        ),
      ),
    );
  }
}
