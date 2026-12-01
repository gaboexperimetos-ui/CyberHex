import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'session_store.dart';

/// Rutas que el usuario quitó de la biblioteca **sin borrar el archivo**.
///
/// Se guarda solo la ruta. Al reescanear se filtran, así que la pista no vuelve
/// a aparecer aunque el archivo siga en el teléfono. Mismo patrón `.tmp` +
/// `rename` que el resto de almacenes: un JSON roto se ignora.
class HiddenTracksStore {
  HiddenTracksStore({File? file})
    : file =
          file ?? File('${StorageDirectory.current.path}/hidden_tracks.json');

  HiddenTracksStore.memory() : file = null;

  final File? file;

  final Set<String> _paths = <String>{};
  Future<void>? _loading;

  Set<String> get paths => Set<String>.unmodifiable(_paths);

  int get length => _paths.length;

  bool get isEmpty => _paths.isEmpty;

  bool contains(String path) => _paths.contains(path);

  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    final target = file;
    if (target == null) return;
    try {
      if (!target.existsSync()) return;
      final raw = await target.readAsString();
      if (raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      for (final value in decoded) {
        if (value is String && value.isNotEmpty) _paths.add(value);
      }
    } catch (_) {
      // Archivo corrupto: se empieza sin ocultas.
    }
  }

  Future<void> add(String path) async {
    if (path.isEmpty) return;
    await ensureLoaded();
    if (_paths.add(path)) await _save();
  }

  Future<void> remove(String path) async {
    await ensureLoaded();
    if (_paths.remove(path)) await _save();
  }

  Future<void> clear() async {
    await ensureLoaded();
    if (_paths.isEmpty) return;
    _paths.clear();
    await _save();
  }

  Future<void> _save() async {
    final target = file;
    if (target == null) return;
    try {
      await target.parent.create(recursive: true);
      final temp = File('${target.path}.tmp');
      await temp.writeAsString(
        jsonEncode(_paths.toList()..sort()),
        flush: true,
      );
      await temp.rename(target.path);
    } catch (_) {
      // Sin disco o permisos: el ocultado vale para esta sesión.
    }
  }
}
