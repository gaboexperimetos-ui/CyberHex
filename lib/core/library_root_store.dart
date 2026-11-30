import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'session_store.dart';

/// Recuerda la última carpeta escaneada.
///
/// Sirve para volver a buscarla al arrancar o al volver a la app y detectar
/// música nueva sin que el usuario repita el escaneo a mano. Mismo patrón
/// `.tmp` + `rename` que el resto de almacenes; un archivo roto se ignora.
class LibraryRootStore {
  LibraryRootStore({File? file})
    : file = file ?? File('${StorageDirectory.current.path}/library_root.json');

  LibraryRootStore.memory() : file = null;

  final File? file;

  String? _root;

  /// Última carpeta conocida, o `null` si nunca se escaneó nada.
  String? get root => _root;

  Future<String?> load() async {
    final target = file;
    if (target == null) return _root;
    try {
      if (!target.existsSync()) return null;
      final raw = await target.readAsString();
      if (raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['root'] is String) {
        final value = (decoded['root'] as String).trim();
        if (value.isNotEmpty) _root = value;
      }
    } catch (_) {
      // Archivo corrupto o de otra versión: se ignora.
    }
    return _root;
  }

  Future<void> save(String root) async {
    _root = root;
    final target = file;
    if (target == null) return;
    try {
      final temp = File('${target.path}.tmp');
      await temp.writeAsString(jsonEncode({'root': root}), flush: true);
      await temp.rename(target.path);
    } catch (_) {
      // Sin permisos o disco lleno: la app sigue funcionando sin recordar.
    }
  }
}
