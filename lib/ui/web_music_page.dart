import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../core/services/external_platforms.dart';
import '../theme.dart';
import 'kit/ch_kit.dart';

/// Un servicio con reproductor web que se puede usar **dentro** de la app.
///
/// No se extrae ni se descifra nada: se carga la web oficial en un WebView y el
/// propio servicio reproduce su música. Así suena dentro de CyberHex sin tocar
/// DRM ni términos de uso.
class InAppWebService {
  InAppWebService(this.label, this.uri, this.accent, this.icon, this.note);

  final String label;
  final Uri uri;
  final Color accent;
  final IconData icon;
  final String note;

  static final InAppWebService youtubeMusic = InAppWebService(
    'YouTube Music',
    Uri.parse('https://music.youtube.com/'),
    const Color(0xFFFF2D55),
    Icons.play_circle_fill_rounded,
    'Es la web oficial de YouTube Music. Si pide iniciar sesión, Google bloquea '
        'el login dentro de otras apps: usa «Abrir en la app oficial».',
  );

  static final InAppWebService spotify = InAppWebService(
    'Spotify',
    Uri.parse('https://open.spotify.com/'),
    const Color(0xFF1DB954),
    Icons.graphic_eq_rounded,
    'Es la web oficial de Spotify. Pide cuenta y la reproducción completa '
        'requiere Premium; si no carga, usa «Abrir en la app oficial».',
  );

  static final InAppWebService soundcloud = InAppWebService(
    'SoundCloud',
    Uri.parse('https://soundcloud.com/'),
    const Color(0xFFFF5500),
    Icons.cloud_queue_rounded,
    'El reproductor web de SoundCloud suele sonar sin cuenta. Si un tema pide '
        'sesión, usa «Abrir en la app oficial».',
  );

  static final InAppWebService bandcamp = InAppWebService(
    'Bandcamp',
    Uri.parse('https://bandcamp.com/'),
    const Color(0xFF1DA0C3),
    Icons.album_rounded,
    'Bandcamp reproduce las canciones públicas en su web sin cuenta. La '
        'compra y la descarga se hacen en su propia página.',
  );

  static final List<InAppWebService> all = <InAppWebService>[
    youtubeMusic,
    spotify,
    soundcloud,
    bandcamp,
  ];
}

/// Reproductor web oficial **dentro** de la app.
///
/// La música local, los servidores (Subsonic/Jellyfin/Plex) y la radio usan el
/// motor nativo con notificación y controles; esto es otra cosa: el navegador
/// incrustado reproduciendo el catálogo del propio servicio.
class WebMusicPage extends StatefulWidget {
  const WebMusicPage({
    super.key,
    required this.title,
    required this.uri,
    this.accent,
    this.note,
  });

  final String title;
  final Uri uri;
  final Color? accent;
  final String? note;

  static Future<void> show(
    BuildContext context, {
    required String title,
    required Uri uri,
    Color? accent,
    String? note,
  }) async {
    // Linux y Windows no tienen WebView: se abre en el navegador del sistema.
    if (Platform.isLinux || Platform.isWindows) {
      await openExternalUrl(uri);
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WebMusicPage(
          title: title,
          uri: uri,
          accent: accent,
          note: note,
        ),
      ),
    );
  }

  @override
  State<WebMusicPage> createState() => _WebMusicPageState();
}

class _WebMusicPageState extends State<WebMusicPage> {
  late final WebViewController _controller;
  int _progress = 0;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF0B0B14))
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (value) {
            if (mounted) setState(() => _progress = value);
          },
          onPageFinished: (_) {
            if (mounted) setState(() => _failed = false);
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame == true && mounted) {
              setState(() => _failed = true);
            }
          },
        ),
      )
      ..loadRequest(widget.uri);
  }

  Future<void> _handleBack() async {
    if (await _controller.canGoBack()) {
      await _controller.goBack();
    } else if (mounted) {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = paletteOf(context);
    final accent = widget.accent ?? palette.accent;
    final showProgress = _progress > 0 && _progress < 100;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack();
      },
      child: Scaffold(
        backgroundColor: palette.background,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          foregroundColor: palette.foreground,
          leading: IconButton(
            tooltip: 'Atrás',
            onPressed: _handleBack,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          title: Row(
            children: [
              Icon(Icons.play_circle_fill_rounded, color: accent, size: 20),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  widget.title,
                  overflow: TextOverflow.ellipsis,
                  style: chTitle(palette, size: 17),
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Recargar',
              onPressed: () => _controller.reload(),
              icon: const Icon(Icons.refresh_rounded),
            ),
            IconButton(
              tooltip: 'Abrir en la app oficial',
              onPressed: () => openExternalUrl(widget.uri),
              icon: const Icon(Icons.open_in_new_rounded),
            ),
          ],
          bottom: showProgress
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(2),
                  child: LinearProgressIndicator(
                    value: _progress / 100,
                    minHeight: 2,
                    backgroundColor: Colors.transparent,
                    color: accent,
                  ),
                )
              : null,
        ),
        body: Column(
          children: [
            if (widget.note != null)
              Container(
                width: double.infinity,
                color: accent.withValues(alpha: 0.08),
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline_rounded, size: 16, color: accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.note!,
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.35,
                          color: palette.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: _failed
                  ? _WebError(
                      palette: palette,
                      accent: accent,
                      onRetry: () {
                        setState(() => _failed = false);
                        _controller.reload();
                      },
                      onExternal: () => openExternalUrl(widget.uri),
                    )
                  : WebViewWidget(controller: _controller),
            ),
          ],
        ),
      ),
    );
  }
}

class _WebError extends StatelessWidget {
  const _WebError({
    required this.palette,
    required this.accent,
    required this.onRetry,
    required this.onExternal,
  });

  final CyberHexPalette palette;
  final Color accent;
  final VoidCallback onRetry;
  final VoidCallback onExternal;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.wifi_off_rounded, size: 42, color: palette.muted),
            const SizedBox(height: 14),
            Text(
              'No se pudo cargar la página',
              textAlign: TextAlign.center,
              style: chTitle(palette, size: 16),
            ),
            const SizedBox(height: 8),
            Text(
              'Puede ser la conexión o que el servicio no permita abrirse '
              'dentro de otra app.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, height: 1.4, color: palette.muted),
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Reintentar'),
                ),
                const SizedBox(width: 10),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: accent),
                  onPressed: onExternal,
                  icon: const Icon(Icons.open_in_new_rounded),
                  label: const Text('Abrir fuera'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
