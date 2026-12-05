import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/library_refresh.dart';
import '../core/text_search.dart';
import '../core/video_extractor.dart';
import '../theme.dart';
import 'design/ch_ambient.dart';
import 'kit/ch_kit.dart';

/// Selector para sacar la música (pista de audio) de los vídeos del teléfono.
///
/// El usuario marca los que quiera; cada uno se copia a un `.m4a` en la carpeta
/// de música y la biblioteca se refresca sola. El vídeo original no se toca.
class VideoExtractorPage extends StatefulWidget {
  const VideoExtractorPage({
    super.key,
    required this.outputDirectory,
    this.extractor,
  });

  /// Carpeta donde dejar los `.m4a` extraídos.
  final String outputDirectory;

  /// Inyectable: las pruebas usan un doble sin tocar Android.
  final VideoExtractor? extractor;

  @override
  State<VideoExtractorPage> createState() => _VideoExtractorPageState();
}

class _VideoExtractorPageState extends State<VideoExtractorPage> {
  late final VideoExtractor _extractor =
      widget.extractor ?? const VideoExtractor();
  final TextEditingController _filter = TextEditingController();

  List<VideoFile> _videos = const <VideoFile>[];
  final Set<String> _selected = <String>{};
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _status;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!_extractor.isSupported) {
      setState(() {
        _loading = false;
        _error = 'Extraer audio de vídeos solo está disponible en Android.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final videos = await _extractor.list(outputDir: widget.outputDirectory);
    if (!mounted) return;
    setState(() {
      _videos = videos;
      _loading = false;
    });
  }

  List<VideoFile> get _visible {
    final query = normalizeForSearch(_filter.text);
    if (query.isEmpty) return _videos;
    return <VideoFile>[
      for (final video in _videos)
        if (normalizeForSearch(
          '${video.name} ${video.folder}',
        ).contains(query))
          video,
    ];
  }

  Future<void> _extractSelected() async {
    if (_selected.isEmpty || _busy) return;
    final chosen = <VideoFile>[
      for (final video in _videos)
        if (_selected.contains(video.source)) video,
    ];
    if (chosen.isEmpty) return;
    setState(() {
      _busy = true;
      _status = 'Preparando…';
    });
    var ok = 0;
    String? firstError;
    for (var index = 0; index < chosen.length; index++) {
      if (!mounted) return;
      setState(
        () => _status =
            'Extrayendo ${index + 1}/${chosen.length}: ${chosen[index].name}',
      );
      final result = await _extractor.extract(
        video: chosen[index],
        outputDir: widget.outputDirectory,
      );
      if (result.ok) {
        ok++;
      } else {
        firstError ??= result.error;
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = null;
      _selected.clear();
    });
    if (ok > 0) requestLibraryRefresh();
    await _load();
    if (!mounted) return;
    final failed = chosen.length - ok;
    final message = ok == 0
        ? 'No se pudo extraer ningún audio. ${firstError ?? ''}'.trim()
        : '$ok audio${ok == 1 ? '' : 's'} en ${widget.outputDirectory}'
              '${failed == 0 ? '.' : '. $failed fallaron: ${firstError ?? ''}'}';
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _toggle(VideoFile video, bool? value) {
    setState(() {
      if (value == true) {
        _selected.add(video.source);
      } else {
        _selected.remove(video.source);
      }
    });
  }

  void _selectVisible(bool selected) {
    setState(() {
      if (selected) {
        for (final video in _visible) {
          _selected.add(video.source);
        }
      } else {
        _selected.clear();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = paletteOf(context);
    return ChPageScaffold(
      eyebrow: 'CyberHex · vídeos',
      title: 'Extraer música',
      subtitle: 'Copia el audio de un vídeo a .m4a, sin recodificar',
      maxWidth: 820,
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: _filter,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: 'Filtrar por nombre o carpeta',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: _filter.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Limpiar',
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: () {
                                _filter.clear();
                                setState(() {});
                              },
                            ),
                    ),
                  ),
                ),
                const SizedBox(width: ChSpace.sm),
                TextButton(
                  onPressed: _busy ? null : () => _selectVisible(true),
                  child: const Text('Todos'),
                ),
              ],
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                _error!,
                style: TextStyle(fontSize: 12.5, color: palette.error),
              ),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _visible.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        _videos.isEmpty
                            ? 'No encontré vídeos en el teléfono.'
                            : 'Ningún vídeo coincide con el filtro.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: palette.muted),
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    itemCount: _visible.length,
                    itemBuilder: (context, index) {
                      final video = _visible[index];
                      final selected = _selected.contains(video.source);
                      return CheckboxListTile(
                        value: selected,
                        onChanged: _busy ? null : (value) => _toggle(video, value),
                        activeColor: palette.accent,
                        controlAffinity: ListTileControlAffinity.leading,
                        secondary: Icon(
                          Icons.movie_rounded,
                          color: palette.muted,
                        ),
                        title: Text(
                          video.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13.5),
                        ),
                        subtitle: Text(
                          <String>[
                            _duration(video.durationMs),
                            _shortFolder(video.folder),
                            if (video.extracted) 'ya extraído',
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: palette.muted),
                        ),
                      );
                    },
                  ),
          ),
          _bottomBar(palette),
        ],
      ),
    );
  }

  Widget _bottomBar(CyberHexPalette palette) {
    final count = _selected.length;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        decoration: BoxDecoration(
          color: palette.surfaceHigh.withValues(alpha: 0.55),
          border: Border(
            top: BorderSide(color: palette.accent.withValues(alpha: 0.18)),
          ),
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                _busy
                    ? (_status ?? 'Extrayendo…')
                    : count == 0
                    ? 'Elige uno o varios vídeos'
                    : '$count seleccionado${count == 1 ? '' : 's'}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: palette.muted),
              ),
            ),
            const SizedBox(width: ChSpace.sm),
            FilledButton.icon(
              onPressed: count == 0 || _busy ? null : _extractSelected,
              icon: _busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.music_note_rounded, size: 18),
              label: Text(
                count == 0 ? 'Extraer' : 'Extraer $count',
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _duration(int milliseconds) {
    if (milliseconds <= 0) return 'duración desconocida';
    final total = milliseconds ~/ 1000;
    final minutes = total ~/ 60;
    final seconds = total % 60;
    if (minutes >= 60) {
      return '${minutes ~/ 60} h ${minutes % 60} min';
    }
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  static String _shortFolder(String folder) {
    final parts = <String>[
      for (final part in folder.replaceAll('\\', '/').split('/'))
        if (part.isNotEmpty) part,
    ];
    if (parts.isEmpty) return 'almacenamiento';
    final from = parts.length > 2 ? parts.length - 2 : 0;
    return parts.sublist(from).join('/');
  }
}
