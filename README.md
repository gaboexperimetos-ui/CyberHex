# CyberHex

Reproductor de música nativo para **Linux y Android**: motor propio en **Zig +
C23** con FFmpeg para decodificar, y **UI Flutter** que lo consume por FFI.

Por defecto, todo ocurre en local: no hay cuentas ni telemetría. La integración
opcional con Study Platform usa una conexión autenticada en `localhost`.

```
┌──────────────────────────────┐
│  Flutter (Dart)              │  lib/ui, lib/core/native_player.dart
│  play · pausa · seek · EQ    │
└──────────────┬───────────────┘
               │  FFI (libcyberhex_core.so)
┌──────────────▼───────────────┐
│  Núcleo Zig + C23            │  core/src/root.zig
│  · hilo decodificador        │  core/src/{audio,decode_ffmpeg}.c
│  · ring buffer de 4 s        │
│  · EQ de 36 bandas (seqlock) │  core/src/eq.zig
│  · FFT, stretch, ReplayGain  │
│  · letras, biblioteca, marcas│
└──────────────────────────────┘
```

## Estado

El núcleo exporta **180 funciones** y la app las alcanza **todas** por FFI:
cola editable con gapless y crossfade, repeat/shuffle, velocidad y tono,
espectro, ReplayGain y normalización R128, limitador, crossfeed, temporizador,
dispositivos de salida, carátulas múltiples, letras LRC, biblioteca incremental,
marcadores persistentes y hojas CUE.

La interfaz adaptable para celular y PC incluye reproducción, biblioteca local
con búsqueda, cola, modos de reproducción, letras, ajustes de DSP, visualizador
de espectro, forma de onda por pista, metadatos y EQ real de 36 bandas. La cola,
la posición y los ajustes de reproducción se restauran automáticamente en el
mismo dispositivo; la sesión vuelve pausada.

El **Audio Lab** contiene todo el DSP en tiempo real: 9D espacial con velocidad
y profundidad (velocidad 0 lo deja **fijo en un punto**), karaoke (VocalCut),
coro (hasta 4 voces), ancho/punch estéreo, crossfeed Bauer, modo noche, paisaje
sonoro (lluvia, marrón, vinilo), detector de BPM, exportación de WAV con DSP
aplicado y hojas CUE.

La referencia completa de la API está en [`core/API.md`](core/API.md).

## Integración local con Study Platform

CyberHex ofrece una API REST y un servidor MCP stateless en
`http://127.0.0.1:8765`; ambos escuchan solo en loopback y exigen una clave
`Authorization: Bearer`. La clave se genera al iniciar y se guarda con
almacenamiento seguro; se puede copiar desde **Ajustes → Conectar con Study
Platform**. No compartas esa clave: permite controlar el reproductor y su cola.

La REST v1 expone:

| Método y ruta | Función |
|---|---|
| `GET /api/v1/status` | Estado y metadatos de la pista actual |
| `GET /api/v1/library?q=<texto>` | Buscar en la biblioteca ya escaneada |
| `GET /api/v1/queue` | Leer la cola |
| `POST /api/v1/command` | `play`, `pause`, `toggle`, `next`, `previous` o `seek` |
| `POST /api/v1/volume` | Definir volumen entre `0` y `1` |
| `POST /api/v1/queue` | Añadir pista indexada, reproducir/eliminar por índice o vaciar |

Todas las rutas requieren `Authorization: Bearer <clave>`. Añadir pistas solo
acepta rutas devueltas por la biblioteca escaneada. El MCP en `/mcp` publica
`cyberhex_status`, `cyberhex_search_library`, `cyberhex_queue`,
`cyberhex_control` y `cyberhex_queue_add`.

Study Platform puede exponer las herramientas MCP `cyberhex_status`,
`cyberhex_library_search`, `cyberhex_queue`, `cyberhex_playback`,
`cyberhex_set_volume` y `cyberhex_queue_add`, respaldadas por la REST local.
Configura allí `CYBERHEX_API_URL=http://127.0.0.1:8765` y
`CYBERHEX_API_KEY=<clave copiada desde CyberHex>`.

Para el sentido inverso, configura el endpoint MCP de Study Platform
(`http://127.0.0.1:8090/mcp` por defecto) y su `CUSTOM_MCP_API_KEY` en los
ajustes de CyberHex. La conexión se prueba con `initialize` y `tools/list`;
las credenciales se almacenan de forma segura.

