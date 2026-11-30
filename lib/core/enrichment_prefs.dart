import 'dart:convert';
import 'dart:io';

import 'session_store.dart';

/// Recuerda si ya se preguntó al usuario por portadas, letras y mejor calidad.
///
/// Se guarda aparte de [EnrichmentStore] para que borrar el enriquecimiento no
/// vuelva a disparar el diálogo en cada escaneo.
class EnrichmentPrefs {
  EnrichmentPrefs({File? file})
    : file = file ?? File('${StorageDirectory.current.path}/enrichment_prefs.json');

  EnrichmentPrefs.memory() : file = null;

  final File? file;

  bool _asked = false;
  Future<void>? _loading;

  bool get asked => _asked;

  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    final target = file;
    if (target == null) return;
    try {
      if (!target.existsSync()) return;
      final raw = await target.readAsString();
      if (raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map) _asked = decoded['asked'] == true;
    } catch (_) {
      // Archivo roto: se vuelve a preguntar.
    }
  }

  Future<void> markAsked() async {
    _asked = true;
    final target = file;
    if (target == null) return;
    try {
      await target.parent.create(recursive: true);
      final temp = File('${target.path}.tmp');
      await temp.writeAsString(jsonEncode({'asked': true}), flush: true);
      await temp.rename(target.path);
    } catch (_) {
      // Sin disco: al menos no se repite en esta sesión.
    }
  }
}
