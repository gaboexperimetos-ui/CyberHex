import 'package:material_ui/material_ui.dart';

import '../core/services/external_platforms.dart';
import '../theme.dart';
import 'kit/ch_kit.dart';

/// Hub de plataformas externas: busca en la app o web oficial de cada servicio.
///
/// No reproduce su audio (va protegido y sus términos no lo permiten); abre la
/// búsqueda con [openExternalUrl]. En Android, un enlace `https` abre la app
/// instalada cuando el sistema la reconoce y, si no, el navegador.
class PlatformsPage extends StatefulWidget {
  const PlatformsPage({super.key, this.initialQuery = '', this.opener});

  /// Consulta de arranque (por ejemplo, la pista que está sonando).
  final String initialQuery;

  /// Abridor inyectable para pruebas; por defecto usa el del sistema.
  final ExternalUrlOpener? opener;

  /// Abre el hub con la pista actual ya escrita en el buscador.
  static Future<void> show(
    BuildContext context, {
    String initialQuery = '',
    ExternalUrlOpener? opener,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            PlatformsPage(initialQuery: initialQuery, opener: opener),
      ),
    );
  }

  @override
  State<PlatformsPage> createState() => _PlatformsPageState();
}

class _PlatformsPageState extends State<PlatformsPage> {
  late final TextEditingController _query = TextEditingController(
    text: widget.initialQuery,
  );

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _open(ExternalPlatform platform) async {
    final uri = externalSearchUri(platform, _query.text);
    final opened = await openExternalUrl(uri, opener: widget.opener);
    if (!mounted) return;
    if (!opened) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'No se pudo abrir ${platform.label}. Revisa que haya un navegador.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = paletteOf(context);
    final query = _query.text.trim();
    return Scaffold(
      backgroundColor: palette.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: palette.foreground,
        title: Text('Plataformas', style: chTitle(palette, size: 18)),
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
            child: TextField(
              controller: _query,
              textInputAction: TextInputAction.search,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) {
                final first = ExternalPlatform.values.first;
                _open(first);
              },
              decoration: InputDecoration(
                hintText: 'Canción o artista',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Borrar',
                        onPressed: () {
                          _query.clear();
                          setState(() {});
                        },
                        icon: const Icon(Icons.close_rounded),
                      ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
            child: Text(
              'CyberHex abre la búsqueda en la app oficial. Su audio no se '
              'extrae ni se descifra: eso lo reproduce cada servicio en su '
              'propio reproductor.',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.35,
                color: palette.muted,
              ),
            ),
          ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(10, 2, 10, 24),
              itemCount: ExternalPlatform.values.length,
              separatorBuilder: (_, _) => const SizedBox(height: 4),
              itemBuilder: (context, index) {
                final platform = ExternalPlatform.values[index];
                return ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  tileColor: palette.surfaceHigh,
                  leading: Icon(_iconFor(platform), color: palette.accent),
                  title: Text(
                    platform.label,
                    style: TextStyle(fontSize: 13.5, color: palette.foreground),
                  ),
                  subtitle: Text(
                    query.isEmpty
                        ? 'Abrir la búsqueda'
                        : 'Buscar «$query» en ${platform.label}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: palette.muted),
                  ),
                  trailing: Icon(
                    Icons.open_in_new_rounded,
                    size: 18,
                    color: palette.muted,
                  ),
                  onTap: () => _open(platform),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  static IconData _iconFor(ExternalPlatform platform) => switch (platform) {
    ExternalPlatform.spotify => Icons.graphic_eq_rounded,
    ExternalPlatform.youtubeMusic => Icons.play_circle_fill_rounded,
    ExternalPlatform.youtube => Icons.smart_display_rounded,
    ExternalPlatform.appleMusic => Icons.music_note_rounded,
    ExternalPlatform.deezer => Icons.equalizer_rounded,
    ExternalPlatform.tidal => Icons.waves_rounded,
    ExternalPlatform.soundcloud => Icons.cloud_rounded,
    ExternalPlatform.amazonMusic => Icons.shopping_bag_rounded,
    ExternalPlatform.qobuz => Icons.album_rounded,
    ExternalPlatform.bandcamp => Icons.storefront_rounded,
    ExternalPlatform.audiomack => Icons.headphones_rounded,
    ExternalPlatform.mixcloud => Icons.mic_external_on_rounded,
    ExternalPlatform.pandora => Icons.radio_rounded,
    ExternalPlatform.iheart => Icons.favorite_rounded,
    ExternalPlatform.tunein => Icons.podcasts_rounded,
  };
}