## Requisitos

| Para… | Necesitas |
|---|---|
| La app | Flutter (stable) con Dart ≥ 3.14 |
| El núcleo en Linux | Zig 0.17. FFmpeg (`ffmpeg`) **opcional**: sin él compila con miniaudio (WAV/FLAC/MP3/OGG) |
| El núcleo en Android | Zig 0.17 + Android NDK (API 29). FFmpeg estático opcional (una vez) |

## Compilar y ejecutar en Linux (escritorio)

### Desarrollo (con hot reload)

```bash
flutter pub get
flutter run -d linux        # usa Flutter para compilar el runner + el núcleo
```

`flutter run` sigue funcionando para desarrollo: la carpeta `linux/flutter/`
conserva los ficheros que Flutter necesita (`generated_plugin_registrant.cc`,
`generated_plugins.cmake`) aunque ya no haya `CMakeLists.txt`. Si Flutter se
queja de que falta el `CMakeLists.txt`, regenera la carpeta con
`flutter create --platforms=linux .` (respeta el código existente).

### Build de release solo con Zig (sin CMake, ninja ni Flutter)

```bash
zig build -Drelease=true        # bundle completo en zig-out/
./zig-out/cyberhex
```

El `build.zig` del root orquesta todo:

1. Compila el núcleo nativo (`libcyberhex_core.so`) con `core/build.zig`.
2. Ejecuta `flutter assemble` (AOT `libapp.so` + `flutter_assets/`) — **sin**
   invocar CMake.
3. Compila el runner C++ (`linux/runner/*.cc` + `file_selector_linux`) con Zig y
   lo enlaza contra el motor Flutter y GTK.
4. Copia todo al bundle: `cyberhex`, `lib/libflutter_linux_gtk.so`,
   `lib/libcyberhex_core.so`, `lib/libapp.so`, `data/icudtl.dat`,
   `data/flutter_assets/`.

El runner lleva `RPATH=$ORIGIN/lib`, así que no hace falta `LD_LIBRARY_PATH`.

### Opciones de `zig build`

| Opción | Descripción |
|---|---|
| `-Drelease=true` | Bundle AOT de producción (por defecto en CI) |
| `-Drelease=false` | Bundle debug (usa `kernel_blob.bin`, sin AOT) |
| `-Ddecoder=auto\|ffmpeg\|miniaudio` | Decodificador del núcleo |
| `-Dtarget=<triple>` | Cross-compilar el núcleo (Windows, macOS, Android…) |
| `-Dflutter=<ruta>` | Ruta al binario `flutter` (por defecto: el de PATH) |
| `-Dprefix=<dir>` | Directorio de instalación (por defecto: `zig-out`) |

Steps: `zig build` (bundle completo), `zig build core` (solo el núcleo),
`zig build runner` (solo el runner C++), `zig build flutter` (solo
`flutter assemble`).

### Instalar en Arch Linux

Dependencias (repos oficiales + AUR para Flutter):

```bash
sudo pacman -S --needed base-devel flutter zig pkgconf \
  gtk3 ffmpeg alsa-lib libpulse fontconfig libxkbcommon libglvnd
```

Paquete nativo con `.desktop` e icono incluidos:

```bash
cd packaging/linux
makepkg -si
cyberhex                  # o desde el menú de aplicaciones
```

El `PKGBUILD` instala la app en `/usr/lib/cyberhex/`, el lanzador en
`/usr/share/applications/` y el icono en `hicolor/scalable/apps/`. Para probar
sin instalar:

```bash
zig build -Drelease=true
./zig-out/cyberhex
```

## Empaquetar en Windows y macOS

Linux se lo guisa solo (CMake), pero Windows y macOS no tienen integración en el
repo: los dos scripts compilan el núcleo con Zig, llaman a `flutter build` y
dejan la biblioteca dinámica junto al ejecutable del bundle (que es donde la
busca el cargador).

```powershell
# Windows (PowerShell 5.1+); antes, una vez: flutter create --platforms=windows .
.\packaging\windows\build_windows.ps1                    # -Decoder auto|ffmpeg|miniaudio
```

```bash
# macOS (Xcode + Flutter + Zig); antes, una vez: flutter create --platforms=macos .
./packaging/macos/build_macos.sh                       # --decoder ... --skip-flutter
```

