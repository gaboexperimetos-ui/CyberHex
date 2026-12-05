import 'dart:convert';
import 'dart:io';

import 'player_api.dart';
import 'session_store.dart';

/// Guarda en disco la última biblioteca escaneada.
///
/// Al abrir la app se pinta de inmediato lo que había, sin esperar a recorrer
/// todo el almacenamiento otra vez. El reescaneo sigue en segundo plano y
/// reemplaza la lista cuando termina. Mismo patrón `.tmp` + `rename` que el
/// resto de almacenes; un archivo roto se ignora.
class LibraryCacheStore {
  LibraryCacheStore({File? file})
    : file =
          file ?? File('${StorageDirectory.current.path}/library_cache.json');

  LibraryCacheStore.memory() : file = null;

  final File? file;

  String _root = '';
  List<LibraryTrack> _tracks = const <LibraryTrack>[];
  int _scannedAtMs = 0;

  /// Carpeta a la que pertenece la lista cacheada.
  String get root => _root;

  List<LibraryTrack> get tracks => _tracks;

  /// Momento (epoch ms) del último escaneo que produjo esta lista. Sirve para
  /// no volver a recorrer todo el teléfono al abrir la app si la caché es
  /// reciente.
  int get scannedAtMs => _scannedAtMs;

  Future<void> load() async {
    final target = file;
    if (target == null) return;
    try {
      if (!target.existsSync()) return;
      final raw = await target.readAsString();
      if (raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final root = decoded['root'];
      final tracks = decoded['tracks'];
      if (root is! String || tracks is! List) return;
      _root = root;
      _scannedAtMs = (decoded['scannedAt'] as num?)?.toInt() ?? 0;
      _tracks = <LibraryTrack>[
        for (final item in tracks)
          if (item is Map) _trackFromJson(item),
      ];
    } catch (_) {
      // Archivo corrupto o de otra versión: se ignora.
    }
  }

  Future<void> save(String root, List<LibraryTrack> tracks) async {
    _root = root;
    _tracks = tracks;
    _scannedAtMs = DateTime.now().millisecondsSinceEpoch;
    final target = file;
    if (target == null) return;
    try {
      final temp = File('${target.path}.tmp');
      await temp.writeAsString(
        jsonEncode(<String, dynamic>{
          'root': root,
          'scannedAt': _scannedAtMs,
          'tracks': <Map<String, dynamic>>[
            for (final track in tracks) _trackToJson(track),
          ],
        }),
        flush: true,
      );
      await temp.rename(target.path);
    } catch (_) {
      // Sin permisos o disco lleno: la app sigue funcionando sin caché.
    }
  }

  static Map<String, dynamic> _trackToJson(LibraryTrack track) =>
      <String, dynamic>{
        'path': track.path,
        'title': track.title,
        'extension': track.extension,
        if (track.artist.isNotEmpty) 'artist': track.artist,
        if (track.album.isNotEmpty) 'album': track.album,
        if (track.hasTags) 'hasTags': true,
        if (track.modifiedMs != 0) 'modified': track.modifiedMs,
        if (track.coverPath.isNotEmpty) 'cover': track.coverPath,
      };

  static LibraryTrack _trackFromJson(Map<dynamic, dynamic> json) =>
      LibraryTrack(
        path: (json['path'] as String?) ?? '',
        title: (json['title'] as String?) ?? '',
        extension: (json['extension'] as String?) ?? '',
        artist: (json['artist'] as String?) ?? '',
        album: (json['album'] as String?) ?? '',
        hasTags: json['hasTags'] == true,
        modifiedMs: (json['modified'] as num?)?.toInt() ?? 0,
        coverPath: (json['cover'] as String?) ?? '',
      );
}
