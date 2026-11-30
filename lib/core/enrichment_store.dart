import 'dart:convert';
import 'dart:io';

import 'session_store.dart';

/// Metadatos enriquecidos de una pista: lo que la API encontró fuera del
/// archivo (título/artista/álbum limpios, portada y letra descargadas).
class Enrichment {
  const Enrichment({
    this.title = '',
    this.artist = '',
    this.album = '',
    this.coverPath = '',
    this.lyricsPath = '',
    this.source = '',
  });

  final String title;
  final String artist;
  final String album;
  final String coverPath;
  final String lyricsPath;
  final String source;

  bool get isEmpty =>
      title.isEmpty &&
      artist.isEmpty &&
      album.isEmpty &&
      coverPath.isEmpty &&
      lyricsPath.isEmpty;

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (title.isNotEmpty) 'title': title,
    if (artist.isNotEmpty) 'artist': artist,
    if (album.isNotEmpty) 'album': album,
    if (coverPath.isNotEmpty) 'cover': coverPath,
    if (lyricsPath.isNotEmpty) 'lyrics': lyricsPath,
    if (source.isNotEmpty) 'source': source,
  };

  factory Enrichment.fromJson(Map<String, dynamic> json) => Enrichment(
    title: (json['title'] as String?) ?? '',
    artist: (json['artist'] as String?) ?? '',
    album: (json['album'] as String?) ?? '',
    coverPath: (json['cover'] as String?) ?? '',
    lyricsPath: (json['lyrics'] as String?) ?? '',
    source: (json['source'] as String?) ?? '',
  );

  @override
  String toString() =>
      'Enrichment($title · $artist${coverPath.isEmpty ? '' : ' · portada'}'
      '${lyricsPath.isEmpty ? '' : ' · letra'})';
}

/// Guarda el resultado del enriquecimiento en `enrichment.json`.
///
/// La clave es la ruta de la pista. No se modifican los archivos de audio: si
/// el usuario borra el JSON, la biblioteca vuelve a mostrar solo lo incrustado.
class EnrichmentStore {
  EnrichmentStore({File? file})
    : file = file ?? File('${StorageDirectory.current.path}/enrichment.json');

  EnrichmentStore.memory() : file = null;

  final File? file;

  final Map<String, Enrichment> _items = <String, Enrichment>{};
  Future<void>? _loading;

  bool get loaded => _loading != null && _items.isNotEmpty;

  Enrichment? forPath(String path) => _items[path];

  Map<String, Enrichment> get items => Map<String, Enrichment>.unmodifiable(_items);

  Future<void> ensureLoaded() => _loading ??= _load();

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
          _items[key] = Enrichment.fromJson(Map<String, dynamic>.from(value));
        }
      });
    } catch (_) {
      // JSON corrupto o de otra versión: se ignora y se vuelve a generar.
    }
  }

  Future<void> putAll(Map<String, Enrichment> values) async {
    if (values.isEmpty) return;
    _items.addAll(values);
    await save();
  }

  Future<void> save() async {
    final target = file;
    if (target == null) return;
    try {
      await target.parent.create(recursive: true);
      final temp = File('${target.path}.tmp');
      final payload = <String, dynamic>{
        for (final entry in _items.entries) entry.key: entry.value.toJson(),
      };
      await temp.writeAsString(jsonEncode(payload), flush: true);
      await temp.rename(target.path);
    } catch (_) {
      // Sin permisos o disco lleno: la app sigue sin enriquecimiento.
    }
  }
}
