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
        final spaceCard = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            ChSectionHeader('Tu espacio', palette: palette),
            const SizedBox(height: ChSpace.md),
            LayoutBuilder(
              builder: (context, constraints) {
                final tileWidth = (constraints.maxWidth - ChSpace.sm) / 2;
                return Wrap(
                  spacing: ChSpace.sm,
                  runSpacing: ChSpace.sm,
                  children: <Widget>[
                    for (final item in items)
                      SizedBox(
                        width: tileWidth,
                        child: _ProfileTile(
                          palette: palette,
                          icon: item.icon,
                          label: item.label,
                          hint: item.hint,
                          onTap: item.onTap,
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        );
        final engineCard = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            ChSectionHeader('Motor nativo', palette: palette, count: null),
            const SizedBox(height: ChSpace.md),
            ChGlass(
              radius: ChRadius.lg,
              blur: 10,
              elevated: false,
              child: Row(
                children: <Widget>[
                  Icon(Icons.memory_rounded, size: 26, color: palette.accent),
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
        );
        return Scaffold(
          backgroundColor: Colors.transparent,
          body: ChAmbient(
            palette: palette,
            child: SafeArea(
              bottom: false,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 820;
                  final pad = wide ? 28.0 : 18.0;
                  return ListView(
                    padding: EdgeInsets.fromLTRB(pad, 18, pad, 34),
                    children: <Widget>[
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1080),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              Row(
                                children: <Widget>[
                                  CyberHexMark(palette: palette, size: 70),
                                  const SizedBox(width: ChSpace.lg),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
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
                                          style: chTitle(palette, size: 30),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Tu música, en tu máquina',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12.5,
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
                              if (wide)
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Expanded(
                                      flex: 6,
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: <Widget>[spaceCard],
                                      ),
                                    ),
                                    const SizedBox(width: ChSpace.xl),
                                    Expanded(
                                      flex: 4,
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: <Widget>[engineCard],
                                      ),
                                    ),
                                  ],
                                )
                              else ...<Widget>[
                                spaceCard,
                                const SizedBox(height: ChSpace.xl),
                                engineCard,
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                },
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
        color: palette.surface,
        border: Border.all(color: palette.border),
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

class _ProfileTile extends StatelessWidget {
  const _ProfileTile({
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
    return ChPressable(
      onTap: onTap,
      radius: ChRadius.lg,
      semanticLabel: label,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(ChRadius.lg),
          color: palette.surface,
          border: Border.all(color: palette.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(icon, size: 22, color: palette.accent),
                const Spacer(),
                Icon(
                  Icons.arrow_outward_rounded,
                  size: 15,
                  color: palette.muted,
                ),
              ],
            ),
            const SizedBox(height: 12),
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
            const SizedBox(height: 2),
            Text(
              hint,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10.5, color: palette.muted),
            ),
          ],
        ),
      ),
    );
  }
}
