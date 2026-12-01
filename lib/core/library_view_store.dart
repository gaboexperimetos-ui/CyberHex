import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'session_store.dart';

/// Recuerda cómo está ordenada la biblioteca y si se ocultan las pistas cortas.
///
/// Sin esto, cada arranque volvía a «Título» y el orden elegido (por ejemplo
/// «Descargas») se perdía. Mismo patrón `.tmp` + `rename` que el resto de
/// almacenes; un archivo roto o de otra versión se ignora.
class LibraryViewStore {
  LibraryViewStore({File? file})
    : file = file ?? File('${StorageDirectory.current.path}/library_view.json');

  LibraryViewStore.memory() : file = null;

  final File? file;

  int _sort = 0;
  bool _hideShort = false;
  Future<void>? _loading;

  /// Índice de [LibrarySort]; la vista lo acota a su enumeración.
  int get sort => _sort;

  bool get hideShort => _hideShort;

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    final target = file;
    if (target == null) return;
    try {
      if (!target.existsSync()) return;
      final raw = await target.readAsString();
      if (raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final sort = (decoded['sort'] as num?)?.toInt();
        if (sort != null) _sort = sort;
        _hideShort = decoded['hideShort'] == true;
      }
    } catch (_) {
      // Archivo corrupto: se queda con los valores por defecto.
    }
  }

  Future<void> save({int? sort, bool? hideShort}) async {
    if (sort != null) _sort = sort;
    if (hideShort != null) _hideShort = hideShort;
    final target = file;
    if (target == null) return;
    try {
      await target.parent.create(recursive: true);
      final temp = File('${target.path}.tmp');
      await temp.writeAsString(
        jsonEncode(<String, Object>{'sort': _sort, 'hideShort': _hideShort}),
        flush: true,
      );
      await temp.rename(target.path);
    } catch (_) {
      // Sin disco o permisos: el orden vale para esta sesión.
    }
  }
}
