import 'library_browse.dart';
import 'player_api.dart';
import 'stats_store.dart';
import 'text_search.dart';

/// Una fila de la búsqueda global: una pista de la biblioteca o del historial.
class SearchHit {
  const SearchHit({
    required this.path,
    required this.title,
    required this.subtitle,
    this.recent = false,
    this.original = '',
  });

  final String path;
  final String title;
  final String subtitle;

  /// Ya sonó alguna vez: viene del historial y va antes que el resto.
  final bool recent;

  /// Nombre original del archivo cuando difiere del título mostrado (por
  /// ejemplo, una pista etiquetada que se encontró por su nombre de disco).
  final String original;

  /// Texto estable para la carátula hexagonal.
  String get seed => subtitle.isEmpty ? title : '$title · $subtitle';
}

/// Busca en la biblioteca escaneada y en el historial, sin tocar disco.
///
/// Ordena primero las coincidencias del historial (lo que el oyente ya conoce)
/// y después el resto de la biblioteca por título. Con la consulta vacía
/// devuelve lo reciente para que la hoja no arranque en blanco. La búsqueda es
/// insensible a mayúsculas y tildes, y mira título, artista, álbum, carpeta y
/// **nombre original del archivo**: así una canción aparece aunque sus
/// etiquetas cambien o falten. Las pistas sin etiqueta conservan el nombre que
/// traían en disco.
List<SearchHit> searchHits({
  required String query,
  required Iterable<LibraryTrack> library,
  required Iterable<HistoryEntry> history,
  int limit = 40,
}) {
  if (limit <= 0) return const <SearchHit>[];
  final needle = normalizeForSearch(query.trim());
  final key = library is List<LibraryTrack> ? library : library.toList();
  var index = _searchIndexes[key];
  if (index == null || index.items.length != key.length) {
    index = _LibraryIndex(key);
    _searchIndexes[key] = index;
  }
  final meta = index.meta;

  final seen = <String>{};
  final recents = <SearchHit>[];
  for (final entry in history) {
    if (entry.path.isEmpty) continue;
    final info = meta[entry.path];
    final original = rawTitleFromPath(entry.path);
    final title = entry.label.isNotEmpty ? entry.label : original;
    final artist = entry.artist.isNotEmpty
        ? entry.artist
        : (info?.artist ?? '');
    final album = info?.album ?? '';
    if (!_matches(needle, <String>[
      title,
      original,
      artist,
      album,
      _folderName(entry.path),
    ])) {
      continue;
    }
    if (!seen.add(entry.path)) continue;
    recents.add(
      SearchHit(
        path: entry.path,
        title: title,
        subtitle: artist,
        recent: true,
        original: original != title ? original : '',
      ),
    );
    if (recents.length >= limit) break;
  }

  final rest = <SearchHit>[];
  for (final indexed in index.items) {
    if (seen.contains(indexed.track.path)) continue;
    if (!indexed.matches(needle)) continue;
    rest.add(
      SearchHit(
        path: indexed.track.path,
        title: indexed.title,
        subtitle: <String>[
          if (indexed.artist.isNotEmpty) indexed.artist,
          if (indexed.album.isNotEmpty && indexed.album != 'Sin álbum')
            indexed.album,
        ].join(' · '),
        original: indexed.original != indexed.title ? indexed.original : '',
      ),
    );
    if (rest.length >= limit) break;
  }
  rest.sort(
    (a, b) =>
        normalizeForSearch(a.title).compareTo(normalizeForSearch(b.title)),
  );
  final all = <SearchHit>[...recents, ...rest];
  return all.length > limit ? all.sublist(0, limit) : all;
}

final Expando<_LibraryIndex> _searchIndexes = Expando<_LibraryIndex>();

class _LibraryIndex {
  _LibraryIndex(Iterable<LibraryTrack> library) {
    final list = library.toList();
    meta = <String, ({String album, String artist})>{};
    for (final album in albumsFromTracks(list)) {
      for (final track in album.tracks) {
        meta[track.path] = (album: album.name, artist: album.artist);
      }
    }
    items = <_IndexedTrack>[for (final track in list) _indexed(track, meta)];
  }

  late final Map<String, ({String album, String artist})> meta;
  late final List<_IndexedTrack> items;

  static _IndexedTrack _indexed(
    LibraryTrack track,
    Map<String, ({String album, String artist})> meta,
  ) {
    final info = meta[track.path];
    final original = track.fileTitle;
    final artist = track.artist.trim().isNotEmpty
        ? track.artist.trim()
        : (info?.artist ?? '');
    final album = track.album.trim().isNotEmpty
        ? track.album.trim()
        : (info?.album ?? '');
    final title = track.hasTags && track.title.isNotEmpty
        ? track.title
        : original;
    return _IndexedTrack(
      track: track,
      original: original,
      title: title,
      artist: artist,
      album: album,
      fields: <String>[
        for (final field in <String>[
          title,
          original,
          artist,
          album,
          _folderName(track.path),
        ])
          if (field.isNotEmpty) normalizeForSearch(field),
      ],
    );
  }
}

class _IndexedTrack {
  const _IndexedTrack({
    required this.track,
    required this.original,
    required this.title,
    required this.artist,
    required this.album,
    required this.fields,
  });

  final LibraryTrack track;
  final String original;
  final String title;
  final String artist;
  final String album;
  final List<String> fields;

  bool matches(String needle) {
    if (needle.isEmpty) return true;
    for (final field in fields) {
      if (field.contains(needle)) return true;
    }
    return false;
  }
}

bool _matches(String needle, Iterable<String> fields) {
  if (needle.isEmpty) return true;
  for (final field in fields) {
    if (field.isEmpty) continue;
    if (normalizeForSearch(field).contains(needle)) return true;
  }
  return false;
}

/// Último tramo de la carpeta de una ruta (el álbum, normalmente).
String _folderName(String path) {
  final cut = path.lastIndexOf(RegExp(r'[/\\]'));
  if (cut <= 0) return '';
  final parent = path.substring(0, cut);
  final slash = parent.lastIndexOf(RegExp(r'[/\\]'));
  return slash <= 0 ? parent : parent.substring(slash + 1);
}
