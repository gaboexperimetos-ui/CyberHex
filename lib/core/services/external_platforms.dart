import 'dart:io';

import 'package:flutter/services.dart';

/// Plataformas de música que CyberHex **abre** en su app o web oficial.
///
/// CyberHex no extrae ni descifra el audio de estos servicios: su música va
/// protegida por DRM y sus términos no permiten que otra app la reproduzca.
/// Lo que sí puede hacer —y hace— es llevar la búsqueda al sitio correcto con
/// una sola pulsación, para que el usuario escuche ahí. El audio propio se
/// reproduce desde los servidores de [StreamingKind] (Subsonic, Jellyfin, Plex).
enum ExternalPlatform {
  spotify('Spotify', 'https://open.spotify.com/search/{q}'),
  youtubeMusic('YouTube Music', 'https://music.youtube.com/search?q={q}'),
  youtube('YouTube', 'https://www.youtube.com/results?search_query={q}'),
  appleMusic('Apple Music', 'https://music.apple.com/search?term={q}'),
  deezer('Deezer', 'https://www.deezer.com/search/{q}'),
  tidal('Tidal', 'https://listen.tidal.com/search?q={q}'),
  soundcloud('SoundCloud', 'https://soundcloud.com/search?q={q}'),
  amazonMusic('Amazon Music', 'https://music.amazon.com/search/{q}'),
  qobuz('Qobuz', 'https://www.qobuz.com/us-en/search?q={q}'),
  bandcamp('Bandcamp', 'https://bandcamp.com/search?q={q}'),
  audiomack('Audiomack', 'https://audiomack.com/search/{q}'),
  mixcloud('Mixcloud', 'https://www.mixcloud.com/search/?q={q}'),
  pandora('Pandora', 'https://www.pandora.com/search/{q}/all'),
  iheart('iHeartRadio', 'https://www.iheart.com/search/?q={q}'),
  tunein('TuneIn', 'https://tunein.com/search/?query={q}');

  const ExternalPlatform(this.label, this.searchTemplate);

  /// Nombre visible.
  final String label;

  /// Plantilla con `{q}`; el verbo se sustituye por la consulta codificada.
  final String searchTemplate;
}

/// URL de búsqueda de [platform] para [query].
///
/// [query] vacía devuelve la portada de búsqueda de la plataforma: sigue siendo
/// una URL válida. La codificación sirve igual para rutas y para `?q=`, así que
/// tildes y espacios no rompen el enlace.
Uri externalSearchUri(ExternalPlatform platform, String query) {
  final encoded = Uri.encodeComponent(query.trim());
  return Uri.parse(platform.searchTemplate.replaceAll('{q}', encoded));
}

/// Abre [uri] fuera de la app. Inyectable para las pruebas.
typedef ExternalUrlOpener = Future<bool> Function(Uri uri);

/// Abre una URL en el navegador o en la app que la reclame.
///
/// En Android pasa por el canal `cyberhex/storage` (`openUrl`), que lanza un
/// `ACTION_VIEW`. En escritorio usa el abridor del sistema. Nunca lanza: si no
/// hay navegador o el sistema lo rechaza, devuelve `false` para que la UI lo
/// cuente en vez de romperse.
Future<bool> openExternalUrl(Uri uri, {ExternalUrlOpener? opener}) async {
  if (opener != null) return opener(uri);
  try {
    if (Platform.isAndroid) {
      final opened = await const MethodChannel(
        'cyberhex/storage',
      ).invokeMethod<bool>('openUrl', <String, String>{'url': uri.toString()});
      return opened ?? true;
    }
    final String command;
    final List<String> arguments;
    if (Platform.isMacOS) {
      command = 'open';
      arguments = <String>[uri.toString()];
    } else if (Platform.isWindows) {
      command = 'rundll32';
      arguments = <String>['url.dll,FileProtocolHandler', uri.toString()];
    } else {
      command = 'xdg-open';
      arguments = <String>[uri.toString()];
    }
    await Process.start(command, arguments, mode: ProcessStartMode.detached);
    return true;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  } catch (_) {
    return false;
  }
}
