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
  final meta = <String, ({String album, String artist})>{};
  for (final album in albumsFromTracks(library)) {
    for (final track in album.tracks) {
      meta[track.path] = (album: album.name, artist: album.artist);
    }
  }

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
  for (final track in library) {
    if (seen.contains(track.path)) continue;
    final info = meta[track.path];
    final original = track.fileTitle;
    final artist = track.artist.trim().isNotEmpty
        ? track.artist.trim()
        : (info?.artist ?? '');
    final album = track.album.trim().isNotEmpty
        ? track.album.trim()
        : (info?.album ?? '');
    // Sin etiqueta se respeta el nombre del archivo tal cual, en vez de un
    // título recortado que después es difícil de encontrar.
    final title = track.hasTags && track.title.isNotEmpty
        ? track.title
        : original;
    if (!_matches(needle, <String>[
      title,
      original,
      artist,
      album,
      _folderName(track.path),
    ])) {
      continue;
    }
    rest.add(
      SearchHit(
        path: track.path,
        title: title,
        subtitle: <String>[
          if (artist.isNotEmpty) artist,
          if (album.isNotEmpty && album != 'Sin álbum') album,
        ].join(' · '),
        original: original != title ? original : '',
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
