import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../core/audio_downloader.dart';
import '../core/library_root_store.dart';
import '../core/onboarding_store.dart';
import '../core/player_controller.dart';
import '../core/session_store.dart';
import '../theme.dart';
import 'design/ch_ambient.dart';
import 'kit/ch_kit.dart';

/// Un gusto musical y la consulta que se manda a Internet Archive.
class _Genre {
  const _Genre(this.label, this.query, this.icon);

  final String label;
  final String query;
  final IconData icon;
}

const List<_Genre> _genres = <_Genre>[
  _Genre('Rock', 'rock', Icons.electric_bolt_rounded),
  _Genre('Pop', 'pop', Icons.star_rounded),
  _Genre('Jazz', 'jazz', Icons.piano_rounded),
  _Genre('Blues', 'blues', Icons.nightlife_rounded),
  _Genre('Clásica', 'classical', Icons.music_note_rounded),
  _Genre('Electrónica', 'electronic', Icons.graphic_eq_rounded),
  _Genre('Hip hop', 'hip hop', Icons.mic_rounded),
  _Genre('Reggae', 'reggae', Icons.wb_sunny_rounded),
  _Genre('Folk', 'folk', Icons.forest_rounded),
  _Genre('Metal', 'metal', Icons.whatshot_rounded),
  _Genre('Funk', 'funk', Icons.album_rounded),
  _Genre('Latina', 'latin', Icons.local_fire_department_rounded),
  _Genre('Country', 'country', Icons.landscape_rounded),
  _Genre('Ambient', 'ambient', Icons.air_rounded),
];

enum _Step { tastes, loading, confirm, downloading, done, error }

/// Onboarding de primer arranque: pregunta qué música le gusta, propone diez
/// canciones con su nombre y las descarga tras confirmar.
///
/// Todo el flujo vive en una sola pantalla para que se pueda cerrar de un
/// vistazo: gustos → propuesta → descarga. Si no hay red, deja seguir sin
/// descargar en vez de bloquear la app.
class OnboardingPage extends StatefulWidget {
  const OnboardingPage({
    super.key,
    required this.controller,
    required this.onDone,
    this.store,
    this.downloader,
    this.downloadDirectory,
  });

  final PlayerController controller;
  final VoidCallback onDone;
  final OnboardingStore? store;

  /// Inyectable para pruebas: un cliente HTTP contra un servidor local.
  final AudioDownloader? downloader;

  /// Carpeta donde dejar las canciones. Por defecto, la música compartida.
  final String? downloadDirectory;

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  late final OnboardingStore _store = widget.store ?? OnboardingStore();
  late final AudioDownloader _downloader =
      widget.downloader ?? AudioDownloader();

  late final String _directory = _resolveDirectory();

  final Set<String> _selected = <String>{};
  _Step _step = _Step.tastes;
  List<ArchivePick> _picks = const <ArchivePick>[];
  final Set<int> _chosen = <int>{};
  String? _message;
  int _downloaded = 0;
  int _current = 0;
  String _currentName = '';
  DownloadProgress? _progress;

  @override
  void initState() {
    super.initState();
    _downloader.directory = _directory;
  }

  @override
  void dispose() {
    if (widget.downloader == null) _downloader.close();
    super.dispose();
  }

  /// Prefiere la música compartida; si el permiso de almacenamiento aún no
  /// está concedido, cae al directorio privado de la app (siempre escribible).
  String _resolveDirectory() {
    final explicit = widget.downloadDirectory;
    if (explicit != null && explicit.isNotEmpty) return explicit;
    final music = StorageDirectory.musicDirectory;
    try {
      music.createSync(recursive: true);
      final probe = File('${music.path}/.cyberhex_write');
      probe.writeAsStringSync('');
      probe.deleteSync();
      return music.path;
    } catch (_) {
      return StorageDirectory.current.path;
    }
  }

  /// Nombre único y legible: «Artista - Canción.ext».
  String _fileName(ArchivePick pick) {
    final name = pick.candidate.name;
    final dot = name.lastIndexOf('.');
    final extension = dot > 0 ? name.substring(dot) : '.mp3';
    final base = AudioDownloader.sanitize('${pick.artist} - ${pick.songName}');
    return '$base$extension';
  }

  List<String> get _queries => <String>[
    for (final genre in _genres)
      if (_selected.contains(genre.label)) genre.query,
  ];

  Future<void> _suggest() async {
    if (_selected.isEmpty) {
      setState(() => _message = 'Elige al menos un gusto.');
      return;
    }
    setState(() {
      _step = _Step.loading;
      _message = null;
      _picks = const <ArchivePick>[];
      _chosen.clear();
    });
    final picks = await _downloader.suggest(_queries);
    if (!mounted) return;
    if (picks.isEmpty) {
      setState(() {
        _step = _Step.error;
        _message =
            'No se pudieron traer canciones. Revisa la conexión e inténtalo '
            'de nuevo, o entra sin descargar.';
      });
      return;
    }
    setState(() {
      _step = _Step.confirm;
      _picks = picks;
      _chosen.addAll(List<int>.generate(picks.length, (index) => index));
    });
  }

