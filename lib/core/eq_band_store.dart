import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'eq_bands.dart';
import 'session_store.dart';

/// Recuerda cuántas bandas muestra el ecualizador (5, 10, 16, 31 o 36).
///
/// Mismo patrón `.tmp` + `rename` que el resto de almacenes: un archivo roto o
/// con un valor no permitido se ignora y se cae al recuento por defecto.
class EqBandStore {
  EqBandStore({File? file})
    : file = file ?? File('${StorageDirectory.current.path}/eq_bands.json');

  EqBandStore.memory() : file = null;

  final File? file;

  int _bands = EqBandCounts.defaultCount;
  Future<void>? _loading;

  int get bands => _bands;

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
        final bands = (decoded['bands'] as num?)?.toInt();
        if (bands != null && EqBandCounts.isValid(bands)) _bands = bands;
      }
    } catch (_) {
      // Archivo corrupto: se queda con el valor por defecto.
    }
  }

  Future<void> save(int bands) async {
    if (!EqBandCounts.isValid(bands)) return;
    _bands = bands;
    final target = file;
    if (target == null) return;
    try {
      await target.parent.create(recursive: true);
      final temp = File('${target.path}.tmp');
      await temp.writeAsString(
        jsonEncode(<String, Object>{'bands': _bands}),
        flush: true,
      );
      await temp.rename(target.path);
    } catch (_) {
      // Sin disco o permisos: el recuento vale para esta sesión.
    }
  }
}
