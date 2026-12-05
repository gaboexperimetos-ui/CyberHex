import 'package:flutter/foundation.dart';

/// Señal global que se incrementa cuando una descarga añade música nueva.
///
/// La biblioteca la escucha y reescanea su carpeta, así la pista descargada
/// aparece sin reiniciar la app ni cambiar de pestaña. Es un `ValueNotifier`
/// simple para no acoplar la página de descargas con la de biblioteca.
final ValueNotifier<int> libraryRefresh = ValueNotifier<int>(0);

/// Avisa a quien escuche que el contenido de la biblioteca cambió.
void requestLibraryRefresh() => libraryRefresh.value++;