  Future<void> _downloadChosen() async {
    final picks = <ArchivePick>[
      for (var i = 0; i < _picks.length; i++)
        if (_chosen.contains(i)) _picks[i],
    ];
    if (picks.isEmpty) {
      setState(() => _message = 'Marca al menos una canción.');
      return;
    }
    setState(() {
      _step = _Step.downloading;
      _message = null;
      _downloaded = 0;
      _current = 0;
      _progress = null;
    });
    for (var i = 0; i < picks.length; i++) {
      if (!mounted) return;
      setState(() {
        _current = i;
        _currentName = picks[i].songName;
        _progress = null;
      });
      final file = await _downloader.download(
        picks[i].candidate,
        directory: _directory,
        fileName: _fileName(picks[i]),
        onProgress: (progress) {
          if (mounted) setState(() => _progress = progress);
        },
      );
      if (file != null) {
        await _downloader.applyTags(
          file,
          DownloadTags(
            title: picks[i].songName,
            artist: picks[i].artist,
            album: picks[i].item.title,
            year: picks[i].item.year,
          ),
        );
        _downloaded++;
      }
    }
    if (!mounted) return;
    await _persistLibraryRoot();
    await _store.save(
      genres: <String>[
        for (final genre in _genres)
          if (_selected.contains(genre.label)) genre.label,
      ],
    );
    if (!mounted) return;
    setState(() {
      _step = _Step.done;
      _progress = null;
    });
  }

  /// Si el usuario nunca escaneó nada, deja la carpeta de descargas como raíz
  /// de la biblioteca para que las canciones aparezcan al entrar.
  Future<void> _persistLibraryRoot() async {
    // Con una carpeta inyectada (pruebas) no se toca el índice real.
    if (widget.downloadDirectory != null) return;
    try {
      final roots = LibraryRootStore();
      final existing = await roots.load();
      if (existing == null || existing.isEmpty) {
        await roots.save(_directory);
      }
    } catch (_) {
      // Sin permiso para escribir el índice: la biblioteca escaneará igual.
    }
  }

  Future<void> _skip() async {
    await _store.save(
      genres: <String>[
        for (final genre in _genres)
          if (_selected.contains(genre.label)) genre.label,
      ],
    );
    if (mounted) widget.onDone();
  }

  void _toggle(int index) {
    setState(() {
      if (!_chosen.add(index)) _chosen.remove(index);
      _message = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = paletteOf(context);
    return ChPageScaffold(
      eyebrow: 'CyberHex · bienvenida',
      title: _title,
      subtitle: _subtitle,
      maxWidth: 760,
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 260),
        child: _buildStep(palette),
      ),
    );
  }

  String get _title {
    switch (_step) {
      case _Step.tastes:
        return '¿Qué música te gusta?';
      case _Step.loading:
        return 'Buscando canciones';
      case _Step.confirm:
        return _picks.length == 1
            ? 'Tu canción'
            : 'Tus ${_picks.length} canciones';
      case _Step.downloading:
        return 'Descargando';
      case _Step.done:
        return 'Todo listo';
      case _Step.error:
        return 'Sin conexión';
    }
  }

  String get _subtitle {
    switch (_step) {
      case _Step.tastes:
        return 'Elige uno o varios estilos y prepararemos una muestra gratis.';
      case _Step.loading:
        return 'Un momento: rastreando Internet Archive.';
      case _Step.confirm:
        return 'Quita las que no quieras y confirma para bajarlas.';
      case _Step.downloading:
        return 'No cierres la app hasta que termine.';
      case _Step.done:
        return 'Ya puedes escuchar tu música.';
      case _Step.error:
        return 'Puedes reintentar o entrar sin descargar.';
    }
  }

  Widget _buildStep(CyberHexPalette palette) {
    switch (_step) {
      case _Step.tastes:
        return _buildTastes(palette);
      case _Step.loading:
        return _buildLoading(palette);
      case _Step.confirm:
        return _buildConfirm(palette);
      case _Step.downloading:
        return _buildDownloading(palette);
      case _Step.done:
        return _buildDone(palette);
      case _Step.error:
        return _buildError(palette);
    }
  }