En macOS el script ajusta el `install_name` a `@rpath`, añade el rpath del bundle
si falta y vuelve a firmar en ad-hoc (tocar la biblioteca invalida la firma).
Ninguno de los dos se ha podido ejecutar en el entorno del agente: si algo baila,
el mensaje de error dice qué falta.

## Integración continua

`.github/workflows/ci.yml` corre en cada `push` y en cada pull request:

- **core**: Zig 0.17.1, `zig build test -Ddecoder=miniaudio` y `zig build smoke`.
- **static**: XML del manifiesto, sintaxis de los scripts de empaquetado y el
  propio YAML.
- **app**: `flutter pub get`, `flutter analyze` (solo fallan los errores) y
  `flutter test`.

## Compilar el APK

```bash
# Solo la primera vez: FFmpeg estático para arm64-v8a (~10-20 min)
cd core && ./build_ffmpeg_android.sh arm64-v8a && cd ..

# APK
flutter build apk --release
```

La tarea de Gradle `buildCyberHexCore` compila el `.so` antes del APK y
**solo se recompila si cambian los fuentes**. Si ya tienes el `.so` en
`android/app/src/main/jniLibs/arm64-v8a/` o no tienes el NDK a mano:

```bash
flutter build apk --release --android-project-arg=skipCoreBuild=true
```

Sin FFmpeg estático se puede compilar el núcleo con el backend miniaudio
(menos formatos: WAV, FLAC, MP3 y OGG/Vorbis); `build.zig` lo detecta solo y
avisa si falta el estático:

```bash
cd core && zig build -Dandroid-ffmpeg=false
```

### Qué incluye el APK

- Motor nativo `arm64-v8a` (Zig + C23) generado por la tarea `buildCyberHexCore`.
- Icono adaptativo propio (hexágono) para Android 8+.
- Permisos de **biblioteca de audio** (`READ_MEDIA_AUDIO` en 13+,
  `READ_EXTERNAL_STORAGE` hasta 12) y `WAKE_LOCK` para que no se corte con la
  pantalla apagada.
- Pendiente para que sea "de bolsillo" al 100 %: `MediaSession` + servicio en
  primer plano (`mediaPlayback`) con controles en la notificación, y las
  pantallas de biblioteca/cola.

El APK empaqueta solo `arm64-v8a` (Redmi Note 13 / Snapdragon 685). Para otros
ABI hay que pasar los argumentos a `build_android.sh` y ajustar `abiFilters`
en `android/app/build.gradle.kts`.

## Estructura

```
lib/
  main.dart                 arranque de la app
  theme.dart                paleta y ThemeData
  core/native_player.dart   bindings FFI (única frontera con el núcleo)
  ui/player_page.dart       pantalla del reproductor
  ui/audio_lab_sheet.dart   hoja de efectos DSP (9D, karaoke, coro, noche…)
  ui/eq_sheet.dart          hoja del ecualizador (36 bandas)
core/
  include/cyberhex_core.h   API C pública
  src/root.zig              motor, hilo decodificador, cola, eventos
  src/dsp_spatial.zig       9D espacial, karaoke, coro, crossfeed, noche
  src/eq.zig, fft.zig       EQ de 36 bandas y FFT
  src/stretch.zig           velocidad/tono sin cambiar el otro
  src/*.c                   audio (miniaudio), decodificadores, biblioteca…
  build.zig                 build de escritorio y tests
  build_android.sh          build del .so para Android
  third_party/ffmpeg-src/   fuentes de FFmpeg (no se compilan en cada build)
```

## Pruebas

```bash
cd core && zig build test     # 63 tests: EQ, FFT, 9D, karaoke, coro, cadena DSP
cd core && zig build smoke    # motor real: niveles, pausa, loop A-B, eventos
flutter test                  # 359 tests: tema, reproductor, Audio Lab, cola, descargas
```

## Notas legales

- **FFmpeg** se enlaza de forma estática y sin `--enable-gpl`, es decir bajo
  **LGPL v2.1 o posterior**. Si distribuyes un APK con ese binario, la LGPL
  exige poder reenlazarlo: publica el código de CyberHex y las instrucciones
  (`build_ffmpeg_android.sh`) junto al binario.
- **miniaudio** y **dr_libs** son de dominio público / MIT-0.
- Las tipografías **Poppins** y **Righteous** son SIL OFL 1.1.

## Licencia

MIT. Ver [`LICENSE`](LICENSE).
