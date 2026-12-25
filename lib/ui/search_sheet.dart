import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/library_search.dart';
import '../core/player_controller.dart';
import '../core/stats_store.dart';
import '../theme.dart';
import 'design/ch_ambient.dart';
import 'downloader_page.dart';
import 'kit/ch_kit.dart';

/// Búsqueda global: biblioteca escaneada e historial en una sola lista, con
/// reproducción directa al tocar un resultado.
///
/// Escucha al controlador y a las estadísticas por su cuenta, así que si la
/// biblioteca termina de escanearse con la hoja abierta los resultados se
/// actualizan solos. No guarda estado propio más allá del texto escrito.
///
/// El mismo contenido sirve de hoja ([SearchSheet.show]) y de pestaña
/// ([SearchPage]); en la pestaña no se cierra al reproducir.
class SearchSheet extends StatefulWidget {
  const SearchSheet({
    super.key,
    required this.controller,
    required this.stats,
    this.embedded = false,
  });

  final PlayerController controller;
  final StatsStore stats;

  /// Dentro de una pestaña no hay hoja que cerrar ni teclado que abrir solo.
  final bool embedded;

  /// Abre la hoja desde abajo, ocupando como mucho el 86 % de la pantalla.
  static Future<void> show(
    BuildContext context, {
    required PlayerController controller,
    required StatsStore stats,
  }) {
    final palette = paletteOf(context);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: palette.surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(ChRadius.lg)),
      ),
      builder: (_) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: FractionallySizedBox(
          heightFactor: 0.86,
          child: SearchSheet(controller: controller, stats: stats),
        ),
      ),
    );
  }

  @override
  State<SearchSheet> createState() => _SearchSheetState();
}

/// Pestaña de búsqueda: el mismo buscador global, a pantalla completa.
class SearchPage extends StatelessWidget {
  const SearchPage({super.key, required this.controller, required this.stats});

  final PlayerController controller;
  final StatsStore stats;

  @override
  Widget build(BuildContext context) {
    final palette = paletteOf(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ChAmbient(
        palette: palette,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, ChSpace.md, 0, 0),
            child: SearchSheet(
              controller: controller,
              stats: stats,
              embedded: true,
            ),
          ),
        ),
      ),
    );
  }
}

class _SearchSheetState extends State<SearchSheet> {
  final TextEditingController _query = TextEditingController();
  final FocusNode _focus = FocusNode();
  List<SearchHit>? _hitsCache;
  String _hitsQuery = '';
  Object? _hitsLibrary;
  int _hitsHistoryLen = -1;
  String _hitsHistoryFirst = '';

  List<SearchHit> _hits() {
    final library = widget.controller.libraryTracks;
    final history = widget.stats.history;
    final query = _query.text;
    final first = history.isEmpty
        ? ''
        : '${history.first.path}@${history.first.started}';
    final cached = _hitsCache;
    if (cached != null &&
        _hitsQuery == query &&
        identical(_hitsLibrary, library) &&
        _hitsHistoryLen == history.length &&
        _hitsHistoryFirst == first) {
      return cached;
    }
    final hits = searchHits(query: query, library: library, history: history);
    _hitsCache = hits;
    _hitsQuery = query;
    _hitsLibrary = library;
    _hitsHistoryLen = history.length;
    _hitsHistoryFirst = first;
    return hits;
  }

