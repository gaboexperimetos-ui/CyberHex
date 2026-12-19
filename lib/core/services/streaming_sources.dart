import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../local_cache.dart';
import '../session_store.dart';

/// Catálogos que sí se pueden reproducir desde CyberHex.
///
/// Son servidores autoalojados con API abierta. Spotify, Apple Music y YouTube
/// Music **no** están aquí a propósito: su audio va protegido y sus términos no
/// permiten que otra app lo reproduzca. Para esos casos la app ofrece el enlace
/// («Abrir en…»), no un flujo de audio.
enum StreamingKind {
  subsonic('Subsonic / Navidrome'),
  jellyfin('Jellyfin'),
  plex('Plex');

  const StreamingKind(this.label);

  final String label;

  static StreamingKind fromName(String? name) {
    for (final kind in StreamingKind.values) {
      if (kind.name == name) return kind;
    }
    return StreamingKind.subsonic;
  }
}

/// Servidor de streaming guardado en `streaming.json`.
class StreamingServer {
  const StreamingServer({
    required this.id,
    required this.name,
    required this.kind,
    required this.baseUrl,
    this.username = '',
    this.password = '',
    this.token = '',
  });

  final String id;
  final String name;
  final StreamingKind kind;
  final String baseUrl;
  final String username;
  final String password;

  /// Token permanente (Plex). En Jellyfin se obtiene al conectar.
  final String token;

  String get trimmedBase => baseUrl.replaceAll(RegExp(r'/+$'), '');

  Uri? get uri => Uri.tryParse(trimmedBase);

  StreamingServer copyWith({
    String? name,
    String? baseUrl,
    String? username,
    String? password,
    String? token,
  }) => StreamingServer(
    id: id,
    name: name ?? this.name,
    kind: kind,
    baseUrl: baseUrl ?? this.baseUrl,
    username: username ?? this.username,
    password: password ?? this.password,
    token: token ?? this.token,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'name': name,
    'kind': kind.name,
    'baseUrl': baseUrl,
    'username': username,
    'password': password,
    'token': token,
  };

  static StreamingServer? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final base = raw['baseUrl'];
    if (id is! String || base is! String || base.trim().isEmpty) return null;
    final name = raw['name'];
    return StreamingServer(
      id: id,
      name: name is String && name.trim().isNotEmpty
          ? name
          : Uri.tryParse(base)?.host ?? base,
      kind: StreamingKind.fromName(raw['kind'] as String?),
      baseUrl: base,
      username: (raw['username'] as String?) ?? '',
      password: (raw['password'] as String?) ?? '',
      token: (raw['token'] as String?) ?? '',
    );
  }
}

/// Una pista encontrada en un catálogo remoto.
class StreamingTrack {
  const StreamingTrack({
    required this.id,
    required this.title,
    this.artist = '',
    this.album = '',
    this.durationSeconds = 0,
    this.extra = '',
  });

  final String id;
  final String title;
  final String artist;
  final String album;
  final double durationSeconds;

  /// Dato específico del proveedor (por ejemplo `ratingKey` de Plex).
  final String extra;

  String get subtitle {
    final parts = <String>[
      if (artist.trim().isNotEmpty) artist.trim(),
      if (album.trim().isNotEmpty) album.trim(),
    ];
    return parts.join(' · ');
  }
}

class StreamingException implements Exception {
  const StreamingException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Cliente de un catálogo. Habla la API del servidor y deja el audio en un
/// archivo temporal: el motor de CyberHex reproduce archivos, no URLs.
class StreamingClient {
  StreamingClient(this.server, {http.Client? client, String? jellyfinToken})
    : _client = client ?? http.Client(),
      _jellyToken = jellyfinToken;

  final StreamingServer server;
  final http.Client _client;
  String? _jellyToken;

  static const String _version = '1.16.1';
  static const String _clientName = 'CyberHex';

  // -----------------------------------------------------------------------
  // Comprobación de conexión
  // -----------------------------------------------------------------------

