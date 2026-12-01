import 'dart:convert';
import 'dart:io';

import 'session_store.dart';

/// Recuerda si ya se preguntó al usuario por portadas, letras y mejor calidad.
///
/// Se guarda aparte de [EnrichmentStore] para que borrar el enriquecimiento no
/// vuelva a disparar el diálogo en cada escaneo. Lleva una versión de pregunta:
/// al cambiarla, las instalaciones viejas vuelven a ver el diálogo una vez.
class EnrichmentPrefs {
  EnrichmentPrefs({File? file})
    : file =
          file ??
          File('${StorageDirectory.current.path}/enrichment_prefs.json');

  EnrichmentPrefs.memory() : file = null;

  /// Sube cuando cambia el texto u opciones del diálogo y conviene volver a
  /// mostrarlo una vez en instalaciones que ya lo habían descartado.
  static const int currentPromptVersion = 2;

  final File? file;

  bool _asked = false;
  int _promptVersion = 0;
  Future<void>? _loading;

  bool get asked => _asked;

  /// `true` si toca mostrar el diálogo (nunca se vio o es de una versión vieja).
  bool get shouldAsk => _promptVersion < currentPromptVersion;

  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    final target = file;
    if (target == null) return;
    try {
      if (!target.existsSync()) return;
      final raw = await target.readAsString();
      if (raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        _asked = decoded['asked'] == true;
        final stored = (decoded['prompt'] as num?)?.toInt();
        // Sin campo `prompt` pero con `asked`, venía de la versión 1.
        _promptVersion = stored ?? (_asked ? 1 : 0);
      }
    } catch (_) {
      // Archivo roto: se vuelve a preguntar.
    }
  }

  Future<void> markAsked() async {
    _asked = true;
    _promptVersion = currentPromptVersion;
    final target = file;
    if (target == null) return;
    try {
      await target.parent.create(recursive: true);
      final temp = File('${target.path}.tmp');
      await temp.writeAsString(
        jsonEncode(<String, Object>{
          'asked': true,
          'prompt': currentPromptVersion,
        }),
        flush: true,
      );
      await temp.rename(target.path);
    } catch (_) {
      // Sin disco: al menos no se repite en esta sesión.
    }
  }
}