  Widget _buildTastes(CyberHexPalette palette) {
    return ListView(
      key: const ValueKey<String>('tastes'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            for (final genre in _genres)
              _GenreChip(
                genre: genre,
                selected: _selected.contains(genre.label),
                palette: palette,
                onTap: () {
                  setState(() {
                    if (!_selected.add(genre.label)) {
                      _selected.remove(genre.label);
                    }
                    _message = null;
                  });
                },
              ),
          ],
        ),
        const SizedBox(height: 22),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              _message!,
              style: TextStyle(fontSize: 12, color: palette.error),
            ),
          ),
        FilledButton.icon(
          onPressed: _selected.isEmpty ? null : _suggest,
          icon: const Icon(Icons.auto_awesome_rounded, size: 18),
          label: const Text('Buscar mis canciones'),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: _skip,
          child: const Text('Entrar sin descargar'),
        ),
      ],
    );
  }

  Widget _buildLoading(CyberHexPalette palette) {
    return Center(
      key: const ValueKey<String>('loading'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
          Text(
            'Buscando en Internet Archive…',
            style: TextStyle(fontSize: 13, color: palette.muted),
          ),
        ],
      ),
    );
  }

  Widget _buildConfirm(CyberHexPalette palette) {
    return Column(
      key: const ValueKey<String>('confirm'),
      children: <Widget>[
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            itemCount: _picks.length,
            itemBuilder: (context, index) {
              final pick = _picks[index];
              final checked = _chosen.contains(index);
              return ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Checkbox(
                  value: checked,
                  onChanged: (_) => _toggle(index),
                ),
                title: Text(
                  pick.songName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: chTitle(palette, size: 14),
                ),
                subtitle: Text(
                  pick.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: palette.muted),
                ),
                trailing: Text(
                  pick.candidate.format,
                  style: chMono(palette, size: 9.5, color: palette.muted),
                ),
                onTap: () => _toggle(index),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    _message!,
                    style: TextStyle(fontSize: 12, color: palette.error),
                  ),
                ),
              FilledButton.icon(
                onPressed: _chosen.isEmpty ? null : _downloadChosen,
                icon: const Icon(Icons.download_rounded, size: 18),
                label: Text(
                  'Descargar ${_chosen.length} '
                  '${_chosen.length == 1 ? 'canción' : 'canciones'}',
                ),
              ),
              TextButton(
                onPressed: () => setState(() => _step = _Step.tastes),
                child: const Text('Cambiar gustos'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDownloading(CyberHexPalette palette) {
    final total = _chosen.length;
    final fraction = _progress?.fraction;
    return Center(
      key: const ValueKey<String>('downloading'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              '${_current + 1} de $total',
              textAlign: TextAlign.center,
              style: chMono(palette, size: 11, color: palette.muted),
            ),
            const SizedBox(height: 8),
            Text(
              _currentName,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: chTitle(palette, size: 17),
            ),
            const SizedBox(height: 14),
            LinearProgressIndicator(
              value: fraction,
              minHeight: 6,
              backgroundColor: palette.surfaceHigh,
              color: palette.accent,
            ),
            const SizedBox(height: 8),
            Text(
              fraction == null
                  ? 'Preparando…'
                  : '${(fraction * 100).round()} %',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: palette.muted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDone(CyberHexPalette palette) {
    return Center(
      key: const ValueKey<String>('done'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ChHexBadge(
              icon: Icons.check_rounded,
              palette: palette,
              size: 72,
            ),
            const SizedBox(height: 16),
            Text(
              _downloaded > 0
                  ? 'Se descargaron $_downloaded '
                        '${_downloaded == 1 ? 'canción' : 'canciones'}.'
                  : 'No se descargó ninguna, pero puedes empezar igual.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: palette.muted),
            ),
            const SizedBox(height: 22),
            FilledButton.icon(
              onPressed: widget.onDone,
              icon: const Icon(Icons.play_arrow_rounded, size: 18),
              label: const Text('Entrar a CyberHex'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildError(CyberHexPalette palette) {
    return Center(
      key: const ValueKey<String>('error'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ChHexBadge(
              icon: Icons.cloud_off_rounded,
              palette: palette,
              size: 72,
              color: palette.muted,
            ),
            const SizedBox(height: 16),
            Text(
              _message ?? 'No se pudo conectar.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: palette.muted),
            ),
            const SizedBox(height: 22),
            FilledButton.icon(
              onPressed: _suggest,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Reintentar'),
            ),
            TextButton(
              onPressed: _skip,
              child: const Text('Entrar sin descargar'),
            ),
          ],
        ),
      ),
    );
  }
}

class _GenreChip extends StatelessWidget {
  const _GenreChip({
    required this.genre,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  final _Genre genre;
  final bool selected;
  final CyberHexPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return FilterChip(
      selected: selected,
      onSelected: (_) => onTap(),
      avatar: Icon(
        genre.icon,
        size: 16,
        color: selected ? palette.onAccent : palette.muted,
      ),
      label: Text(genre.label),
      labelStyle: TextStyle(
        fontSize: 12.5,
        color: selected ? palette.onAccent : palette.foreground,
      ),
      selectedColor: palette.accent,
      backgroundColor: palette.surfaceHigh,
      checkmarkColor: palette.onAccent,
      side: BorderSide(color: selected ? palette.accent : palette.border),
      showCheckmark: false,
    );
  }
}
