import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'session_store.dart';

/// Recuerda si el onboarding de primer arranque ya se completó y con qué
/// gustos, para no volver a preguntar en cada inicio.
///
/// Mismo patrón `.tmp` + `rename` que el resto de almacenes: un archivo roto
/// se ignora y se vuelve a preguntar una sola vez.
class OnboardingStore {
  OnboardingStore({File? file})
    : file = file ?? File('${StorageDirectory.current.path}/onboarding.json');

  OnboardingStore.memory() : file = null;

  final File? file;

  bool _done = false;
  List<String> _genres = const <String>[];

  /// ¿Ya pasó por el onboarding?
  bool get done => _done;

  /// Gustos elegidos la última vez.
  List<String> get genres => _genres;

  Future<bool> load() async {
    final target = file;
    if (target == null) return _done;
    try {
      if (!target.existsSync()) return false;
      final raw = await target.readAsString();
      if (raw.trim().isEmpty) return false;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        _done = decoded['done'] == true;
        final genres = decoded['genres'];
        if (genres is List) {
          _genres = List<String>.unmodifiable(
            genres.whereType<String>(),
          );
        }
      }
    } catch (_) {
      // Archivo corrupto o de otra versión: se ignora.
    }
    return _done;
  }

  Future<void> save({required List<String> genres}) async {
    _done = true;
    _genres = List<String>.unmodifiable(genres);
    final target = file;
    if (target == null) return;
    try {
      await target.parent.create(recursive: true);
      final temp = File('${target.path}.tmp');
      await temp.writeAsString(
        jsonEncode(<String, Object?>{
          'done': true,
          'genres': _genres,
        }),
        flush: true,
      );
      await temp.rename(target.path);
    } catch (_) {
      // Sin permisos o disco lleno: la app sigue funcionando sin recordar.
    }
  }

  /// Vuelve a preguntar en el siguiente arranque (útil desde Ajustes).
  Future<void> reset() async {
    _done = false;
    _genres = const <String>[];
    final target = file;
    if (target == null) return;
    try {
      if (target.existsSync()) await target.delete();
    } catch (_) {
      // Nada que hacer.
    }
  }
}
