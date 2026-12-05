import 'dart:convert';
import 'dart:io';

/// Etiquetas de un archivo guardadas junto con su huella (mtime + tamaño).
///
/// Si el archivo no cambió, el siguiente escaneo reutiliza estos valores y no
/// vuelve a abrir la cabecera: abrir la app deja de releer cientos de MB y la
/// batería lo agradece.
class CachedTag {
  const CachedTag({
    required this.mtime,
    required this.size,
    required this.title,
    required this.artist,
    required this.album,
    required this.tagged,
    this.coverPath = '',
  });

  final int mtime;
  final int size;
  final String title;
  final String artist;
  final String album;
  final bool tagged;

  /// Portada incrustada ya extraída a un archivo local (vacío si no hay).
  final String coverPath;

  Map<String, Object?> toJson() => <String, Object?>{
    'm': mtime,
    's': size,
    if (title.isNotEmpty) 't': title,
    if (artist.isNotEmpty) 'a': artist,
    if (album.isNotEmpty) 'b': album,
    if (tagged) 'g': true,
    if (coverPath.isNotEmpty) 'c': coverPath,
  };

  factory CachedTag.fromJson(Map<String, dynamic> json) => CachedTag(
    mtime: (json['m'] as num?)?.toInt() ?? 0,
    size: (json['s'] as num?)?.toInt() ?? 0,
    title: (json['t'] as String?) ?? '',
    artist: (json['a'] as String?) ?? '',
    album: (json['b'] as String?) ?? '',
    tagged: json['g'] == true,
    coverPath: (json['c'] as String?) ?? '',
  );
}

/// Caché en disco de las etiquetas ya leídas (`tag_cache.json`).
///
/// No guarda rutas de la raíz: la clave es el archivo y la validez depende de
/// su mtime y tamaño, así que mover o editar una pista la invalida sola.
class TagCache {
  TagCache({this.file});

  TagCache.memory() : file = null;

  final File? file;

  final Map<String, CachedTag> _entries = <String, CachedTag>{};
  Future<void>? _loading;
  bool _dirty = false;

  Future<void> ensureLoaded() => _loading ??= _load();

  /// Copia lista para cruzar a un isolate.
  Map<String, CachedTag> get entries => Map<String, CachedTag>.of(_entries);

  void replaceAll(Map<String, CachedTag> values) {
    _entries
      ..clear()
      ..addAll(values);
    _dirty = true;
  }

  Future<void> _load() async {
    final target = file;
    if (target == null) return;
    try {
      if (!target.existsSync()) return;
      final raw = await target.readAsString();
      if (raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      decoded.forEach((key, value) {
        if (key is String && value is Map) {
          _entries[key] = CachedTag.fromJson(Map<String, dynamic>.from(value));
        }
      });
    } catch (_) {
      // Caché de otra versión o corrupta: se descarta y se reconstruye.
    }
  }

  Future<void> save() async {
    if (!_dirty) return;
    final target = file;
    if (target == null) return;
    try {
      await target.parent.create(recursive: true);
      final temp = File('${target.path}.tmp');
      final payload = <String, Object?>{
        for (final entry in _entries.entries) entry.key: entry.value.toJson(),
      };
      await temp.writeAsString(jsonEncode(payload), flush: true);
      await temp.rename(target.path);
      _dirty = false;
    } catch (_) {
      // Sin permisos o disco lleno: se reintenta en el próximo escaneo.
    }
  }
}