  /// `null` si el servidor responde; el mensaje de error si no.
  Future<String?> ping() async {
    try {
      switch (server.kind) {
        case StreamingKind.subsonic:
          final uri = _subsonicUri('ping');
          final res = await _client
              .get(uri)
              .timeout(const Duration(seconds: 10));
          final error = _subsonicError(res.body);
          if (error != null) return error;
          if (res.statusCode >= 400) return 'HTTP ${res.statusCode}';
          return null;
        case StreamingKind.jellyfin:
          await _jellyTokenOrThrow();
          return null;
        case StreamingKind.plex:
          final res = await _client
              .get(_plexUri('/library/sections'))
              .timeout(const Duration(seconds: 10));
          if (res.statusCode >= 400) return 'HTTP ${res.statusCode}';
          return null;
      }
    } on StreamingException catch (error) {
      return error.message;
    } catch (error) {
      return 'No se pudo conectar: $error';
    }
  }

  // -----------------------------------------------------------------------
  // Búsqueda
  // -----------------------------------------------------------------------

  Future<List<StreamingTrack>> search(String query) async {
    final text = query.trim();
    if (text.isEmpty) return const [];
    switch (server.kind) {
      case StreamingKind.subsonic:
        final uri = _subsonicUri('search3', <String, String>{
          'query': text,
          'songCount': '40',
          'artistCount': '0',
          'albumCount': '0',
        });
        final res = await _client.get(uri).timeout(const Duration(seconds: 15));
        final error = _subsonicError(res.body);
        if (error != null) throw StreamingException(error);
        return parseSubsonicSearch(res.body);
      case StreamingKind.jellyfin:
        final token = await _jellyTokenOrThrow();
        final uri = Uri.parse('${server.trimmedBase}/Items').replace(
          queryParameters: <String, String>{
            'searchTerm': text,
            'IncludeItemTypes': 'Audio',
            'Recursive': 'true',
            'Limit': '40',
            'Fields': 'Album,Artists,RunTimeTicks',
          },
        );
        final res = await _client.get(uri, headers: _jellyHeaders(token));
        if (res.statusCode >= 400) {
          throw StreamingException('Jellyfin devolvió HTTP ${res.statusCode}.');
        }
        return parseJellyfinItems(res.body);
      case StreamingKind.plex:
        final uri = _plexUri('/search', <String, String>{'query': text});
        final res = await _client.get(
          uri,
          headers: const <String, String>{'Accept': 'application/xml'},
        );
        if (res.statusCode >= 400) {
          throw StreamingException('Plex devolvió HTTP ${res.statusCode}.');
        }
        return parsePlexTracks(res.body);
    }
  }

  // -----------------------------------------------------------------------
  // Reproducción: URL del flujo y descarga a archivo
  // -----------------------------------------------------------------------

  /// URI del audio para [track]. En Plex hay que resolver la parte primero.
  Future<Uri> streamUri(StreamingTrack track) async {
    switch (server.kind) {
      case StreamingKind.subsonic:
        return _subsonicUri('stream', <String, String>{'id': track.id});
      case StreamingKind.jellyfin:
        final token = await _jellyTokenOrThrow();
        return Uri.parse(
          '${server.trimmedBase}/Audio/${Uri.encodeComponent(track.id)}/universal',
        ).replace(queryParameters: <String, String>{'api_key': token});
      case StreamingKind.plex:
        final key = track.extra.isNotEmpty ? track.extra : track.id;
        final metaUri = _plexUri('/library/metadata/$key');
        final res = await _client.get(
          metaUri,
          headers: const <String, String>{'Accept': 'application/xml'},
        );
        if (res.statusCode >= 400) {
          throw StreamingException('Plex devolvió HTTP ${res.statusCode}.');
        }
        final part = parsePlexPart(res.body);
        if (part == null || part.isEmpty) {
          throw const StreamingException(
            'Plex no indicó el archivo de audio de esa pista.',
          );
        }
        final separator = part.contains('?') ? '&' : '?';
        return Uri.parse(
          '${server.trimmedBase}$part${separator}X-Plex-Token=${Uri.encodeComponent(server.token)}',
        );
    }
  }

