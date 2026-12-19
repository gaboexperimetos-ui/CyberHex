import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../core/player_controller.dart';
import '../core/services/streaming_sources.dart';
import '../core/session_store.dart';
import '../theme.dart';
import 'design/ch_ambient.dart';
import 'kit/ch_kit.dart';
import 'mini_player.dart';
import 'platforms_page.dart';
import 'web_music_page.dart';

/// Streaming opcional: catálogos autoalojados con API abierta.
///
/// Reproduce desde Subsonic/Navidrome, Jellyfin y Plex. El audio se baja a un
/// archivo temporal y lo abre el mismo motor que la música local, así que los
/// controles, el EQ y las letras funcionan igual.
class StreamingPage extends StatefulWidget {
  const StreamingPage({
    super.key,
    required this.store,
    required this.controller,
    this.onOpenPlayer,
  });

  final StreamingStore store;
  final PlayerController controller;
  final VoidCallback? onOpenPlayer;

  @override
  State<StreamingPage> createState() => _StreamingPageState();
}

class _StreamingPageState extends State<StreamingPage> {
  StreamingStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    _store.load();
  }

  @override
  Widget build(BuildContext context) {
    final palette = paletteOf(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ChAmbient(
        palette: palette,
        child: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 12, 8),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: ChEditorialHeader(
                        eyebrow: 'CyberHex · catálogos',
                        title: 'Streaming',
                        subtitle: 'Tus servidores y la radio web',
                        palette: palette,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Plataformas externas',
                      onPressed: () => PlatformsPage.show(context),
                      icon: const Icon(Icons.apps_rounded),
                    ),
                    IconButton(
                      tooltip: 'Añadir servidor',
                      onPressed: _openAdd,
                      icon: const Icon(Icons.add_link_rounded),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListenableBuilder(
                  listenable: _store,
                  builder: (context, _) {
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1080),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final columns = constraints.maxWidth >= 720 ? 2 : 1;
                            final gap = constraints.maxWidth >= 720
                                ? 12.0
                                : 0.0;
                            final tileWidth =
                                (constraints.maxWidth - gap * (columns - 1)) /
                                columns;
                            final services = InAppWebService.all.toList();
                            return ListView(
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                              children: [
                                _SectionLabel(
                                  palette: palette,
                                  text: 'Dentro de la app',
                                ),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    2,
                                    0,
                                    2,
                                    10,
                                  ),
                                  child: Text(
                                    'El reproductor web oficial del servicio, '
                                    'sin extraer ni descifrar el audio. La '
                                    'música local, tus servidores y la radio '
                                    'siguen usando el motor nativo con '
                                    'notificación.',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      height: 1.35,
                                      color: palette.muted,
                                    ),
                                  ),
                                ),
                                Wrap(
                                  spacing: gap,
                                  runSpacing: gap,
                                  children: <Widget>[
                                    for (final service in services)
                                      SizedBox(
                                        width: tileWidth,
                                        child: _WebServiceTile(
                                          service: service,
                                          palette: palette,
                                          onTap: () => WebMusicPage.show(
                                            context,
                                            title: service.label,
                                            uri: service.uri,
                                            accent: service.accent,
                                            note: service.note,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 18),
                                _SectionLabel(
                                  palette: palette,
                                  text: 'Tus servidores',
                                ),
                                if (!_store.loaded)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 30,
                                    ),
                                    child: Center(
                                      child: CircularProgressIndicator(
                                        color: palette.accent,
                                      ),
                                    ),
                                  )
                                else if (_store.servers.isEmpty)
                                  _ServersEmpty(
                                    palette: palette,
                                    onAdd: _openAdd,
                                  )
                                else
                                  for (final server in _store.servers)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: _ServerTile(
                                        server: server,
                                        palette: palette,
                                        onTap: () => _openServer(server),
                                        onDelete: () => _delete(server),
                                      ),
                                    ),
                              ],
                            );
                          },
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: MiniPlayer(
          controller: widget.controller,
          onOpen:
              widget.onOpenPlayer ??
              () => Navigator.of(context).popUntil((route) => route.isFirst),
        ),
      ),
    );
  }

  Future<void> _openServer(StreamingServer server) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _SourceBrowser(
          server: server,
          controller: widget.controller,
          onOpenPlayer: widget.onOpenPlayer,
        ),
      ),
    );
  }

  Future<void> _delete(StreamingServer server) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Quitar servidor'),
        content: Text('¿Quitar «${server.name}» de la lista?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Quitar'),
          ),
        ],
      ),
    );
    if (ok == true) await _store.remove(server.id);
  }

  Future<void> _openAdd() async {
    final name = TextEditingController();
    final url = TextEditingController();
    final user = TextEditingController();
    final password = TextEditingController();
    final token = TextEditingController();
    var kind = StreamingKind.subsonic;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Nuevo servidor'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<StreamingKind>(
                  initialValue: kind,
                  decoration: const InputDecoration(labelText: 'Tipo'),
                  items: [
                    for (final option in StreamingKind.values)
                      DropdownMenuItem(
                        value: option,
                        child: Text(option.label),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) setDialogState(() => kind = value);
                  },
                ),
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Nombre'),
                ),
                TextField(
                  controller: url,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'URL del servidor',
                    hintText: 'https://mi-servidor:4533',
                  ),
                ),
                if (kind != StreamingKind.plex)
                  TextField(
                    controller: user,
                    decoration: const InputDecoration(labelText: 'Usuario'),
                  ),
                if (kind == StreamingKind.subsonic ||
                    kind == StreamingKind.jellyfin)
                  TextField(
                    controller: password,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'Contraseña'),
                  ),
                if (kind == StreamingKind.plex)
                  TextField(
                    controller: token,
                    decoration: const InputDecoration(
                      labelText: 'Token de Plex',
                      hintText: 'X-Plex-Token',
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
    if (accepted == true) {
      await _store.add(
        name: name.text,
        kind: kind,
        baseUrl: url.text,
        username: user.text,
        password: password.text,
        token: token.text,
      );
    }
    name.dispose();
    url.dispose();
    user.dispose();
    password.dispose();
    token.dispose();
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.palette, required this.text});

  final CyberHexPalette palette;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 4, 2, 8),
      child: Text(text.toUpperCase(), style: chEyebrow(palette)),
    );
  }
}

