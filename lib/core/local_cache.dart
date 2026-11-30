import 'dart:convert';

import 'session_store.dart';

/// Hash estable de una ruta, para nombrar cachés locales.
///
/// FNV-1a de 64 bits: no necesita paquetes y no cambia entre ejecuciones (a
/// diferencia de `String.hashCode`, que no está garantizado entre versiones).
String stableHash(String input) {
  var hash = 0xcbf29ce484222325;
  for (final unit in utf8.encode(input)) {
    hash ^= unit;
    hash = (hash * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
  }
  return hash.toRadixString(16).padLeft(16, '0');
}

/// Ruta del `.lrc` descargado para una pista (no toca el disco).
///
/// Se guarda en la carpeta privada de la app: en Android el almacenamiento
/// compartido es de solo lectura sin permisos especiales.
String lyricsCachePath(String audioPath) =>
    '${StorageDirectory.current.path}/lyrics/${stableHash(audioPath)}.lrc';