  /// Descarga la pista a [directory] y devuelve el archivo listo para el motor.
  Future<File> download(
    StreamingTrack track, {
    required Directory directory,
    void Function(int bytes)? onProgress,
    void Function(int received, int total)? onProgressTotal,
  }) async {
    if (!directory.existsSync()) {
      await directory.create(recursive: true);
    }
    // Si la pista ya se descargó antes, se reutiliza: replay instantáneo y
    // sin gastar datos. El nombre es estable (hash servidor+pista), así que
    // basta con buscarlo antes de pedir la URL.
    final hash = stableHash('${server.id}|${track.id}');
    final cached = _cachedStreamFile(directory, hash);
    if (cached != null) {
      final size = cached.lengthSync();
      onProgressTotal?.call(size, size);
      return cached;
    }
    final uri = await streamUri(track);
    final request = http.Request('GET', uri);
    request.headers['User-Agent'] = 'CyberHex/1.2.22';
    switch (server.kind) {
      case StreamingKind.subsonic:
        break;
      case StreamingKind.jellyfin:
        final token = await _jellyTokenOrThrow();
        request.headers.addAll(_jellyHeaders(token));
      case StreamingKind.plex:
        break;
    }
    final response = await _client
        .send(request)
        .timeout(const Duration(seconds: 20));
    if (response.statusCode >= 400) {
      throw StreamingException(
        'No se pudo descargar (HTTP ${response.statusCode}).',
      );
    }
    final ext = _extensionFor(response.headers['content-type'], uri);
    final name = 'stream-$hash.$ext';
    final target = File('${directory.path}/$name');
    final part = File('${target.path}.part');
    final sink = part.openWrite();
    final total = response.contentLength ?? 0;
    var bytes = 0;
    try {
      await for (final chunk in response.stream) {
        sink.add(chunk);
        bytes += chunk.length;
        onProgress?.call(bytes);
        onProgressTotal?.call(bytes, total);
      }
    } finally {
      await sink.flush();
      await sink.close();
    }
    if (bytes == 0) {
      await part.delete().catchError((_) => part);
      throw const StreamingException('El servidor devolvió un archivo vacío.');
    }
    await part.rename(target.path);
    return target;
  }

  /// Busca en `directory` una descarga previa completa (`stream-<hash>.<ext>`),
  /// ignorando los `.part` a medio escribir.
  File? _cachedStreamFile(Directory directory, String hash) {
    final prefix = 'stream-$hash.';
    for (final entity in directory.listSync()) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      if (name.startsWith(prefix) &&
          !name.endsWith('.part') &&
          entity.lengthSync() > 0) {
        return entity;
      }
    }
    return null;
  }

  void close() => _client.close();

  // -----------------------------------------------------------------------
  // URIs y cabeceras
  // -----------------------------------------------------------------------

  Uri _subsonicUri(String method, [Map<String, String> extra = const {}]) {
    final base = server.trimmedBase;
    return Uri.parse('$base/rest/$method.view').replace(
      queryParameters: <String, String>{
        'u': server.username,
        'p': server.password,
        'v': _version,
        'c': _clientName,
        'f': 'json',
        ...extra,
      },
    );
  }

  Uri _plexUri(String path, [Map<String, String> extra = const {}]) {
    return Uri.parse('${server.trimmedBase}$path').replace(
      queryParameters: <String, String>{'X-Plex-Token': server.token, ...extra},
    );
  }

  Map<String, String> _jellyHeaders(String token) => <String, String>{
    'X-Emby-Token': token,
    'Accept': 'application/json',
  };

  Future<String> _jellyTokenOrThrow() async {
    final cached = _jellyToken;
    if (cached != null && cached.isNotEmpty) return cached;
    if (server.token.trim().isNotEmpty) {
      // Un token pegado a mano también vale.
      _jellyToken = server.token.trim();
      return _jellyToken!;
    }
    final uri = Uri.parse('${server.trimmedBase}/Users/AuthenticateByName');
    final res = await _client
        .post(
          uri,
          headers: <String, String>{
            'Content-Type': 'application/json',
            'X-Emby-Authorization':
                'MediaBrowser Client="$_clientName", Device="${server.name}", '
                'DeviceId="cyberhex", Version="1.2.22"',
          },
          body: jsonEncode(<String, String>{
            'Username': server.username,
            'Pw': server.password,
          }),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode >= 400) {
      throw StreamingException(
        'Jellyfin rechazó el usuario o la contraseña (HTTP ${res.statusCode}).',
      );
    }
    final token = parseJellyfinToken(res.body);
    if (token == null || token.isEmpty) {
      throw const StreamingException('Jellyfin no devolvió un token.');
    }
    _jellyToken = token;
    return token;
  }