  @override
  void dispose() {
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = paletteOf(context);
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        widget.controller,
        widget.stats,
      ]),
      builder: (context, _) {
        final hits = _hits();
        final emptyLibrary =
            widget.controller.libraryTracks.isEmpty &&
            widget.stats.history.isEmpty;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                ChSpace.lg,
                0,
                ChSpace.lg,
                ChSpace.md,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      ChHexBadge(
                        icon: Icons.manage_search_rounded,
                        palette: palette,
                        size: 38,
                      ),
                      const SizedBox(width: ChSpace.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Buscar', style: chTitle(palette, size: 16.5)),
                            const SizedBox(height: 1),
                            Text(
                              emptyLibrary
                                  ? 'Tu biblioteca e historial'
                                  : '${hits.length} '
                                        '${hits.length == 1 ? 'resultado' : 'resultados'}',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: hits.isEmpty && !emptyLibrary
                                    ? palette.muted
                                    : palette.accent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: ChSpace.md),
                  TextField(
                    controller: _query,
                    focusNode: _focus,
                    autofocus: !widget.embedded,
                    textInputAction: TextInputAction.search,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) {
                      if (hits.isNotEmpty) unawaited(_play(hits, 0));
                    },
                    decoration: InputDecoration(
                      hintText: 'Busca en tu biblioteca e historial',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: _query.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Limpiar',
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: () {
                                _query.clear();
                                setState(() {});
                                _focus.requestFocus();
                              },
                            ),
                    ),
                  ),
                  if (_query.text.trim().isNotEmpty) ...[
                    const SizedBox(height: ChSpace.sm),
                    _DownloadBestButton(
                      palette: palette,
                      onTap: () => _downloadBest(_query.text.trim()),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: emptyLibrary
                  ? ChEmptyState(
                      palette: palette,
                      icon: Icons.manage_search_rounded,
                      title: 'Nada que buscar todavía',
                      message:
                          'Escanea una carpeta en la Biblioteca y aquí podrás '
                          'encontrar cualquier pista al instante.',
                    )
                  : hits.isEmpty
                  ? ChEmptyState(
                      palette: palette,
                      icon: Icons.search_off_rounded,
                      title: 'Sin resultados',
                      message: 'Ninguna pista coincide con «${_query.text}».',
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(
                        ChSpace.md,
                        0,
                        ChSpace.md,
                        ChSpace.lg,
                      ),
                      itemCount: hits.length,
                      separatorBuilder: (_, _) =>
                          ChHairline(palette: palette, indent: 58),
                      itemBuilder: (context, index) => _HitTile(
                        hit: hits[index],
                        palette: palette,
                        onTap: () => unawaited(_play(hits, index)),
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _play(List<SearchHit> hits, int index) async {
    chHaptic();
    final error = await widget.controller.playList(<String>[
      for (final hit in hits) hit.path,
    ], index);
    if (!mounted) return;
    if (error == null) {
      if (!widget.embedded) Navigator.of(context).pop();
      return;
    }
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('No se pudo reproducir: $error')));
  }

  /// Abre las descargas con la consulta y baja en un paso la mejor copia con
  /// portada y letra. La biblioteca se refresca sola al terminar.
  Future<void> _downloadBest(String query) async {
    chHaptic();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DownloaderPage(
          controller: widget.controller,
          initialQuery: query,
          autoBest: true,
        ),
      ),
    );
    if (mounted && !widget.embedded) Navigator.of(context).pop();
  }
}

/// Botón para buscar y descargar en un solo paso.
class _DownloadBestButton extends StatelessWidget {
  const _DownloadBestButton({required this.palette, required this.onTap});

  final CyberHexPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChPressable(
      onTap: onTap,
      radius: ChRadius.md,
      semanticLabel: 'Descargar la mejor versión',
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: ChSpace.md,
          vertical: 11,
        ),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(ChRadius.md),
          color: palette.surfaceHigh,
          border: Border.all(color: palette.border),
        ),
        child: Row(
          children: <Widget>[
            Icon(Icons.download_rounded, size: 18, color: palette.accent),
            const SizedBox(width: ChSpace.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    'Descargar la mejor versión',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: palette.foreground,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    'La original en mejor calidad, con portada y letra',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: palette.muted),
                  ),
                ],
              ),
            ),
            Icon(Icons.arrow_forward_rounded, size: 18, color: palette.muted),
          ],
        ),
      ),
    );
  }
}

class _HitTile extends StatelessWidget {
  const _HitTile({
    required this.hit,
    required this.palette,
    required this.onTap,
  });

  final SearchHit hit;
  final CyberHexPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChPressable(
      onTap: onTap,
      radius: ChRadius.md,
      semanticLabel: 'Reproducir ${hit.title}',
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: ChSpace.xs,
          vertical: ChSpace.sm + 1,
        ),
        child: Row(
          children: [
            ChCoverThumb(seed: hit.seed, palette: palette, size: 42),
            const SizedBox(width: ChSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hit.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: chTitle(palette, size: 13.5),
                  ),
                  if (hit.subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      hit.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: palette.muted),
                    ),
                  ],
                  if (hit.original.isNotEmpty) ...[
                    const SizedBox(height: 1),
                    Text(
                      hit.original,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: chMono(palette, size: 9),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: ChSpace.sm),
            Icon(
              hit.recent ? Icons.history_rounded : Icons.play_arrow_rounded,
              size: 20,
              color: hit.recent ? palette.muted : palette.accent,
            ),
          ],
        ),
      ),
    );
  }
}