class _WebServiceTile extends StatelessWidget {
  const _WebServiceTile({
    required this.service,
    required this.palette,
    required this.onTap,
  });

  final InAppWebService service;
  final CyberHexPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: palette.surfaceHigh,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(ChRadius.md),
                  color: service.accent,
                ),
                child: Icon(service.icon, color: Colors.white, size: 26),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(service.label, style: chTitle(palette, size: 15)),
                    const SizedBox(height: 3),
                    Text(
                      'Reproduce dentro de CyberHex',
                      style: TextStyle(fontSize: 11.5, color: palette.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.arrow_forward_ios_rounded,
                size: 14,
                color: palette.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ServersEmpty extends StatelessWidget {
  const _ServersEmpty({required this.palette, required this.onAdd});

  final CyberHexPalette palette;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return ChEmptyState(
      palette: palette,
      icon: Icons.dns_rounded,
      title: 'Aún sin servidores',
      message:
          'Añade un servidor Subsonic/Navidrome, Jellyfin o Plex y busca en '
          'tu biblioteca sin descargarla entera. Suena con el motor nativo.',
      action: OutlinedButton.icon(
        onPressed: onAdd,
        icon: const Icon(Icons.add_link_rounded),
        label: const Text('Añadir servidor'),
      ),
    );
  }
}

class _ServerTile extends StatelessWidget {
  const _ServerTile({
    required this.server,
    required this.palette,
    required this.onTap,
    required this.onDelete,
  });

  final StreamingServer server;
  final CyberHexPalette palette;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  IconData get _icon => switch (server.kind) {
    StreamingKind.subsonic => Icons.waves_rounded,
    StreamingKind.jellyfin => Icons.movie_filter_rounded,
    StreamingKind.plex => Icons.play_circle_fill_rounded,
  };

  @override
  Widget build(BuildContext context) {
    return Material(
      color: palette.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ChRadius.xl),
        side: BorderSide(color: palette.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: BorderRadius.circular(ChRadius.xl),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            ChSpace.md,
            ChSpace.md,
            ChSpace.sm,
            ChSpace.md,
          ),
          child: Row(
            children: [
              Icon(_icon, color: palette.accent),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(server.name, style: chTitle(palette, size: 14)),
                    const SizedBox(height: 2),
                    Text(
                      server.baseUrl.isEmpty
                          ? server.uri?.host ?? ''
                          : server.baseUrl,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: chMono(palette, size: 10.5),
                    ),
                    const SizedBox(height: 4),
                    Chip(
                      backgroundColor: palette.surfaceHigh,
                      side: BorderSide(color: palette.border),
                      shape: const StadiumBorder(),
                      label: Text(
                        server.kind.label,
                        style: TextStyle(fontSize: 10, color: palette.muted),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Quitar',
                onPressed: onDelete,
                icon: Icon(Icons.delete_outline_rounded, color: palette.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SourceBrowser extends StatefulWidget {
  const _SourceBrowser({
    required this.server,
    required this.controller,
    this.onOpenPlayer,
  });

  final StreamingServer server;
  final PlayerController controller;
  final VoidCallback? onOpenPlayer;

  @override
  State<_SourceBrowser> createState() => _SourceBrowserState();
}

class _SourceBrowserState extends State<_SourceBrowser> {
  late final StreamingClient _client = StreamingClient(widget.server);
  final TextEditingController _query = TextEditingController();
  List<StreamingTrack> _results = const [];
  bool _loading = false;
  String _error = '';
  String _message = '';
  String _playingId = '';
  int _received = 0;
  int _total = 0;

  @override
  void dispose() {
    _client.close();
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final text = _query.text.trim();
    if (text.isEmpty || _loading) return;
    setState(() {
      _loading = true;
      _error = '';
      _message = '';
    });
    try {
      final results = await _client.search(text);
      if (!mounted) return;
      setState(() {
        _results = results;
        if (results.isEmpty) _message = 'Sin resultados para «$text».';
      });
    } on StreamingException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) setState(() => _error = 'No se pudo buscar: $error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _play(StreamingTrack track) async {
    if (_playingId.isNotEmpty) return;
    setState(() {
      _playingId = track.id;
      _received = 0;
      _total = 0;
      _message = 'Preparando «${track.title}»…';
    });
    try {
      final directory = Directory('${StorageDirectory.current.path}/stream');
      final file = await _client.download(
        track,
        directory: directory,
        onProgressTotal: (received, total) {
          if (!mounted) return;
          setState(() {
            _received = received;
            _total = total;
          });
        },
      );
      final error = await widget.controller.openFile(file.path);
      if (error != null) {
        if (mounted) {
          setState(() => _message = 'El motor no pudo abrir: $error');
        }
        return;
      }
      widget.controller.play();
      if (mounted) {
        setState(() => _message = 'Sonando «${track.title}»');
      }
    } on StreamingException catch (error) {
      if (mounted) setState(() => _message = error.message);
    } catch (error) {
      if (mounted) setState(() => _message = 'No se pudo reproducir: $error');
    } finally {
      if (mounted) {
        setState(() {
          _playingId = '';
          _received = 0;
          _total = 0;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = paletteOf(context);
    final progress = _total > 0 ? (_received / _total).clamp(0.0, 1.0) : null;
    return Scaffold(
      backgroundColor: palette.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: palette.foreground,
        title: Text(widget.server.name, style: chTitle(palette, size: 17)),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _query,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _search(),
                    decoration: const InputDecoration(
                      hintText: 'Buscar en el catálogo',
                      prefixIcon: Icon(Icons.search_rounded),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _loading ? null : _search,
                  child: const Text('Buscar'),
                ),
              ],
            ),
          ),
          if (_loading || _playingId.isNotEmpty)
            LinearProgressIndicator(
              minHeight: 2,
              color: palette.accent,
              value: progress,
            ),
          if (_message.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Text(
                _message,
                style: TextStyle(fontSize: 11.5, color: palette.muted),
              ),
            ),
          if (_error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Text(
                _error,
                style: TextStyle(fontSize: 11.5, color: palette.error),
              ),
            ),
          Expanded(
            child: _results.isEmpty
                ? ChEmptyState(
                    palette: palette,
                    icon: Icons.travel_explore_rounded,
                    title: 'Busca una canción',
                    message:
                        'Escribe un título o artista. La pista se prepara en '
                        'un archivo temporal y suena con el motor de CyberHex.',
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(10, 4, 10, 20),
                    itemCount: _results.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 4),
                    itemBuilder: (context, index) {
                      final track = _results[index];
                      final busy = _playingId == track.id;
                      return ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        tileColor: palette.surface,
                        leading: busy
                            ? SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: palette.accent,
                                ),
                              )
                            : Icon(
                                Icons.play_arrow_rounded,
                                color: palette.accent,
                              ),
                        title: Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            color: palette.foreground,
                          ),
                        ),
                        subtitle: Text(
                          track.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: palette.muted),
                        ),
                        trailing: Text(
                          _mmss(track.durationSeconds),
                          style: TextStyle(fontSize: 11, color: palette.muted),
                        ),
                        onTap: _playingId.isEmpty ? () => _play(track) : null,
                      );
                    },
                  ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: MiniPlayer(
          controller: widget.controller,
          onOpen:
              widget.onOpenPlayer ??
              () => Navigator.of(context).popUntil((route) => route.isFirst),
        ),
      ),
    );
  }

  static String _mmss(double seconds) {
    if (seconds <= 0) return '';
    final total = seconds.round();
    final m = total ~/ 60;
    final s = total % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}