  // -----------------------------------------------------------------------
  // Parsers (públicos y sin red: se prueban con texto fijo)
  // -----------------------------------------------------------------------

  /// `null` si la respuesta Subsonic es correcta; el error si no.
  static String? _subsonicError(String body) {
    try {
      final map = jsonDecode(body);
      if (map is! Map) return null;
      final response = map['subsonic-response'];
      if (response is! Map) return null;
      if (response['status'] == 'failed') {
        final error = response['error'];
        if (error is Map) {
          return (error['message'] as String?) ??
              'Error ${error['code'] ?? ''} de Subsonic.';
        }
        return 'Subsonic devolvió un error.';
      }
    } catch (_) {
      // Cuerpo no JSON: lo decide el código HTTP.
    }
    return null;
  }

  static List<StreamingTrack> parseSubsonicSearch(String body) {
    try {
      final map = jsonDecode(body);
      if (map is! Map) return const [];
      final response = map['subsonic-response'];
      if (response is! Map) return const [];
      final result = response['searchResult3'] ?? response['searchResult2'];
      if (result is! Map) return const [];
      final songs = result['song'];
      if (songs is! List) return const [];
      final out = <StreamingTrack>[];
      for (final raw in songs) {
        if (raw is! Map) continue;
        final id = '${raw['id'] ?? ''}';
        final title = '${raw['title'] ?? raw['name'] ?? ''}';
        if (id.isEmpty || title.isEmpty) continue;
        out.add(
          StreamingTrack(
            id: id,
            title: title,
            artist: '${raw['artist'] ?? ''}',
            album: '${raw['album'] ?? ''}',
            durationSeconds: (raw['duration'] as num?)?.toDouble() ?? 0,
          ),
        );
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  static String? parseJellyfinToken(String body) {
    try {
      final map = jsonDecode(body);
      if (map is! Map) return null;
      final access = map['AccessToken'];
      return access is String && access.isNotEmpty ? access : null;
    } catch (_) {
      return null;
    }
  }

  static List<StreamingTrack> parseJellyfinItems(String body) {
    try {
      final map = jsonDecode(body);
      if (map is! Map) return const [];
      final items = map['Items'];
      if (items is! List) return const [];
      final out = <StreamingTrack>[];
      for (final raw in items) {
        if (raw is! Map) continue;
        final id = '${raw['Id'] ?? ''}';
        final title = '${raw['Name'] ?? ''}';
        if (id.isEmpty || title.isEmpty) continue;
        final artists = raw['Artists'];
        final artist = artists is List && artists.isNotEmpty
            ? '${artists.first}'
            : '${raw['AlbumArtist'] ?? ''}';
        final ticks = (raw['RunTimeTicks'] as num?)?.toDouble() ?? 0;
        out.add(
          StreamingTrack(
            id: id,
            title: title,
            artist: artist,
            album: '${raw['Album'] ?? ''}',
            durationSeconds: ticks / 10000000,
          ),
        );
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  static List<StreamingTrack> parsePlexTracks(String xml) {
    final out = <StreamingTrack>[];
    final tracks = RegExp(r'<Track\b([^>]*)>').allMatches(xml);
    for (final match in tracks) {
      final attrs = _attributes(match.group(1) ?? '');
      final key = attrs['ratingKey'] ?? '';
      final title = attrs['title'] ?? '';
      if (key.isEmpty || title.isEmpty) continue;
      final durationMs = int.tryParse(attrs['duration'] ?? '') ?? 0;
      out.add(
        StreamingTrack(
          id: key,
          title: title,
          artist: attrs['grandparentTitle'] ?? '',
          album: attrs['parentTitle'] ?? '',
          durationSeconds: durationMs / 1000,
          extra: key,
        ),
      );
    }
    return out;
  }

  /// Clave del `<Part>` que contiene el audio de una pista de Plex.
  static String? parsePlexPart(String xml) {
    final match = RegExp(r'<Part\b([^>]*)>').firstMatch(xml);
    if (match == null) return null;
    return _attributes(match.group(1) ?? '')['key'];
  }

  static Map<String, String> _attributes(String source) {
    final out = <String, String>{};
    for (final match in RegExp(r'''([\w:-]+)="([^"]*)"''').allMatches(source)) {
      out[match.group(1)!] = _decodeXml(match.group(2)!);
    }
    return out;
  }

  static String _decodeXml(String value) => value
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'");

  static String _extensionFor(String? contentType, Uri uri) {
    final type = (contentType ?? '').toLowerCase();
    if (type.contains('flac')) return 'flac';
    if (type.contains('mpeg') || type.contains('mp3')) return 'mp3';
    if (type.contains('mp4') || type.contains('aac') || type.contains('m4a')) {
      return 'm4a';
    }
    if (type.contains('ogg') || type.contains('opus')) return 'ogg';
    if (type.contains('wav')) return 'wav';
    final path = uri.path.toLowerCase();
    for (final ext in const <String>[
      'flac',
      'mp3',
      'm4a',
      'aac',
      'ogg',
      'wav',
    ]) {
      if (path.endsWith('.$ext')) return ext;
    }
    return 'mp3';
  }
}

/// Servidores de streaming guardados en `streaming.json` (escritura atómica).
class StreamingStore extends ChangeNotifier {
  StreamingStore({File? file})
    : file = file ?? File('${StorageDirectory.current.path}/streaming.json');

  StreamingStore.memory() : file = null;

  static const int formatVersion = 1;

  final File? file;
  final List<StreamingServer> _servers = <StreamingServer>[];
  bool _loaded = false;
  Future<void>? _pending;

  List<StreamingServer> get servers =>
      List<StreamingServer>.unmodifiable(_servers);

  bool get loaded => _loaded;

  Future<void> load() {
    if (_loaded) return Future<void>.value();
    return _pending ??= _load();
  }

  Future<void> _load() async {
    final target = file;
    try {
      if (target != null && target.existsSync()) {
        final raw = await target.readAsString();
        if (raw.trim().isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            final list = decoded['servers'];
            if (list is List) {
              _servers
                ..clear()
                ..addAll(
                  list
                      .map(StreamingServer.fromJson)
                      .whereType<StreamingServer>(),
                );
            }
          }
        }
      }
    } catch (_) {
      // Archivo roto: se empieza vacío.
    } finally {
      _loaded = true;
      notifyListeners();
    }
  }

  Future<StreamingServer> add({
    required String name,
    required StreamingKind kind,
    required String baseUrl,
    String username = '',
    String password = '',
    String token = '',
  }) async {
    final server = StreamingServer(
      id: 's${DateTime.now().microsecondsSinceEpoch}',
      name: name.trim().isEmpty
          ? (Uri.tryParse(baseUrl)?.host ?? baseUrl)
          : name.trim(),
      kind: kind,
      baseUrl: baseUrl.trim(),
      username: username.trim(),
      password: password,
      token: token.trim(),
    );
    _servers.add(server);
    await _save();
    return server;
  }

  Future<void> update(StreamingServer server) async {
    final index = _servers.indexWhere((item) => item.id == server.id);
    if (index < 0) return;
    _servers[index] = server;
    await _save();
  }

  Future<void> remove(String id) async {
    _servers.removeWhere((item) => item.id == id);
    await _save();
  }

  Future<void> _save() async {
    final target = file;
    if (target == null) {
      return;
    }
    try {
      final payload = <String, Object?>{
        'version': formatVersion,
        'servers': <Object?>[for (final server in _servers) server.toJson()],
      };
      final temp = File('${target.path}.tmp');
      await temp.parent.create(recursive: true);
      await temp.writeAsString(jsonEncode(payload), flush: true);
      await temp.rename(target.path);
      notifyListeners();
    } catch (_) {
      // Se reintenta en el próximo cambio.
    }
  }
}
