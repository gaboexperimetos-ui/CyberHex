# Bitácora de ejecución

Registro **append-only**: una entrada por turno, la más nueva arriba. Cada
entrada dice qué se pidió, qué se hizo, cómo se verificó, qué commits salieron y
qué quedó abierto. El estado consolidado está en [`INFORME.md`](INFORME.md).

Formato:

```
## AAAA-MM-DD · turno N · <título>
- PEDIDO:
- HECHO:
- VERIFICADO:
- NO VERIFICABLE AQUÍ:
- COMMITS:
- ABIERTO / RIESGOS:
```

---

## 2026-12-09 · turno · Notificaciones: ducking garantizado y diagnóstico

- **PEDIDO:** tras el arreglo anterior, una notificación seguía parando la
  música.
- **DIAGNÓSTICO:** en `dumpsys audio` la notificación de SystemUI pide
  `GAIN_TRANSIENT_MAY_DUCK` (`req=3`) y el sistema entrega a CyberHex
  `code: -3` (`CAN_DUCK`). La petición de foco de la app aparecía con
  `flags=0x2` (`PAUSES_ON_DUCKABLE_LOSS`), señal de que en ese momento corría un
  proceso con el código viejo. El bytecode compilado sí tiene
  `setWillPauseWhenDucked(false)` (`iconst_0`).
- **HECHO:**
  - `AUDIOFOCUS_LOSS_TRANSIENT` ahora distingue: si el audio está en modo
    llamada (`MODE_IN_CALL/IN_COMMUNICATION/RINGTONE`) pausa; cualquier otro
    aviso (apps que piden `GAIN_TRANSIENT` para su propio sonido) hace ducking.
  - `CAN_DUCK` sigue haciendo ducking.
  - Se añaden marcas `Log.i` («servicio creado», «cambio de foco=», «pido foco
    willPauseWhenDucked=false») para verificar en el teléfono qué código corre y
    qué evento llega.
- **VERIFICADO:** pendiente de instalar (el dispositivo se desconectó del USB
  durante la sesión). APK release arm64 `1.2.33+41` compilado.
- **NO VERIFICABLE AQUÍ:** la prueba real de notificación hasta reconectar el
  teléfono; con `adb logcat -s CyberHex.Media` se verá el cambio de foco.
- **COMMITS:** pendiente.
- **ABIERTO / RIESGOS:** si el teléfono sigue entregando lo que parece una
  pausa, el log dirá si llega `-1/-2/-3` y podremos ajustar sin adivinar.

---

## 2026-12-09 · turno · Las notificaciones ya no pausan la música

- **PEDIDO:** cada vez que llegaba una notificación se paraba la música; eso no
  debe pasar.
- **CAUSA:** `AudioFocusRequest` se construía con `setWillPauseWhenDucked(true)`,
  así que Android convertía el aviso de una notificación (pérdida transitoria
  «may duck») en una pérdida de foco normal y el servicio pausaba. Además las
  ramas `LOSS_TRANSIENT` y `LOSS_TRANSIENT_CAN_DUCK` hacían lo mismo.
- **HECHO:** `setWillPauseWhenDucked(false)` y ramas separadas: una notificación
  o un aviso de navegación hacen **ducking** (volumen al 25 % un momento) y la
  reproducción sigue; una llamada, nota de voz o vídeo (`LOSS_TRANSIENT`) sí
  pausa y se reanuda al recuperar el foco. Se restaura el volumen al pausar,
  parar o recuperar el foco.
- **VERIFICADO:** APK release arm64 `1.2.32+40` compilado e instalado en el
  Redmi (`ci8dx8bmemsss4jr`).
- **NO VERIFICABLE AQUÍ:** el aviso real de una notificación en el teléfono; hay
  que probarlo con una notificación mientras suena música.
- **COMMITS:** pendiente.
- **ABIERTO / RIESGOS:** si una app pide foco «para siempre» mientras suena una
  notificación, el ducking se mantiene hasta que la suelte; en ese caso el
  volumen queda bajo hasta el siguiente `GAIN`.

---

## 2026-12-09 · turno · Buscar por el nombre original y respetar pistas sin etiqueta

- **PEDIDO:** que la búsqueda encuentre las canciones por el **nombre original
  del archivo** (el de disco), porque así es más difícil que se pierdan; y que
  las pistas que no están etiquetadas conserven de quién son y el nombre que
  traían.
- **HECHO:**
  - **Nombre de disco:** nueva `rawTitleFromPath()` (sin limpiar) y
    `LibraryTrack.fileTitle`. `searchHits` y el filtro de la biblioteca miran
    ahora también el nombre original, la carpeta y el artista/álbum deducidos,
    además del título/etiqueta.
  - **Sin etiqueta:** en la búsqueda, una pista sin tags muestra su **nombre de
    archivo tal cual** (no el título recortado) y conserva el artista deducido
    de la carpeta. Si una pista etiquetada se encuentra por su nombre de disco,
    ese nombre aparece como línea secundaria para no confundirla.
  - Se mantiene `cleanTrackName` para los títulos normales; solo cambia lo que
    se busca y lo que se muestra cuando no hay etiquetas.
- **VERIFICADO:** `flutter analyze` sin errores en los archivos tocados;
  `flutter test --no-pub` **351/351** (dos pruebas nuevas: búsqueda por nombre
  original y pista sin etiquetas).
- **NO VERIFICABLE AQUÍ:** el comportamiento táctil del teclado en el teléfono.
- **COMMITS:** pendiente.
- **ABIERTO / RIESGOS:** en una biblioteca muy grande, buscar por carpeta puede
  devolver más resultados; el límite de 40 sigue recortando la lista.

---

## 2026-12-09 · turno · Interfaz tipo Mochy: barra flotante, Buscar/Perfil y hero deslizable

- **PEDIDO:** la interfaz todavía no se parecía a Mochy; hacer todo: barra y
  pestañas, Inicio y reproductor.
- **HECHO:**
  - **Barra y pestañas:** la barra inferior pasa a ser una **píldora flotante de
    cristal** (desenfoque, borde y sombra) con las cuatro pestañas de Mochy:
    **Inicio, Buscar, Biblioteca y Perfil**. La barra lateral de escritorio usa
    los mismos destinos.
  - **Buscar como pestaña:** `SearchSheet` gana modo `embedded` y nace
    `SearchPage`, el mismo buscador global (biblioteca + historial + descargar)
    a pantalla completa, sin cerrarse al reproducir.
  - **Perfil:** nueva `ProfilePage` con tu sello, pistas/reproducciones/horas y
    accesos a Listas, Radio, Streaming, Estadísticas y Ajustes. Ya no hacen
    falta pestañas propias para Listas y Ajustes.
  - **Inicio con hero deslizable:** cuando hay pista y mezclas, el hero se pasa
    con el dedo entre «lo que suena» y una o dos mezclas destacadas, con puntos
    de página; con una sola diapositiva se queda como estaba.
  - **Reproductor:** la carátula se **encoge** al mantenerla pulsada (antes de
    abrir el selector de estilos) y junto al título aparece el **sello del
    formato** real (FLAC/MP3/OPUS…). El gesto de bajar para cerrar ya existía.
  - Se actualizan los atajos Ctrl/⌘+1..4 al nuevo orden de pestañas.
- **VERIFICADO:** `flutter analyze` sin errores; `flutter test --no-pub`
  **349/349** (nueva prueba del hero deslizable; Buscar/Perfil comprobados en
  el test del armazón); APK release arm64 `1.2.30+38` compilado.
- **NO VERIFICABLE AQUÍ:** sin teléfono conectado no se puede ver el efecto de
  cristal real de la barra ni el encogido de la carátula al tacto.
- **COMMITS:** pendiente.
- **ABIERTO / RIESGOS:** en ventanas muy estrechas el texto del hero de mezcla
  puede recortarse; el cristal de la barra sobre contenido de color se aprecia
  mejor en el dispositivo.

---

## 2026-12-09 · turno · Crossfade audible, Laboratorio tocable y exportar/recomendar

- **PEDIDO:** el crossfade «no se nota en lo más mínimo»; el Laboratorio tenía
  botones que no se podían tocar y el estilo no acababa de cuadrar; exportar
  playlists; que la app recuerde y recomiende música; que el widget muestre la
  misma pista que la app y que play/pausa haga lo que pinta.
- **HECHO:**
  - **Crossfade:** se reiniciaba a 0 en cada arranque porque
    `AudioSettings.withoutLabEffects()` lo colapsaba a neutro. Ahora se conserva
    entre sesiones (es una preferencia de transición, no un efecto de sonido).
    El cruce equal-power en el motor ya era correcto; era el ajuste el que se
    perdía.
  - **Laboratorio:** la hoja entera se reconstruía en cada tic de posición
    (80 ms) porque escuchaba al `PlayerController` completo; eso se comía los
    toques. Ahora solo se repinta al cambiar un ajuste de audio
    (`addAudioListener`) o de pista, con un notificador propio.
  - **Exportar WAV (Android):** `getSaveLocation` no existe en Android y el
    botón parecía muerto. Se escribe en Descargas (con acceso a archivos ya
    declarado) o en la carpeta privada, y siempre se muestra la ruta.
  - **Playlists:** se pueden exportar también las listas inteligentes
    (`onExport` y menú ya no se ocultan). Nueva lista «Para ti» calculada con
    artistas favoritos + lo nunca escuchado.
  - **Recomendaciones en Inicio:** nueva mezcla automática «Para ti» (artistas
    que más suenan, sin repetir lo recién escuchado, relleno con lo no oído).
  - **Widget:** el botón central manda `play`/`pause` explícito según lo que
    pinta, en vez de `toggle`, para no invertir la acción si la caché y el motor
    se hubieran desincronizado.
- **VERIFICADO:** `flutter analyze` sin errores; `flutter test --no-pub`
  348/348; `flutter build apk --release` arm64 (34,7 MB) compila los cambios
  Kotlin (`MediaBridge`, `MediaSessionService`, `MainActivity`,
  `CyberHexWidgetProvider`).
- **NO VERIFICABLE AQUÍ:** no hay teléfono conectado (`adb devices` vacío); el
  cruce solo se puede escuchar en el dispositivo, igual que los toques del
  widget.
- **COMMITS:** pendiente.
- **ABIERTO / RIESGOS:** el cruce manual al pulsar «siguiente» sigue siendo un
  corte (el crossfade del motor se aplica al final natural de la pista); si se
  quiere también al saltar, hay que tocar el camino de `skip_req`.

---

## 2026-12-08 · turno · Reproductor estilo Mochy: nueve estilos y selector al mantener pulsado

- **PEDIDO:** el reproductor aún no se parecía al de Mochy; faltaba el
  «player styles» con su experiencia.
- **HECHO:**
  - `PlayerLayout` pasa de 4 estilos propios a los **9 de Mochy**:
    Flagship, Clásico, Tocadiscos, iPod, Póster, Línea de tiempo, Letras,
    Nocturno y Vídeo, cada uno con su descripción.
  - **Selector de estilos**: mantener pulsada la carátula abre una hoja con
    rejilla de tarjetas (icono, nombre y pista de qué hace); al elegir se
    guarda y se repinta al instante. También están en Ajustes → Reproductor.
  - **Flagship** (por defecto): portada a sangre de fondo y panel de **vidrio
    líquido** (`BackdropFilter`) con título, barra, transporte y herramientas.
  - **Tocadiscos**: vinilo girando sobre un plato con brazo; **iPod**: rueda
    clásica (arriba/anterior, abajo/siguiente, lados ±10 s, centro play);
    **Póster** portada grande; **Línea de tiempo** barra y tiempos al frente;
    **Letras** muestra la línea que suena y abre la letra completa al tocar;
    **Nocturno** reloj grande que se actualiza solo; **Vídeo** portada a
    pantalla completa.
  - La lógica de controles se extrajo a piezas reutilizables (`_seekBlock`,
    `_transportRow`, `_volumeRow`, `_toolStrip`) para no duplicar.
- **VERIFICADO:** `flutter test --no-pub` **348/348**; `flutter analyze` sin
  errores en `player_page.dart` y `theme.dart`; `flutter build apk --release`
  OK (34.7 MB, `versionCode 36`, `targetSdk 36`).
- **NO VERIFICABLE AQUÍ:** aspecto real en el teléfono (`adb devices` y mDNS
  vacíos al cerrar). Posibles ajustes finos de espaciado tras verlo en pantalla.
- **VERSIÓN:** `1.2.28+36`.

---

## 2026-12-08 · turno · Streaming con reproductor web dentro de la app y acceso directo

- **PEDIDO:** el streaming «aún no se siente»; se quiere algo tipo cliente de
  YouTube Music (temas de YouTube y Spotify) con una interfaz más cuidada.
- **HECHO:**
  - Nuevo `lib/ui/web_music_page.dart`: carga la **web oficial** de YouTube
    Music, Spotify, SoundCloud y Bandcamp en un `WebView` dentro de CyberHex,
    con barra propia
    (atrás, recargar, abrir en la app oficial), progreso de carga, fondo del
    tema y pantalla de error con reintento. No se extrae ni descifra audio:
    reproduce el propio servicio, así que respeta DRM y términos.
  - `StreamingPage` reorganizada en dos bloques: **Dentro de la app**
    (YouTube Music / Spotify web) y **Tus servidores** (Subsonic/Navidrome,
    Jellyfin, Plex), con tarjetas propias (`_WebServiceTile`) y estado vacío
    claro.
  - Acceso directo: nueva tarjeta **Streaming** en «Explorar» del Inicio
    (`HomePage.onOpenStreaming`), cableada desde `HomeShell` con un
    `StreamingStore` propio. Ya no hay que entrar por el menú ⋮ de Biblioteca.
  - Dependencia `webview_flutter 4.14.1`.
- **VERIFICADO:** `flutter test --no-pub` **348/348**; `flutter analyze` sin
  errores en los archivos tocados; `flutter build apk --release` OK
  (34.7 MB, `versionCode 35`, `targetSdk 36`).
- **NO VERIFICABLE AQUÍ:** reproducción real del WebView en teléfono: `adb
  devices` y mDNS vacíos al cerrar el turno. Se sabe que Google puede bloquear
  el login dentro de un WebView; queda el botón «Abrir en la app oficial».
- **VERSIÓN:** `1.2.27+35`.

---

## 2026-12-08 · turno · Widget y aviso sincronizados, widget y logo con más carácter

- **PEDIDO:** el widget/notificación mostraba otra canción mientras la app
  reproducía la correcta; el widget y el logo eran demasiado simples.
- **HECHO:**
  - **Causa del desfase:** `PlaybackCache.save` solo escribía la carátula
    cuando había una nueva, así que una pista sin portada heredaba la de la
    anterior; además la caché solo la escribía el servicio. Ahora
    `MediaBridge` es el único escritor (funciona aunque el servicio aún no
    exista) y `save` borra el archivo cuando la pista no trae carátula, con
    firma por `contentHashCode` para no reescribir la misma portada en cada
    latido. El widget refleja título, artista, álbum y portada reales.
  - Widget **4x1** (40 dp) rediseñado: carátula redondeada, título,
    «artista · tiempo», progreso fino e iconos de transporte propios.
  - Widget **4x2** (110 dp) rediseñado: carátula grande redondeada, título,
    artista + tiempo total, progreso y transporte grande; todo cabe en el alto.
  - Notificación: icono de estado propio (`ic_stat_cyberhex`, silueta blanca)
    en vez del foreground a color, que se veía como un manchón.
  - Logo: `ic_launcher_foreground` nuevo (hexágono + ecualizador de cinco
    barras), capa `monochrome` para iconos con tema (Android 13+) y PNG
    heredados regenerados para API < 26.
- **VERIFICADO:** `flutter test --no-pub` **348/348**; `flutter analyze` sin
  errores (36 avisos info preexistentes en tests); `flutter build apk --release`
  OK (34.3 MB, `versionCode 34`, `targetSdk 36`), con los dos receivers de
  widget, `MediaSessionService`, `ic_stat_cyberhex`, `ic_launcher_monochrome`
  y los layouts 4x1/4x2 presentes en el APK.
- **NO VERIFICABLE AQUÍ:** confirmación visual en teléfono real: `adb devices`
  y mDNS vacíos, sin Android por USB.
- **VERSIÓN:** `1.2.26+34`.

---

## 2026-12-07 · turno · Velocidad de reproducción a un toque

- **PEDIDO:** más funciones «a lo Mochy» y más divertido de usar.
- **HECHO:**
  - **`SpeedSheet`** (`lib/ui/speed_sheet.dart`): chips 0.5×–2× y botón
    «Volver a 1×». El motor ya estira el tiempo sin cambiar el tono; antes solo
    se llegaba desde el Laboratorio de audio. Ahora está en el menú del
    reproductor (**«Velocidad de reproducción»**), que es donde uno la busca.
  - La velocidad forma parte de `AudioSettings`, así que la sesión la recuerda.
- **VERIFICADO:** `flutter analyze` sin errores; **3 tests nuevos** en
  `test/speed_sheet_test.dart` (formato `1×`/`1.5×`/`0.25`, preset que cambia
  la velocidad del motor, y «Volver a 1×»).
- **NO VERIFICABLE AQUÍ:** efecto audible en teléfono; sigue sin dispositivo en
  `adb devices` (el USB no enumera: `lsusb` no ve ningún Android).
- **ABIERTO / RIESGOS:** ninguno funcional; la hoja reutiliza el `setSpeed` ya
  probado por el Laboratorio.

---

## 2026-12-07 · turno · Temporizador para dormir con desvanecido

- **PEDIDO:** más funciones «a lo Mochy» y que la app sea más divertida de usar.
- **HECHO:**
  - **`SleepTimer`** (`lib/core/sleep_timer.dart`): dos modos —**duración**
    (5, 10, 15, 30, 45, 60, 90 min) y **fin de la pista**—. En los últimos 8 s
    baja el volumen de forma progresiva y, al pausar, lo **devuelve a su valor
    original**. Cancelar también lo restaura. Detecta el fin de pista por
    posición o, si el motor no da duración, por cambio de título.
  - **Vive en el armazón** (`HomeShell`), no en la pantalla del reproductor:
    cerrar el reproductor a pantalla completa **no cancela** la cuenta atrás.
  - **UI:** icono de luna en la cabecera (se enciende con el temporizador
    activo) y panel `SleepTimerSheet` con presets, «al terminar la pista»,
    interruptor de desvanecido, cuenta atrás y botón de cancelar.
- **VERIFICADO:** `flutter test --no-pub` (suite completa) y **7 tests nuevos**
  en `test/sleep_timer_test.dart`: vence a tiempo, no antes; fin de pista por
  posición; fin de pista por cambio de canción sin duración; desvanecido y
  restauración del volumen; cancelación; formato `mm:ss`/`h:mm:ss`; y el panel
  arma la cuenta atrás al tocar un preset. `flutter analyze` sin errores.
- **NO VERIFICABLE AQUÍ:** el desvanecido audible real en un teléfono (sin
  dispositivo en `adb devices`).
- **ABIERTO / RIESGOS:** durante el desvanecido se mueve el volumen principal;
  si el usuario lo cambia en esos 8 s, el temporizador lo pisa hasta terminar o
  cancelar.

---

## 2026-12-07 · turno · Plataformas externas: Spotify, YouTube Music y 13 más

- **PEDIDO:** modo streaming que funcione «como cliente» de YouTube Music,
  Spotify y todas las plataformas posibles.
- **HECHO:**
  - **Honestidad técnica primero:** se probó `youtube_explode_dart` 3.1.0
    contra YouTube real. La **búsqueda y el manifiesto respondieron**, pero la
    descarga del audio devolvió **HTTP 403** en esta red (protección anti-bot de
    `googlevideo`); la librería reintenta sin resolverlo. Se **quitó la
    dependencia** en vez de publicar un «cliente» que no reproduce y afirmar que
    sí. Spotify/Apple/YouTube Music siguen sin API de audio para terceros.
  - **Hub de 15 plataformas** (`lib/core/services/external_platforms.dart` +
    `lib/ui/platforms_page.dart`): Spotify, YouTube Music, YouTube, Apple Music,
    Deezer, Tidal, SoundCloud, Amazon Music, Qobuz, Bandcamp, Audiomack,
    Mixcloud, Pandora, iHeartRadio y TuneIn. Construye la URL de búsqueda
    codificada (tildes y espacios incluidos) y la abre en la app oficial o en el
    navegador.
  - **Entradas:** Biblioteca → Más → «Plataformas externas», acción en la
    pantalla Streaming y **«Abrir en otra plataforma»** en el menú del
    reproductor, que llega con `título + artista` de la pista actual ya escrito.
  - **Apertura nativa:** nuevo método `openUrl` en el canal
    `cyberhex/storage` (Android `ACTION_VIEW` con `FLAG_ACTIVITY_NEW_TASK`); en
    escritorio usa `open`/`xdg-open`/`rundll32`. El abridor es inyectable y
    **nunca lanza**: devuelve `false` y la UI avisa.
- **VERIFICADO:** `flutter analyze` **0 errores**; **9 tests nuevos** en
  `test/external_platforms_test.dart` (URL por plataforma, tildes, consulta
  vacía, abridor inyectado y widget que toca Spotify) → **9/9**; resto de la
  suite en la verificación de cierre de esta entrada.
- **NO VERIFICABLE AQUÍ:** apertura real del enlace en un teléfono (no hay
  dispositivo en `adb devices`) y reproducción con credenciales reales de
  Subsonic/Jellyfin/Plex.
- **ABIERTO / RIESGOS:** Android puede mostrar un selector si varias apps
  reclaman el `https`; no se descifra DRM ni se extrae audio de estas
  plataformas por diseño. YouTube podría funcionar desde una IP residencial,
  pero no se puede prometer ni se simuló.

---

## 2026-12-07 · turno · Modo streaming: Subsonic/Navidrome, Jellyfin y Plex

- **PEDIDO:** más funciones a lo Mochy y un modo streaming que funcione como
  cliente de YouTube Music, Spotify y «todas las plataformas posibles».
- **HECHO:**
  - **Subsistema de streaming** (`lib/core/services/streaming_sources.dart`):
    modelo de servidor, clientes HTTP y parsers para **Subsonic/Navidrome**
    (compatible con Airsonic, Gonic y Ampache), **Jellyfin** y **Plex**.
    Incluye búsqueda, URL de flujo, autenticación (Jellyfin obtiene token;
    Plex usa `X-Plex-Token`) y descarga con progreso a archivo temporal.
  - **Pantalla Streaming** (`lib/ui/streaming_page.dart`) accesible desde
    Biblioteca → Más → «Streaming (Subsonic, Jellyfin, Plex)»: alta de
    servidores (persistidos en `streaming.json`), búsqueda y reproducción con
    el mismo motor, EQ y letras de la música local. Añade un servidor con
    nombre, tipo, URL, usuario/contraseña o token.
  - **Honestidad de plataformas:** Spotify, Apple Music y YouTube Music **no**
    reproducen audio en apps de terceros (DRM + términos). No se simula un
    cliente que no puede existir: los catálogos integrados son los que tienen
    API abierta y audio accesible.
- **VERIFICADO:** `flutter test --no-pub` **329/329** (9 tests nuevos: JSON de
  servidor, parser Subsonic, token y pistas Jellyfin, pistas y `Part` de Plex,
  URL de flujo, alta/baja en el almacén); `flutter analyze` **0 errores** ni
  avisos nuevos.
- **NO HECHO / SIGUIENTE:** Spotify/Apple/YouTube Music quedan fuera por DRM y
  términos; si se quieren, el camino legal es «abrir en la app» o importar
  metadatos, no audio. Falta probar contra un servidor real desde el teléfono.
- **ABIERTO / RIESGOS:** la reproducción baja el archivo completo antes de
  sonar (el motor abre archivos, no URLs); en redes lentas se nota la espera.
  No se probó con credenciales reales.

---

## 2026-12-07 · turno · Letras palabra por palabra desde LRCLIB y estilos de reproductor

- **PEDIDO:** continuar con lo de Mochy: karaoke real con cualquier canción y
  los «player styles».
- **HECHO:**
  - **Karaoke desde LRCLIB:** LRCLIB publica un campo `lyricsfile` (YAML) con
    tiempos por palabra cuando `hasWordSync` es `true`. `LyricsService` ahora
    lo convierte a LRC mejorado (`<mm:ss.xx>palabra`) y lo guarda como `.lrc`;
    de ahí pasa al parser y a la vista karaoke ya existente. Si la pista solo
    tiene tiempos por línea, se conserva el `syncedLyrics` de siempre (que sí
    trae traducciones bilingües).
  - **Cliente identificado:** las peticiones a LRCLIB mandan `User-Agent`
    (CyberHex/1.2.21), como pide el servicio para los límites de peticiones.
  - **4 estilos de reproductor** (`PlayerLayout`: Clásico, Minimal, Inmersivo y
    Nocturno) con selector en Ajustes → Reproductor y persistencia en
    `theme.json`. Minimal reduce la carátula, Inmersivo la pone a sangre de
    fondo, Nocturno la oculta para escuchar a oscuras.
- **VERIFICADO:** `flutter test --no-pub` **320/320** (nuevos tests de
  conversión `lyricsfile` → LRC con palabras y de líneas sin palabras);
  `flutter analyze` sin errores.
- **NO HECHO / SIGUIENTE:** el streaming de catálogo (YouTube Music) sigue sin
  implementar. El karaoke palabra por palabra solo se enciende si LRCLIB tiene
  la pista marcada como `hasWordSync`; las demás siguen resaltando la línea.
- **ABIERTO / RIESGOS:** falta confirmación auditiva de los presets de graves y
  del refuerzo al 300 %. Los estilos nuevos no se probaron uno a uno en el
  teléfono.

---

## 2026-12-07 · turno · Interfaz a lo Mochy: 31 temas y letras palabra por palabra

- **PEDIDO:** mejorar la interfaz tomando como base Mochy Music; plataforma
  híbrida con streaming opcional; letras sincronizadas palabra por palabra;
  audio lab mejor; y una cantidad grande de temas.
- **HECHO:**
  - **31 temas** (antes 13): se añaden Grafito, Nord, Drácula, Gruvbox, Rosa
    Pine, Monokai, Lavanda, Menta, Melocotón, Volcán, Real, Caramelo, Matrix,
    Latte, Moca, Hielo, Vaporwave y Terminal. El selector de Ajustes los pinta
    solo porque recorre `CyberHexThemeId.values`.
  - **Letras palabra por palabra**: el parser entiende LRC mejorado
    (`<mm:ss.xx>palabra`), guarda `LyricWord` por línea y `wordIndexAt()`.
    `LrcWriter` vuelve a escribir las marcas. `LyricsPage` pinta karaoke: las
    palabras cantadas en acento y las que faltan atenuadas; se actualiza al
    cambiar de palabra, no en cada tick.
  - **Audio Lab**: ya supera al de Mochy (9D, crossfeed Bauer, karaoke, modo
    noche, ReplayGain, velocidad, tono, refuerzo, paisajes, S16, gapless,
    crossfade, exportar WAV). No se tocó el motor en este turno.
- **VERIFICADO:** `flutter test --no-pub` **318/318** (nuevo test de palabra por
  palabra y de ida/vuelta del LRC; test de temas actualizado a 31 y comprobando
  que cada tema resuelve su paleta); `flutter analyze` sin errores.
- **NO HECHO / SIGUIENTE:** streaming de catálogo tipo Mochy (YouTube Music).
  No es una pantalla: hace falta cliente InnerTube, extracción de stream,
  caché y una decisión legal. Hoy ya hay streaming opcional real (radio por
  URL, Internet Archive, Jamendo/FMA y WebDAV). El "player styles" de Mochy
  (9 diseños) queda como siguiente fase de interfaz.
- **ABIERTO / RIESGOS:** el karaoke depende de que la fuente traiga marcas por
  palabra; con LRC normal solo se resalta la línea. Los temas nuevos no se
  probaron uno a uno en el teléfono.

---

## 2026-12-06 · turno · Los graves del EQ ya no fallan (sin limitador que bombee)

- **PEDIDO:** después del arreglo anterior, el ecualizador sigue fallando con
  los bajos, y bastante.
- **DIAGNÓSTICO:** el arreglo anterior normalizaba la cascada pero dejaba subir
  +3 dB y confiaba en el limitador. Ese limitador tiene **ataque instantáneo y
  liberación de 0.2 s**: con graves rítmicos la ganancia cae de golpe en cada
  golpe y sube despacio entre ellos. Esa modulación es el «bombeo» que suena
  como distorsión justo en los bajos. Además el pico neto seguía por encima de
  0 dBFS en pistas maestreadas al límite.
- **HECHO:**
  - `applyEqPreset` compensa ahora **todo** el pico de la cascada más 1 dB de
    margen (`preamp = -(pico + 1)`), así la respuesta máxima queda bajo 0 dBFS
    para cualquier señal y no hace falta limitar.
  - El limitador del EQ se **apaga** (`setEqLimiter(false)`): deja de bombear
    en los graves. El limitador sigue reservado al refuerzo de volumen, que lo
    gestiona `NativePlayer` por su cuenta.
  - Si la curva no refuerza nada (Plano o solo cortes) el preamp se queda en 0,
    sin bajar el volumen por nada.
- **VERIFICADO:** `flutter test --no-pub` **316/316** (nuevo test que comprueba
  que el pico neto queda ≤ 0 dBFS y que el limitador no se enciende); `flutter
  analyze` sin errores. APK release compilado.
- **NO VERIFICABLE AQUÍ:** la escucha en el Redmi; el dispositivo no estaba
  conectado.
- **COMMITS:** (este turno).
- **ABIERTO / RIESGOS:** los presets ahora bajan el nivel general (es lo que
  evita el recorte); si se quieren más fuertes sin distorsión, hay que subir el
  volumen del teléfono o bajar el refuerzo de los graves. Los sliders manuales
  no recalculan el preamp.

---

## 2026-12-06 · turno · La música vuelve tras TikTok al apagar la pantalla

- **PEDIDO:** escuchando música, abrir TikTok la pausa (bien), pero al apagar
  el teléfono la música no vuelve y el usuario se queda sin nada.
- **DIAGNÓSTICO:** TikTok pide el foco con `AUDIOFOCUS_GAIN` (pérdida
  **definitiva**). El servicio pausaba, abandonaba el foco y no volvía a
  pedirlo; el sistema ya no entrega `AUDIOFOCUS_GAIN` después de una pérdida
  definitiva, así que nada disparaba la reanudación. Al bloquear el teléfono,
  TikTok deja de sonar, pero CyberHex seguía pausado para siempre.
- **HECHO:**
  - En `AUDIOFOCUS_LOSS` se recuerda la pausa (`pausedForFocus`) aunque se
    abandone la petición, para poder reintentar.
  - Nuevo receptor de `ACTION_SCREEN_OFF`: al apagar la pantalla, si la pausa
    la provocó otra app, se vuelve a pedir foco y se reanuda (`play`). Si el
    foco aún no está libre, se deja pendiente.
  - Al volver a la app (`MainActivity.onResume`) se intenta lo mismo por si el
    usuario cierra TikTok sin bloquear el teléfono.
  - Una pausa manual (app, notificación, casco) cancela la reanudación
    pendiente; `shutdownPlayback` también la limpia. Al arrancar la
    reproducción con foco concedido se limpia el estado pendiente.
- **VERIFICADO:** APK release compilado (Kotlin compila); `flutter test`
  pendiente en este turno. La prueba auditiva en el Redmi queda para el usuario.
- **NO VERIFICABLE AQUÍ:** el dispositivo `ci8dx8bmemsss4jr` no estaba
  conectado, así que no se pudo instalar ni reproducir el flujo real.
- **COMMITS:** (este turno).
- **ABIERTO / RIESGOS:** si MIUI congela el proceso en segundo plano, habrá que
  marcar CyberHex como «sin restricciones» de batería. Si TikTok se queda
  sonando con la pantalla apagada, CyberHex le quitaría el foco al reanudar.

---

## 2026-12-06 · turno · El EQ ya no distorsiona (normalización de la cascada)

- **PEDIDO:** algunas canciones suenan muy distorsionadas / «se corrompen muy
  feo» después de aplicar los presets fuertes del ecualizador.
- **CAUSA:** las 36 bandas del núcleo son filtros *peaking* con Q=4.0 y se
  solapan. Al interpolar los anclajes, las bandas vecinas se suman: un preset
  que anuncia **+9 dB** medía **+16.5 dB** reales en los graves (Hip-Hop +15.8,
  Electrónica +12.4, Rock +10.9). El preamp solo restaba la mitad del anclaje
  (−4.5 dB), así que el pico pasaba de 0 dBFS y el dispositivo recortaba la
  onda: eso es la «corrupción» que se oía.
- **HECHO:**
  - `EqPreset.cascadePeakDb` mide la respuesta real sumada de la cascada
    (réplica de los biquads del motor en Dart).
  - `EqPreset.normalizedGainsFor` escala cada preset para que su pico real
    coincida con el refuerzo anunciado (+9 dB son +9 dB). La forma de la curva
    se conserva, solo deja de pasarse de nivel.
  - `applyEqPreset` compensa el preamp según el pico real (`peak − 3 dB`, deja
    subir 3 dB para que el preset se note) y enciende el limitador del motor
    mientras haya refuerzos.
  - `setEqLimiter(bool)` implementado en `PlayerApi`/`NativePlayer`/
    `PlayerController`/`FakePlayer`; se combina con el limitador del refuerzo
    de volumen para que apagar uno no apague el otro. `resetEq` lo apaga.
- **VERIFICADO:** `flutter test --no-pub` **315/315** (nuevos tests de
  `cascadePeakDb`, `normalizedGainsFor` y del limitador en la hoja);
  `flutter analyze` sin errores nuevos.
- **NO VERIFICABLE AQUÍ:** la escucha final; el dispositivo `ci8dx8bmemsss4jr`
  no estaba conectado al compilar.
- **COMMITS:** (este turno).
- **ABIERTO / RIESGOS:** si aún se oye saturación en pistas grabadas al límite,
  el siguiente paso es bajar el *target* de normalización a +6 dB o añadir un
  control manual de preamp en la hoja del EQ.

---

## 2026-12-06 · turno · EQ según tu oído y elegir cuántas bandas

- **PEDIDO:** añadir algo para que el ecualizador se base en el oído del
  usuario y que se pueda elegir de cuántas bandas es el EQ.
- **HECHO:**
  - **Número de bandas elegible:** 5, 10, 16, 31 o 36, con chips en la hoja del
    EQ. El motor sigue con sus 36 bandas; la interfaz agrupa las del núcleo por
    frecuencia (bandas más anchas = menos «plano» y más fácil de agarrar). Por
    defecto 10. Se recuerda en `eq_bands.json` (`EqBandStore`).
  - `EqBandLayout`/`buildEqLayout` reparten las 36 bandas del núcleo en las
    visibles (cada banda del motor cae en exactamente una visible). Los presets
    se siguen aplicando a las 36, así no pierden su curva.
  - **«EQ según tu oído»**: el botón de la prueba de audición se llama así.
    Corregido un fallo de la compensación: las bandas que la prueba **no toca**
    se marcaban como no oídas y se reforzaban +12 dB; ahora se marcan como oídas
    y solo se compensa lo que el usuario dice que no oye.
  - Ajustes y Audio Lab muestran el EQ sin decir «36 bandas» a secas.
- **VERIFICADO:** `flutter test --no-pub` **313/313**; `flutter analyze` sin
  errores nuevos. APK release compilado e instalado.
- **NO VERIFICABLE AQUÍ:** el número de bandas se probó con dobles; la calidad
  de la compensación depende de que la prueba se haga con música con energía en
  todas las bandas.
- **COMMITS:** (este turno).
- **ABIERTO / RIESGOS:** con pocas bandas, mover una aplana su zona entera (es
  el comportamiento esperado de un EQ gráfico). Si se quiere, el siguiente paso
  sería un selector de pendiente suave en vez de escalones.

---

## 2026-12-06 · turno · Ecualizador más contundente (menos plano)

- **PEDIDO:** el ecualizador se oye muy plano; las bandas están muy juntas y los
  cambios apenas se notan. Pregunta qué hay que subir más.
- **HECHO:**
  - **Presets más marcados:** las curvas pasan de ±2–6 dB a refuerzos de hasta
    +9 dB y recortes de hasta −8 dB. Rock, Hip-Hop, Graves, Electrónica y
    Reggaetón ahora tienen graves y agudos claramente por encima de los medios;
    Vocal/Podcast recortan el retumbe y suben la presencia. La diferencia entre
    presets ya se oye.
  - **Compensación de nivel (preamp):** al aplicar un preset se baja la señal
    antes del banco la mitad del refuerzo máximo (`EqPreset.maxBoostDb`), para
    que el pico no recorte con las curvas nuevas sin quitar el efecto.
    `PlayerController.setEqPreamp` nuevo; `resetEq` vuelve el preamp a 0.
  - **Bandas más anchas:** el ancho de cada banda pasa de 36 a 46 dp para que se
    pueda agarrar el slider con el dedo y la curva se vea menos apretada.
  - **Botón «Restablecer»** en la hoja del EQ (además del preset «Plano»).
- **VERIFICADO:** `flutter test --no-pub` **307/307**; `flutter analyze` sin
  errores nuevos (solo avisos previos). APK release compilado e instalado.
- **NO VERIFICABLE AQUÍ:** la ganancia real percibida depende del altavoz/
  audífonos y del volumen; el preamp se probó con el doble, no oyendo el equipo.
- **COMMITS:** (este turno).
- **ABIERTO / RIESGOS:** el EQ tiene 36 bandas fijas del núcleo; si con esto
  sigue pareciendo plano, el siguiente paso sería agrupar en ~10 bandas anchas
  para tocar una zona entera de una vez. Con refuerzos grandes conviene subir el
  volumen del equipo; el limitador solo se activa con el refuerzo de volumen.

---

## 2026-12-06 · turno · Seleccionar varias canciones y mejorar la mejor versión

- **PEDIDO:** poder seleccionar varias canciones a la vez para borrarlas o hacer
  cosas en bloque; la interfaz aún no es perfecta y la búsqueda de portadas,
  letras y mejor versión no es perfecta.
- **HECHO:**
  - **Selección múltiple en la biblioteca:** pulsación larga sobre una pista
    entra en modo selección. Tocar marca/desmarca; la cabecera muestra cuántas
    hay, **Todas** / **Ninguna** y una barra inferior con reproducir, añadir a la
    cola, marcar favoritas, quitar de la biblioteca y borrar del teléfono. El
    borrado en bloque pide una sola confirmación y resume cuántos se borraron.
  - `PlayerController.hideTracks` y `deleteTracks`: quitan/borran varias pistas
    con un único aviso a la UI. `deleteTracks` limpia la cola y devuelve los
    fallos con el nombre del archivo.
  - **Mejor versión:** Internet Archive devuelve ítems, no pistas, y su orden a
    veces ponía delante un concierto o un recopilatorio. `rankForQuery` ordena
    los resultados por parecido con lo escrito y `bestCandidateFor` elige el
    archivo cuyo nombre coincide, no el primer FLAC. En empate gana FLAC.
  - **Letras:** LRCLIB se consulta primero con duración y, si no hay, sin ella y
    con el título solo; entre los resultados se elige el que mejor coincide con
    título y artista en vez del primero con letra.
- **VERIFICADO:** `flutter test --no-pub` **306/306**; `flutter analyze` sin
  errores (solo avisos previos de otros archivos). APK release compilado e
  instalado en el Redmi.
- **NO VERIFICABLE AQUÍ:** la calidad real de las portadas/letras y el acierto
  de «mejor versión» dependen de las APIs y de cómo estén escritas las etiquetas;
  la selección múltiple se probó con dobles, no tocando el teléfono.
- **COMMITS:** (este turno).
- **ABIERTO / RIESGOS:** si una pista no tiene artista en las etiquetas, la
  portada y la letra siguen dependiendo del título; los audios de Internet
  Archive con nombres genéricos (`track01`) no se pueden emparejar mejor.

---

## 2026-12-05 · turno · Extraer la música de los vídeos (eligiendo cuáles)

- **PEDIDO:** si hay un MP4, sacar su música cuando el contenido es música y no
  vídeo; o mejor, preguntar cuál se quiere transformar.
- **HECHO:**
  - El menú **Más** de la biblioteca gana **Extraer música de vídeos**. Abre un
    selector con los vídeos del teléfono (MediaStore, los más recientes
    primero), filtro por nombre/carpeta, casillas y botón **Extraer N**.
  - El canal nativo `cyberhex/storage` añade `listVideos` y `extractAudio`.
    `extractAudio` usa `MediaExtractor` + `MediaMuxer`: **copia** la pista de
    audio a un `.m4a` sin recodificar (rápido y sin pérdida), fuera del hilo de
    UI. El vídeo original no se modifica.
  - Los `.m4a` se guardan en `Music/CyberHex` y la señal `libraryRefresh` hace
    que la biblioteca los descubra sin reiniciar. Si el vídeo no tiene audio o
    su códec no cabe en M4A, se avisa y no se deja un archivo roto.
  - Se pide `READ_MEDIA_VIDEO` (Android 13+) junto al resto de permisos; en
    escritorio la página explica que solo está en Android.
- **VERIFICADO:** `flutter test --no-pub` **300/300** (incluye la página con un
  extractor falso: lista, selecciona, extrae y el caso sin vídeos);
  `flutter analyze` sin errores. El APK release compila Kotlin + Flutter.
- **NO VERIFICABLE AQUÍ:** la extracción real de un MP4 concreto necesita el
  teléfono desbloqueado y tocar la UI; además depende de que su audio sea AAC
  (lo habitual en MP4/MOV). Para WebM/Opus habría que recodificar.
- **COMMITS:** (este turno).
- **ABIERTO / RIESGOS:** si la biblioteca está limitada a una carpeta que no
  contiene `Music/CyberHex`, lo extraído no aparecerá hasta elegir esa carpeta;
  la extracción no copia etiquetas ni carátula del vídeo (el título sale del
  nombre del archivo).

---

## 2026-12-05 · turno · Separar la música de las notas de voz de WhatsApp

- **PEDIDO:** la biblioteca y las mezclas confunden la música con los audios de
  WhatsApp; que no se mezclen.
- **HECHO:**
  - `isWhatsAppVoiceNotePath` marca como no-música las rutas de
    `WhatsApp Voice Notes`, los nombres `PTT-…`/`PTT_…`, los `.amr` y los
    `opus/ogg` de `WhatsApp Audio`. Los audios compartidos que sí son música
    (`mp3/m4a` en `WhatsApp Audio`) se conservan.
  - El recorrido nativo descarta esas rutas antes de leer etiquetas, así que no
    entran en la biblioteca, la búsqueda, las mezclas, los artistas ni los
    álbumes.
  - Al restaurar la caché también se filtran las notas de voz: una caché creada
    antes de este cambio deja de mostrarlas aunque todavía no se haya reescaneado.
- **VERIFICADO:** `flutter test --no-pub` **297/297** (incluye los dos casos de
  `isWhatsAppVoiceNotePath`); `flutter analyze` sin errores.
- **NO VERIFICABLE AQUÍ:** que desaparezcan de la lista instalada lo confirma la
  captura tras el arranque en frío.
- **COMMITS:** (este turno).
- **ABIERTO / RIESGOS:** la heurística es por ruta y extensión; un `.amr` de
  música raro se descartaría y una nota de voz renombrada fuera de las carpetas
  de WhatsApp podría colarse.

---

## 2026-12-05 · turno · Buscar una canción y bajarla en un paso (portada + letra)

- **PEDIDO:** escribiendo solo el nombre de la canción, encontrar la original en
  mejor calidad, con portada y letra, y descargarla en un solo paso.
- **HECHO:**
  - La búsqueda global (`SearchSheet`) muestra, en cuanto hay texto, el botón
    **Descargar la mejor versión**. Abre la página de descargas con la consulta y
    `autoBest`.
  - `DownloaderPage.autoBest`: busca, toma el primer resultado con audio (hasta
    tres intentos), elige el mejor archivo (`parseFiles` deja FLAC/MP3 primero)
    y lo baja sin pasos intermedios. Antes de buscar resuelve la carpeta de la
    biblioteca con `LibraryRootStore`, así lo descargado cae donde se escanea
    aunque se abra desde Inicio.
  - Al terminar, `applyTags` escribe título/artista/álbum y busca la portada en
    iTunes; después `_saveLyrics` pide la letra a LRCLIB y la guarda en la caché
    privada (`lyrics/<hash>.lrc`), en LRC si hay tiempos o en texto plano si no.
    `LyricsParser.loadForAudio` ya lee esa ruta, así aparece en el reproductor.
  - `library_refresh.dart` añade una señal global; la biblioteca la escucha y
    reescanea en silencio, de modo que la pista descargada aparece sin reiniciar
    ni cambiar de pestaña.
- **VERIFICADO:** `flutter test --no-pub` **294/294** (incluye «autoBest busca y
  descarga en un toque»); `flutter analyze` sin errores.
- **NO VERIFICABLE AQUÍ:** la disponibilidad real de una canción concreta en
  Internet Archive/LRCLIB depende de sus catálogos; si no hay pista o letra, la
  descarga sigue y se avisa en pantalla.
- **COMMITS:** (este turno).
- **ABIERTO / RIESGOS:** `autoBest` toma el primer resultado relevante, no
  compara varias ediciones; si la primera no es la versión «de estudio», el
  usuario puede abrir el ítem y elegir otro archivo.

---

## 2026-12-05 · turno · Arranque sin reescanear y Inicio con artistas y mezclas

- **PEDIDO:** abrir la app (entrar a la biblioteca) sigue siendo lento; el Inicio
  no es la mejor interfaz; que se creen playlists solas y se separe todo por
  artistas y álbumes.
- **HECHO:**
  - La caché de biblioteca guarda ahora `scannedAt` (epoch ms). Al arrancar, si
    la lista cacheada se escaneó hace menos de 5 min (todo el almacenamiento) o
    20 s (una carpeta concreta), se pinta y **no se recorre el teléfono**. El
    reescaneo queda para la reanudación, el botón manual y las descargas.
  - `library_browse.dart` gana `artistsFromTracks`: agrupa por etiqueta de
    artista o, si no hay, por la carpeta de encima del álbum, ordenado por
    número de pistas.
  - El Inicio añade una barra para buscar/descargar, una fila de **mezclas
    automáticas** (Descubrimiento, Mezcla CyberHex y un mix por artista) y una
    fila de **Artistas** que abre la biblioteca filtrada por ese artista. El
    orden de secciones pasa a: hero, búsqueda, mezclas, recién añadido,
    artistas, sigue escuchando, álbumes.
  - `LibraryPage` acepta `focusArtist`; el armazón (`home_shell`) lo conecta
    igual que el foco de álbum.
- **VERIFICADO:** `flutter test --no-pub`
  `test/home_sections_test.dart test/library_page_test.dart
  test/library_cache_store_test.dart` (**21/21**) y `flutter analyze` sin
  errores nuevos.
- **NO VERIFICABLE AQUÍ:** la mejora real de tiempo de apertura la valida el
  usuario; el primer arranque tras instalar sigue construyendo la caché.
- **COMMITS:** (este turno).
- **ABIERTO / RIESGOS:** las mezclas se recalculan en cada build a partir de la
  lista en memoria; con bibliotecas muy grandes conviene memorizarlas, pero el
  cálculo es O(n) y solo se rehace al cambiar la lista o la reproducción.

---

## 2026-12-05 · turno · Barra del mini-reproductor y recorrido con d_type

- **PEDIDO:** al cambiar de pista la barra de reproducción no se actualiza; la
  app y la biblioteca van muy lentas.
- **HECHO:**
  - La barra de progreso del mini-reproductor se calculaba dentro del
    `AnimatedBuilder` del controller, pero `position` es un `ValueNotifier`
    aparte que cambia en cada tick sin notificar al controller. Por eso se
    quedaba congelada hasta el siguiente cambio de snapshot. Ahora `_Progress`
    la escucha con `ValueListenableBuilder` y avanza de verdad.
  - El recorrido nativo usa `ent->d_type` en vez de hacer `stat` a cada entrada
    del almacenamiento emulado. Solo se pide `stat` a los archivos de audio
    (para tamaño y fecha) y a las entradas `DT_UNKNOWN`/enlaces. En el Redmi
    `d_type` viene completo (`unknown=0`), así que se ahorra un `stat` por cada
    archivo y carpeta no musical.
- **VERIFICADO:** `flutter test --no-pub` **293/293**; `flutter analyze` sin
  errores nuevos; `zig build test` y `zig build test-library` OK. En el Redmi
  (Android 16, 1547 audios en el almacenamiento): con «Acceso a todos los
  archivos» concedido la biblioteca pasa de 169 a **940 pistas** visibles
  (el resto vive en `Android/data`, inaccesible incluso con ese permiso) y el
  escaneo termina en segundos; la barra verde del mini-reproductor avanza
  mientras suena la pista.
- **NO VERIFICABLE AQUÍ:** la sensación final de velocidad la valida el usuario
  abriendo la app varias veces (la caché de 1.2.8 hace instantánea la lista).
- **COMMITS:** (este turno).
- **ABIERTO / RIESGOS:** sin «Acceso a todos los archivos» solo se ven los
  archivos que expone `READ_MEDIA_AUDIO` (en el Redmi, 169). El permiso se
  concede en Ajustes > Aplicaciones > CyberHex > Acceso a todos los archivos.

---

## 2026-12-04 · turno · Biblioteca instantánea y escaneo sin O(n²)

- **PEDIDO:** cada vez que se abre la biblioteca tarda muchísimo.
- **HECHO:**
  - El deduplicado del núcleo era O(n²): por cada archivo nuevo recorría toda
    la biblioteca normalizando nombres. Ahora usa cubos por identidad
    normalizada (`id_buckets`), así que solo compara las copias del mismo
    título; el escaneo queda O(n) medio. El tamaño se toma del `stat` que ya
    hacía el recorrido, sin volver a pedirlo.
  - `LibraryCacheStore` guarda en disco la última lista escaneada
    (`library_cache.json`). Al arrancar se pinta al instante y el reescaneo
    silencioso la reemplaza cuando termina; ya no se ve una pantalla en blanco
    esperando a recorrer todo el almacenamiento.
  - El indicador de carga solo aparece si todavía no hay nada que mostrar; con
    la caché visible, la lista sigue en pantalla mientras se actualiza.
  - La biblioteca ahora lee la **portada incrustada** en el archivo: al
    escanear se extrae a `covers/<hash>.img` y se guarda su ruta en la caché de
    etiquetas y en la lista. Así una canción descargada con carátula la enseña
    sin depender del enriquecimiento por red. Si no trae portada, se queda el
    hexágono de la marca.
- **VERIFICADO:** `flutter test --no-pub` **292/292**; `flutter analyze` sin
  errores nuevos (38 avisos informativos preexistentes); `zig build test` y
  `zig build test-library` OK, incluidos los casos de deduplicado (conserva la
  de mayor tamaño, no descarta homónimas distintas). Prueba de portada
  incrustada: un `LibraryTrack` con `coverPath` pinta `Image.file` en la lista.
- **NO VERIFICABLE AQUÍ:** cuánto tarda el primer escaneo completo en el Redmi
  con miles de archivos; la caché elimina la espera a partir del segundo
  arranque, pero el primero tras instalar sigue recorriendo el teléfono.
- **COMMITS:** (este turno).
- **ABIERTO / RIESGOS:** la caché puede quedar desfasada hasta que termina el
  reescaneo; se corrige sola al terminar. Si el usuario cambia de carpeta, la
  caché de la anterior se ignora por la comprobación de `root`.

---

## 2026-12-04 · turno · Descargas con nombre real y portada

- **PEDIDO:** que las canciones descargadas muestren su nombre real y tengan
  carátula, no el nombre crudo del archivo.
- **HECHO:**
  - `DownloadTags` y `AudioDownloader.applyTags`: al bajar una pista se escriben
    título, artista, álbum, año y género dentro del MP3/FLAC, y se incrusta la
    portada. Se respeta lo que ya traiga el archivo; solo se rellenan huecos.
  - `findCover` busca la carátula en iTunes (sin clave) a 600×600 con una
    puntuación de similitud. Si no hay coincidencia razonable, la descarga se
    queda sin portada en vez de poner una equivocada; sin red no rompe nada.
  - El buscador nombra los archivos «Artista - Título.ext» y muestra ese nombre
    en la lista de archivos y en el mensaje. El onboarding etiqueta igual sus
    diez canciones.
- **VERIFICADO:** `flutter test --no-pub` **289/289**; `flutter analyze` sin
  errores nuevos (38 avisos informativos preexistentes). Prueba real contra
  iTunes: portada de 104 119 bytes descargada e incrustada en un MP3 de prueba,
  y leída después con `TagEditor.read`.
- **NO VERIFICABLE AQUÍ:** la percepción visual final en el teléfono (portada en
  el reproductor y la notificación) y que iTunes tenga carátula para
  grabaciones antiguas de Internet Archive; cuando no la tiene se deja sin
  portada.
- **COMMITS:** (este turno).
- **ABIERTO / RIESGOS:** iTunes es un catálogo comercial; para grabaciones muy
  raras puede no haber coincidencia. La carátula se incrusta al descargar, así
  que no depende del enriquecimiento posterior.

---

## 2026-12-04 · turno · La reproducción sobrevive al cambio de app

- **PEDIDO:** que CyberHex no se cierre ni desaparezca al pasar a TikTok y que
  la música se pause cuando otra app toma el audio.
- **DIAGNÓSTICO:** TikTok pide foco con `AUDIOFOCUS_GAIN` (permanente), así que
  CyberHex recibe `AUDIOFOCUS_LOSS`, no una pérdida transitoria. El código
  pausaba, abandonaba el foco y retiraba el primer plano en el acto; MIUI
  aprovechaba ese hueco para matar el proceso. Resultado: sin notificación, sin
  servicio y sin nadie a quien reanudar.
- **HECHO:**
  - `MediaSessionService`: en `AUDIOFOCUS_LOSS` se pausa y **no** se reanuda
    sola (correcto para una pérdida definitiva), pero el servicio **sigue en
    primer plano** (`keepForegroundOnPause`). La notificación permanece y se
    puede deslizar para cerrar (`deleteIntent` → `ACTION_STOP`).
  - En pérdidas transitorias (`LOSS_TRANSIENT`/`CAN_DUCK`) se conserva la
    petición de foco y el `AUDIOFOCUS_GAIN` sigue reanudando sola, como antes.
  - Solo una pausa manual del usuario retira el primer plano.
- **VERIFICADO EN EL REDMI (24049RN28L, Android 16):**
  - Reproduciendo → abrir TikTok: CyberHex pasa a `PAUSED`, conserva
    `isForeground=true`, PID vivo y notificación `cyberhex_playback`.
  - Volver a CyberHex → `play`: vuelve a `PLAYING` y recupera el foco de audio.
  - `flutter test --no-pub` **287/287**; `flutter analyze` sin errores nuevos
    (38 avisos informativos preexistentes); APK `1.2.6+14` compilado (34.0 MB).
- **NO VERIFICABLE AQUÍ:** la percepción auditiva final y el caso de una app que
  reproduzca audio **sin pedir foco** (Android no avisa; no hay API pública
  fiable para detectarlo). En la prueba, TikTok sí pidió foco.
- **COMMITS:** (este turno).
- **ABIERTO / RIESGOS:** si MIUI vuelve a matar el proceso tras horas en
  segundo plano, conviene marcar CyberHex como «sin restricciones» de batería.

---

## 2026-12-04 · turno · Ruido de fondo, borrado real, descarga en un toque y bienvenida

- **PEDIDO:** quitar el ruido de fondo, que se pueda borrar cualquier pista,
  un buscador que descargue «de una vez» y un onboarding que pregunte gustos y
  baje diez canciones confirmadas.
- **HECHO:**
  - **Ruido:** ReplayGain era el único efecto activo por defecto. Se apaga al
    arrancar (`AudioSettings`, `NativePlayer`, motor Zig) y se acota a +6 dB en
    `root.zig`; por encima de ahí solo subía el siseo de las grabaciones bajas.
  - **Borrado:** `StorageDirectory.deleteFile` pasa por el canal nativo
    `cyberhex/storage` → `deleteAudioFile`, que intenta `File.delete()` y cae a
    `MediaStore` si el archivo está indexado. Si falla, el mensaje explica si
    falta «Acceso a todos los archivos». `deleteTrack` usa esa vía.
  - **Buscador:** cada resultado de Internet Archive trae un botón que baja la
    mejor copia (FLAC/MP3 primero) sin abrir el ítem. Lo descargado va a la
    carpeta de la biblioteca y la página reescanea al volver.
  - **Onboarding:** `OnboardingStore` + `OnboardingPage`. Pregunta gustos,
    propone hasta diez canciones con nombre y artista, deja destildar, pide
    confirmación y las descarga con progreso. Si no hay red permite entrar sin
    descargar. Se muestra solo en producción, nunca con controlador inyectado.
- **VERIFICADO:** `flutter test` → **287/287**; `flutter analyze` sin issues en
  los archivos tocados; núcleo Android recompilado (`build_android.sh`);
  APK `1.2.5+13` compilado (34.0 MB).
- **NO VERIFICABLE AQUÍ:** la instalación en el Redmi: `adb devices` no vio el
  teléfono en este turno. La confirmación auditiva del ruido y la descarga real
  contra Internet Archive quedan para el usuario.
- **COMMITS:** (este turno).
- **ABIERTO / RIESGOS:** si alguna pista aún se oye con siseo, revisar sus
  etiquetas ReplayGain; el borrado en tarjeta SD puede seguir limitado por el
  sistema aunque haya acceso total.

---

## 2026-12-02 · turno · Sonido limpio al arrancar y el sello de la marca

- **PEDIDO:** «hay muchas canciones que aún suenan raro que otro reproductor
  no» y «aún sigue sin ser perfecto el logo, mejóralo».
- **HECHO:**
  - **Causa probable del sonido raro:** el Laboratorio guardaba **todos** sus
    efectos en `session.json` (velocidad, tono, refuerzo de volumen, 9D,
    karaoke, modo noche, crossfeed, balance, canales, crossfade y paisaje). Un
    ajuste de prueba quedaba activo en cada arranque y afectaba a toda la
    música sin que se viera el motivo.
  - **Arranque limpio:** `AudioSettings.withoutLabEffects()` conserva solo
    ReplayGain y gapless (preferencias estables) y devuelve el resto a neutro.
    `SessionKeeper.restore()` lo aplica al abrir la app.
  - **Restablecer:** botón en el Laboratorio y aviso de que sus efectos no se
    guardan; `PlayerController.resetSound()` vuelve al motor neutro en el acto.
  - **Logo:** el SVG maestro (`packaging/linux/cyberhex.svg`) pasa a hexágono
    de cristal con borde degradado, anillo de señal punteado y play con
    profundidad. El icono adaptativo (`ic_launcher_foreground.xml`) usa los
    mismos degradados; los PNG de launcher se regeneraron; la pantalla de
    arranque usa la marca en vez del hexágono plano.
  - **Marca dentro de la app:** `CyberHexMark` dibuja el mismo sello en la
    barra lateral, la portada de Inicio y el reproductor vacío, con el acento
    del tema (verde por defecto).
- **VERIFICADO:** `flutter analyze --no-pub` sin errores (39 avisos previos);
  `flutter test --no-pub` → **282/282**; vista previa del SVG rasterizada y
  revisada a 256 px.
- **NO VERIFICABLE AQUÍ:** que las canciones vuelvan a sonar como en otro
  reproductor y cómo queda el icono en el lanzador del Redmi; el dispositivo no
  está conectado por USB en este turno.
- **COMMITS:** (este turno).
- **ABIERTO / RIESGOS:** si tras el arranque limpio alguna pista sigue rara,
  probar con ReplayGain apagado en el Laboratorio para aislar etiquetas de
  ganancia agresivas.

---

## 2026-12-02 · turno · Cava con caída real y pista correcta en segundo plano

- **PEDIDO:** el visualizador («cava») debe tener más barras, moverse más y
  bajar de verdad cuando no hay señal; y el indicador de pista debe mostrar la
  canción que suena al cambiar de tema con la app en segundo plano.
- **HECHO:**
  - **Cava:** la FFT del núcleo no normalizaba la ventana de Hann, así que las
    magnitudes eran enormes y todas las bandas saturaban en `1.0`. Ahora se
    resta la ganancia coherente (`20·log10(N/4)`) y se usa el **pico** de cada
    banda en vez de la media, con rango de −64 dB a 0 dB. Las barras bajan a
    cero sin señal y responden a los golpes.
  - **Más barras y movimiento:** 28 → **48 bandas** y altura 38 → 44 px en el
    reproductor; ataque 0.6 → 0.65, caída 0.82 → 0.72 y suelo de 0.015 para que
    el residuo no deje el cava «encendido». Curva perceptual `pow(level, 0.75)`.
  - **Pista en segundo plano:** `NativePlayer.queueIndex` usaba
    `ch_engine_queue_index` (índice del decodificador, que se adelanta) en vez
    de `ch_engine_queue_current_index` (índice audible). Ahora usa el audible,
    con respaldo al anterior si el símbolo no existe.
  - **Al volver del segundo plano** `main.dart` fuerza `controller.pump()` en
    `AppLifecycleState.resumed`, para resincronizar pista y notificación aunque
    el sistema haya congelado los temporizadores.
  - `loadAndPlayAsync` ya no depende del índice audible para ubicar la pista
    recién añadida: `load_add` la deja al final.
- **VERIFICADO:** `core/zig build test` → 54/54; módulos C (`test-tags`,
  `test-cue`, `test-analysis`, `test-markers`, `test-library`, `test-playlist`,
  `test-fileio`, `test-dirlist`, `test-lyrics`, `test-ogg_tags`) → 32/32 pasos.
  `flutter test --no-pub` → **281/281**. `flutter analyze --no-pub` sin errores.
  Núcleo Android recompilado (`.so` 21:46, posterior al cambio de espectro).
- **NO VERIFICABLE AQUÍ:** que el cava se sienta «vivo» y baje al silencio, y
  que la pista cambie en la notificación con la app oculta: requiere probarlo
  en el Redmi de oído/visión.
- **COMMITS:** `23cf513`.
- **ABIERTO / RIESGOS:** el rango del cava (−64 dB) puede quedar algo bajo en
  pistas muy comprimidas; se ajusta tras la prueba en el teléfono.

## 2026-12-02 · turno · La música se calla cuando suena otra app

- **PEDIDO:** al reproducir una nota de voz de WhatsApp, un vídeo de TikTok o
  YouTube, la música de CyberHex debe pausarse mientras dure ese audio y
  reanudarse al terminar.
- **HECHO:**
  - **Causa:** WhatsApp/TikTok/YouTube piden foco con
    `AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK`; el servicio solo bajaba el volumen al
    25 % (`duck`) y la música seguía oyéndose por encima de la voz.
  - **Pausa real:** `MediaSessionService` ahora trata
    `LOSS_TRANSIENT_CAN_DUCK` igual que `LOSS_TRANSIENT`: pausa en vez de
    duckear.
  - **Reanudación:** al pausar por foco ya **no** se abandona la petición
    (`keepFocusOnPause`), así el sistema entrega `AUDIOFOCUS_GAIN` al terminar
    la otra app y CyberHex reanuda sola. La pausa manual sigue abandonando el
    foco como antes.
  - `setWillPauseWhenDucked(true)` para que el sistema pida pausa
    (`LOSS_TRANSIENT`) en vez de duck cuando otra app lo solicite con
    `MAY_DUCK`.
  - Una pérdida **definitiva** (`AUDIOFOCUS_LOSS`) mantiene el comportamiento
    estándar: pausa y no reanuda automáticamente.
- **VERIFICADO:** pendiente de compilar e instalar; la prueba auditiva la hace
  el usuario con WhatsApp/TikTok/YouTube en el Redmi.
- **NO VERIFICABLE AQUÍ:** MIUI bloquea la inyección de eventos, así que la
  reproducción de una nota de voz real debe hacerla el usuario.
- **COMMITS:** (este turno)
- **ABIERTO / RIESGOS:** los avisos de navegación también pausan la música en
  vez de solo bajarla; es el comportamiento pedido («cualquier cosa que haga
  ahí»).

---

## 2026-12-02 · turno · Karaoke que no mata el ritmo, 300 % de volumen y portadas para todo

- **PEDIDO:** el modo karaoke cortaba la voz **y** el bombo; los paisajes
  sonoros no se oían; «crossfade apagado»; poner la música al 300 % como Lark
  Player; más ecualizaciones base; y que el enriquecedor consiga carátula para
  todas las pistas.
- **HECHO:**
  - **Karaoke (núcleo):** `VocalCut` pasa de `x - pasa-bajos` a un **pasa-banda
    real** (biquads RBJ 130 Hz – 7 kHz). Se resta solo la banda de la voz del
    centro, así el bombo/bajo y el aire quedan intactos. El ritmo ya no
    desaparece; solo se atenúa el centro donde vive la voz.
  - **Paisajes sonoros:** elegir un paisaje sin tocar el nivel dejaba el motor
    en «idle» (lista cambiada, silencio). `setSoundscape` ahora pone 35 % si no
    hay nivel, y lo apaga a 0 al elegir «off».
  - **Refuerzo al 300 %:** `AudioSettings.volumeBoost` (1–3) se guarda y se
    aplica con `ch_engine_set_gain_db` (+9.54 dB a 300 %) más el limitador del
    núcleo cuando el refuerzo supera 100 %. El volumen normal sigue en 0–1.
    Botón de rayo en la fila de volumen (cicla 100→150→200→250→300) y slider
    en el Laboratorio.
  - **Espectro:** `ch_engine_spectrum` devuelve `0` al terminar bien y `-1` al
    fallar; Dart trataba el `0` como «sin datos» y las barras «cava» quedaban
    vacías. Ahora acepta `0` y lee las bandas.
  - **Más ecualizaciones base:** Hip-Hop, Reggaetón, Latina, Acústico, Podcast,
    Cine, Metal y Lo-Fi, además de las existentes.
  - **Carátulas para todo (v4):** respaldo en **iTunes** cuando Deezer no tiene
    la canción o el disco (arte pedido a 600×600); **cover.jpg/folder.jpg** de
    la propia carpeta antes de salir a la red; y portada compartida por carpeta
    cuando su nombre parece un disco, no solo por etiquetas artista+álbum. La
    fuente sube a `deezer+itunes+lrclib/v4`, así los discos viejos se reintentan.
- **VERIFICADO:** `zig test src/dsp_spatial.zig` **17/17**; `flutter test
  --no-pub` **281/281**; `flutter analyze --no-pub` sin errores (solo avisos e
  infos preexistentes); APK arm64 compilado e instalado en el Redmi; arranque
  sin `FATAL EXCEPTION`.
- **VERSIÓN:** `1.2.1+9`.
- **ABIERTO / RIESGOS:** el 300 % y las barras se confirmaron por compilación y
  arranque, no pulsando en el móvil (MIUI bloquea la inyección de eventos);
  falta que el usuario escuche el karaoke y el refuerzo. El «crossfade apagado»
  es el valor por defecto (0 s), no un fallo: se activa en el Laboratorio.

---

## 2026-12-01 · turno · Versión 1.2.0: trece temas, visuales vivos y carátulas al día

- **PEDIDO:** «aún sigue sin ser perfecto al buscar carátulas»; más temas;
  que la carátula cambie en tiempo real al cambiar de canción; un visual que
  tome el color de la portada, una barra que respire al ritmo y más estilos.
- **HECHO:**
  - **Seis temas nuevos:** `ocean`, `sunset`, `forest`, `midnight`, `sakura`
    y `gold`, hasta **13** en el enum, las paletas y `CyberHexPalette.of()`.
  - **Visualizador:** estilos `wave` (onda), `rings` (anillos) y `dots`
    (matriz de LEDs) además de barras y hexágonos; se cambian desde el
    Laboratorio. La franja del reproductor se tiñe con el acento de la
    portada y **respira**: un halo crece y se enciende con el RMS de la
    pista, así que late con el bombo en el color del arte.
  - **Acento siempre disponible:** `ThemeController.updateCover()` calcula el
    color de la carátula aunque el acento dinámico esté apagado; la paleta
    sigue respetando el interruptor, pero el visualizador lo usa igual.
  - **Carátula en vivo:** en avance gapless/crossfade el motor emite
    `EV_TRACK` con el índice del decodificador, que va por delante del audio
    audible. `PlayerController.pump()` detecta cuando el índice audible cruza
    el límite y vuelve a leer etiquetas y carátula. Antes se quedaba la de la
    pista anterior durante toda la nueva.
  - **Emparejado de portadas v3:** búsqueda con el título limpio (sin
    paréntesis, corchetes, `feat.`, «official video»…); el respaldo de álbum
    usa también el nombre de la carpeta cuando no hay etiqueta de disco;
    si el resultado de la canción no trae arte se pide el álbum por `id`; y
    el archivo de portada lleva un hash del contenido para no reutilizar una
    imagen cacheada vieja.
  - **Corrección crítica:** Dart no admite el flag inline `(?i)` en sus
    `RegExp`. `_stripNoise` lanzaba `FormatException` y el enricher contaba
    todas las pistas como fallidas (0 emparejadas). Se usa
    `caseSensitive: false`.
- **VERIFICADO:** `flutter test --no-pub` **277/277** (incluye una prueba
  nueva de carátula al cruzar el índice audible y las de los 13 temas);
  `flutter analyze --no-pub` 0 errores (sin avisos nuevos).
- **NO VERIFICABLE AQUÍ:** el emparejado real contra Deezer con la biblioteca
  del móvil y el aspecto de los visuales en pantalla; se revisará al instalar
  el APK.
- **ABIERTO / RIESGOS:** la selección de estilo del visualizador en el
  Laboratorio no se persiste todavía entre sesiones (arranca en barras).

---

- **PEDIDO:** «cuando acaba una canción no sigue con la siguiente»; «aún
  faltan algunas canciones sin portada»; dudas sobre el tamaño de la app y
  sobre qué caché guarda la configuración.
- **CAUSA REAL DEL PARÓN:** el motor solo abría la pista siguiente si
  `gapless` estaba activo. Las pantallas de listas y búsqueda cargaban una
  sola pista, y con `gapless` desactivado el final del archivo era el final de
  la reproducción. No era la interfaz: era el bucle de audio del núcleo.
- **HECHO:**
  - El bucle del núcleo ahora intenta cruce y, si no hay, abre la siguiente
    de la cola **siempre**; `gapless` solo decide el salto sin hueco, no si la
    cola continúa.
  - `PlayerController.playList()` es el camino único al tocar una pista:
    biblioteca, Inicio, playlists y búsqueda arman la cola completa y
    reproducen el índice pedido. Antes cada pantalla lo hacía a su manera.
  - **Portadas que faltaban:** si Deezer no empareja el título, se prueba
    (1) reutilizar la portada de otra pista del mismo artista y disco y
    (2) buscar el álbum por artista+disco. La búsqueda de canción ahora hace
    una segunda consulta solo con el título cuando la primera no pasa el
    umbral.
- **VERIFICADO:** `zig build test -Ddecoder=miniaudio` OK; `flutter analyze`
  0 errores (38 avisos); `flutter test --no-pub` **272/272**, incluidas dos
  pruebas nuevas de emparejado (consulta por título y portada por álbum).
  Núcleo arm64 recompilado en `jniLibs`.
- **NO VERIFICABLE AQUÍ:** que en el móvil se encadenen las pistas y que el
  reenriquecido rellene las portadas restantes.
- **ABIERTO:** «la app está más alta de lo habitual» no está claro (¿más
  larga en pantalla, más pesada, o el APK?); la duda del caché de
  configuración tampoco. Se pedirá detalle.

---

## 2026-12-01 · turno · Inicio con música nueva, cola desde Inicio y dedupe que no borra

- **PEDIDO:** «la interfaz no es exactamente como esperaba; en especial el
  Inicio»; que Deezer corrija el título; el escaneo «solo logró 150 canciones».
- **HECHO:**
  - **Inicio tenía dos problemas.** Tocar una canción seguía cargando una sola
    pista, así que al acabar se paraba (la corrección anterior solo cubría la
    biblioteca). Ahora Inicio reproduce la lista visible como cola, igual que
    la biblioteca. Además, la sección **«Recién añadido»** enseña la música más
    nueva por fecha de modificación: Inicio tiene contenido útil desde el
    primer arranque, sin depender del historial.
  - **Deezer corrige el título visible.** `_decorate` usa el título del
    emparejamiento cuando existe y conserva `modifiedMs`; los archivos con
    etiquetas buenas mantienen su título (la API no pisa una etiqueta propia).
  - **Escaneo incompleto (causa probable).** El dedupe del núcleo comparaba
    solo el basename normalizado, así que canciones distintas con nombres
    genéricos («Intro», «Tema 1») en álbumes distintos se fusionaban. Ahora
    solo se consideran copia si además pesan casi lo mismo (≤2 %). Se prefiere
    dejar pasar un duplicado real antes que perder música.
- **VERIFICADO:** `core/tests/test_library.c` con el nuevo caso (mismo título,
  tamaños muy distintos → se conservan las dos): `zig build test-library
  -Ddecoder=miniaudio` → **TODO BIEN (0 fallos)**. `flutter analyze --no-pub`
  38 issues (0 errores); `flutter test --no-pub` **270/270** (prueba nueva de
  «Recién añadido» y de reproducción en cola desde Inicio). Núcleo Android
  arm64 reconstruido en `jniLibs`.
- **NO VERIFICABLE AQUÍ:** falta que el usuario confirme en pantalla el nuevo
  Inicio y que el recuento de canciones sube tras reescanear.
- **ABIERTO:** «Reproductor» y «Biblioteca» siguen sin una queja concreta; el
  siguiente paso es que el usuario diga qué pantalla o gesto no encaja.

---

## 2026-12-01 · turno · Cola continua, artistas por etiqueta y orden que persiste

- **PEDIDO:** «cuando acaba una canción se para y no está fluida la
  experiencia»; ordenar artistas y álbumes; exportar listas; ajustes de sonido
  separados; el orden de descargas no se mantenía.
- **HECHO:**
  - **Causa del desorden:** al aplicar portada/letras, `_decorate` reconstruía
    la pista sin `modifiedMs`, así que las enriquecidas perdían la fecha y se
    iban al final. Ahora se conserva.
  - **Orden persistente:** `LibraryViewStore` guarda el orden y el filtro de
    pistas cortas. «Descargas» ya sobrevive a cerrar y abrir.
  - **Artistas y álbumes:** se leen las etiquetas del archivo antes que la
    carpeta (antes todo caía en «Sin clasificar»). Los grupos se ordenan con el
    mismo criterio que las canciones; por descargas, primero el grupo con la
    pista más reciente.
  - **Fin de pista:** al tocar una canción, la lista visible pasa a ser la cola
    (`enqueueAll` + `playAt`). El motor ya avanza a la siguiente en vez de
    detenerse. `enqueueAll` avisa a la interfaz una sola vez, no por pista.
  - **El enriquecido no cambia el título visible:** solo rellena artista, álbum,
    portada y letra; así la lista no se reordena sola.
  - **Letras:** LRCLIB ya no recibe `artist_name` vacío (devolvía nada).
  - **Sonido:** nueva sección «Sonido» en Ajustes con Ecualizador y Laboratorio
    de audio.
  - **Exportar listas en Android:** el selector «guardar como» no existe en
    Android; ahora escribe en Descargas y, si no hay permiso, en la carpeta de
    la app, enseñando la ruta.
- **VERIFICADO:** `flutter analyze --no-pub` 38 issues (0 errores); `flutter
  test --no-pub` 269/269 (pruebas nuevas de la vista persistida y de etiquetas
  sobre carpeta).
- **NO VERIFICABLE AQUÍ:** falta probarlo en pantalla; el cable del Redmi se
  desconecta.
- **ABIERTO:** «la interfaz no es exactamente como esperaba»: hace falta
  concretar qué pantalla y qué cambiar. El escaneo de todo el teléfono puede
  tardar en MIUI con muchas pistas.

---

## 2026-12-01 · turno · Fuera `.trashed` y el diálogo de portadas vuelve a salir

- **PEDIDO:** aparecen archivos `.trashed` bloqueados y la app no ofreció las
  portadas/letras: «quiero que busquemos bien… portadas + letras».
- **HECHO:** el escaneo descarta cualquier ruta con `.trashed`, `.trash`,
  `.recycle` o `$RECYCLE.BIN` (Android guarda lo borrado como
  `.trashed-<fecha>-<nombre>`, que además suele estar bloqueado). El diálogo de
  portadas/letras ya no dependía solo del escaneo manual: ahora también se
  ofrece tras el escaneo silencioso del arranque. Para que las instalaciones que
  lo habían descartado lo vean otra vez, `EnrichmentPrefs` guarda una
  `prompt`-versión (`currentPromptVersion = 2`); una marca vieja sin versión
  vuelve a preguntar una vez y nunca más.
- **VERIFICADO:** `flutter analyze --no-pub` 38 issues (0 errores); `flutter
  test --no-pub` 265/265 (pruebas nuevas del filtro de papelera y de la versión
  del diálogo). En el teléfono, versión 1.1.1+3 instalada y el diálogo
  «¿Mejorar tu música?» aparece tras el escaneo.
- **NO VERIFICABLE AQUÍ:** MIUI bloquea `adb shell input` (`INJECT_EVENTS`), así
  que el toque en «Continuar» tiene que darlo el usuario; después se comprueba
  la barra de progreso y el aviso de «X portadas y Y letras».
- **COMMITS:** los de este turno.
- **ABIERTO:** si el emparejado estricto deja pistas sin portada, se puede bajar
  el umbral por pista; hoy se prefiere no poner una portada equivocada.

---

## 2026-12-01 · turno · Orden por descargas

- **PEDIDO:** «por orden de descargas también quiero».
- **HECHO:** nuevo orden `Descargas` en el menú de la biblioteca. Ordena por
  fecha de modificación del archivo con lo más reciente primero y deja al final
  las pistas sin fecha legible. La fecha la trae el propio escaneo (ya hacía
  `stat` para la caché de etiquetas), así que no hay I/O extra al ordenar.
- **VERIFICADO:** `flutter analyze --no-pub` 38 issues (0 errores); `flutter
  test --no-pub` 261/261 (prueba nueva del orden).
- **NO VERIFICABLE AQUÍ:** el teléfono se desconectó durante la instalación;
  falta probarlo en pantalla.
- **COMMITS:** los de este turno.
- **ABIERTO:** si prefiere el orden inverso (más antiguas primero), es un
  cambio de una línea.

---

## 2026-11-30 · turno · Nombres que no mienten y etiquetas que sí guardan

- **PEDIDO:** “falla bastante el poner nombres” (nombres automáticos mal y, al
  editar a mano, el guardado también falla).
- **HECHO:** el enriquecimiento deja de aceptar el primer resultado de Deezer.
  Ahora pide 10, separa artista/título (por etiquetas o por «Artista - Título»),
  puntúa cada candidato por similitud de título y artista (edición + palabras,
  sin tildes) y solo escribe si supera el umbral; si no, conserva el nombre
  local. Una pista con etiquetas propias nunca se renombra: Deezer solo aporta
  portada y letra. El criterio lleva versión (`deezer+lrclib/v2`) para
  re-enriquecer las entradas viejas. `titleFromPath` pasa por `cleanTrackName`
  (quita número de pista, guiones bajos, «(Official Video)», «[4K]»…). En
  Android, guardar etiquetas exige «acceso a todos los archivos»: se añadió
  `MANAGE_EXTERNAL_STORAGE`, los métodos nativos `hasAllFilesAccess` /
  `requestAllFilesAccess` y el editor abre los ajustes con un mensaje claro en
  vez de fallar en silencio.
- **VERIFICADO:** `flutter analyze --no-pub` 38 issues (0 errores, mismos
  avisos); `flutter test --no-pub` 260/260 (nuevas pruebas de emparejado y de
  limpieza de nombres). APK release compilado (33.8 MB).
- **NO VERIFICABLE AQUÍ:** el teléfono sigue desconectado; falta instalar el APK,
  conceder el permiso de archivos y comprobar nombres y guardado reales.
- **COMMITS:** los de este turno.
- **ABIERTO:** si el usuario prefiere renombrar a mano aun teniendo etiquetas,
  se puede añadir una opción «usar siempre la API»; hoy mandan las etiquetas.

---

## 2026-11-29 · turno · Interfaz viva y arranque más barato

- **PEDIDO:** “mejora mucho la interfaz […] colores animados y que sea amigable
  con la batería”.
- **HECHO:** el fondo (`ChAmbient`) deja de ser estático: los tres halos de color
  derivan en una órbita lenta. El movimiento es barato a propósito —capa ya
  rasterizada con `RepaintBoundary` + `Transform.translate`, ~8 fps y sin
  repintar el degradado— y se detiene en segundo plano, con “reducir
  movimiento” del sistema y en pruebas. El acento que saca la carátula ahora se
  interpola dentro del mismo tema, así el cambio de color también se anima en
  vez de saltar. El escaneo guarda las etiquetas en
  `tag_cache.json` con huella mtime+tamaño: al abrir la app ya no se releen las
  cabeceras de todo el teléfono si nada cambió.
- **VERIFICADO:** `flutter analyze --no-pub` 38 issues (0 errores, mismos avisos
  que antes); `flutter test --no-pub` 254/254.
- **NO VERIFICABLE AQUÍ:** el teléfono está desconectado; falta instalar el APK
  y mirar la deriva en pantalla.
- **COMMITS:** los de este turno.
- **ABIERTO:** si el movimiento molesta, se puede añadir un interruptor
  «Fondo animado» en Ajustes; hoy manda el ajuste de accesibilidad del sistema.

---

## 2026-11-29 · turno · Títulos reales, portadas/letras y mejor calidad

- **PEDIDO:** “que ponga bien los títulos de la música y que de una vez me
  pregunte ¿quieres que le busque letra y portada a tu música? además que me
  pregunte si quiero buscar lo mismo pero con una calidad de ahí mayor y que lo
  haga, que le conecte la api de una plataforma de música muy extensa”.
- **HECHO:** el escaneo lee etiquetas (ID3v2/FLAC) solo de la cabecera y
  `LibraryTrack` expone artista/álbum/`hasTags` con respaldo al nombre. Tras el
  primer escaneo manual un único diálogo ofrece “letra y portada” (Deezer
  público sin clave + LRCLIB) y “misma música en mejor calidad” (abre Internet
  Archive con la pista lista). El enriquecimiento guarda `enrichment.json`,
  portadas y `.lrc` en la carpeta privada, muestra progreso y repinta títulos y
  carátulas reales. Acciones nuevas en el menú de la biblioteca y por pista.
- **VERIFICADO:** `flutter analyze --no-pub` 38 issues (0 errores, sin avisos
  nuevos); `flutter test --no-pub` 254/254. Deezer y LRCLIB respondieron 200 con
  una consulta real.
- **NO VERIFICABLE AQUÍ:** aspecto en pantalla (sin entrada de imagen); APK en
  el Redmi pendiente de recompilar e instalar.
- **COMMITS:** los de este turno.
- **ABIERTO:** la “mejor calidad” abre el buscador, no descarga en lote; valorar
  un emparejado automático solo si el usuario lo pide.

---

## 2026-11-27 · turno · Grafo del programa para leerlo sin gastar tokens

- **PEDIDO:** añadir “graphy phy” al proyecto para poder leer el programa sin
  gastar tantísimo token.
- **HECHO:** `tools/codegraph.py` (solo librería estándar) lee los `import` /
  `@import` / `#include` reales de Dart, Zig y C, y escribe
  `docs/ui/graph.html`: un único HTML autocontenido con layout de física
  (repulsión + muelles) en canvas. Nodos = ficheros (tamaño por líneas, color
  por carpeta), aristas = imports. Incluye arrastre, zoom, filtro, panel con
  líneas/KB/grado y las listas de “importa” / “importado por”.
- **VERIFICADO:** `python3 tools/codegraph.py` → 107 nodos, 255 aristas,
  75 imports externos; `node --check` sobre el JS embebido, sin errores.
- **NO VERIFICABLE AQUÍ:** el aspecto real en pantalla (no puedo ver imágenes).
- **COMMITS:** el de este turno.
- **ABIERTO:** afinar cristal/radios de Aurora y Suave; espejar el grafo en NOVA
  si se quiere la misma vista para `automaticaion-bida`.

## 2026-11-21 · turno 11 · ABI completo, absorciones y primera interfaz

- **PEDIDO:** cuatro pasos: (1) comprobar que local y GitHub son iguales,
  (2) añadir todas las funciones posibles, (3) investigar reproductores
  similares y absorber lo útil, (4) empezar la interfaz.
- **HECHO:**
  - Local y `origin/main` ya coincidían en `64b929f`, sin cambios pendientes.
  - Dos bugs reales del controlador: el seek no se acotaba y `pump()`
    sobrescribía con la posición vieja el 0 del evento `TRACK`. Más 5 avisos
    del analizador. `flutter analyze` pasó de 5 avisos a 0.
  - 99 símbolos bindeados en cuatro tandas: cola y modos (28), metadatos,
    letras y carátula (11), medición y DSP (26), biblioteca/marcadores/CUE/
    salida/análisis (34). `PlayerApi` gana miembros con implementación por
    defecto para no romper dobles ni `.so` antiguas.
  - Motor: `ch_engine_queue_item` para que la UI pueda dibujar la cola (180
    exports). `Anterior` reinicia la pista tras 3 s, como Spotify/Strawberry.
  - `docs/REFERENCIAS.md`: fooyin, Strawberry, Tauon, Amberol, Musicolet, con
    tabla de qué se absorbe y qué se descarta (red, CD, conversión).
  - Interfaz: hojas de **cola**, **letra** y **ajustes** (velocidad, tono,
    crossfade, preamp, mono, limitador, salida, temporizador) y visualizador de
    espectro alimentado por `ch_engine_spectrum`.
- **VERIFICADO:** `flutter analyze` sin issues; `flutter test` 31/31;
  `zig build` y `zig build test -Ddecoder=miniaudio` OK; los 99 símbolos
  nuevos comprobados con `nm -D` sobre la `.so` real; 180 exports `ch_*`.
- **NO VERIFICABLE AQUÍ:** reproducción real a través de los bindings nuevos
  (no hay audio de prueba versionado) ni la app en el teléfono.
- **COMMITS:** `a4f6681`, `312237e`, `2de32e8`, `8587acf`, `d27e062`,
  `6220fe9` y el de la interfaz.
- **ABIERTO:** biblioteca con búsqueda, forma de onda, restaurar sesión al
  arrancar, MPRIS (Linux), R11 (`FlutterEngine` cacheado), A4 (FFmpeg en git).
## 2026-11-21 · turno 24 · La CI arranca de verdad: de 37 fallos a verde

- **PEDIDO:** seguir el cierre maestro (pedido 10): dejar la CI corriendo y
  verde, y poner el informe al día con el estado real.
- **HECHO:** la primera ejecución real de `.github/workflows/ci.yml` destapó
  todo lo que se había escrito a ciegas. Se arregló por tandas:
  - **Runner:** ALSA nulo (`pcm.!default { type null }` en `$RUNNER_TEMP`) y
    `zig build -Ddecoder=miniaudio` antes de comprobar que existe
    `zig-out/lib/libcyberhex_core.so` (el `zig build test` no instala
    artefactos). `Núcleo` y `Estático` quedaron en verde.
  - **Compilación Dart:** `CyberHexPalette` pasó a `ThemeExtension` con
    `copyWith`/`lerp`; `directory` mutable en el descargador; `slot.paths.length`;
    el resto de errores de tipos que marcó `flutter analyze`.
  - **Desbordes:** `_ModeRow` pasó de `Row` a `Wrap` (13 px de más con etiquetas
    largas) y la tarjeta del laboratorio es `Material` en vez de `Container` con
    `BoxDecoration` (el `ListTile` pinta sobre el `Material` más cercano).
  - **Bugs de verdad que destaparon los tests:** el lector APIC se comía el MIME
    y devolvía 61 de 70 bytes de carátula; la posición se quedaba en 30 s al
    cambiar de pista (`EV_TRACK`); el automix estiraba ×1,08 cuando 90→180 es el
    mismo patrón (ahora normaliza a la octava con corte √2); el acento dinámico
    no se aclaraba para leerse (`withAccent` itera sobre HSL hasta 3:1 y brillo
    claro); el `Scrobbler` notificaba después de `dispose()`; el `WebDavClient`
    mandaba el `PROPFIND` troceado (400 en servidores estrictos) y podía
    reventar con un `%` suelto en un `href`.
  - **Tests mal escritos (los escribí a ciegas):** `flutter_test` devuelve 400 a
    toda petición real, así que los tests con `HttpServer` necesitan
    `HttpOverrides.global = null`; `PlayerController` construye ya el primer
    snapshot (sin él, `snapshot.hasTrack` era `false` antes del primer `pump`);
    etiquetas que no eran («Pista masterizada»), listas que hay que bajar
    (`ListView` perezoso), el mini-reproductor repitiendo el título en la
    biblioteca, `ensureVisible` antes de tocar botones de un panel con scroll y
    un `Timer` de guardado que quedaba pendiente al acabar la prueba.
  - **Diagnóstico:** el registro del job no se puede descargar desde este
    entorno (el redirect vive en otro host), así que el paso `Diagnóstico del
    fallo` publica las excepciones, los `Expected/Actual` y la lista de tests en
    rojo como **comentario del commit** y como anotaciones. Ese paso es
    temporal y necesita `contents: write`; cuando la suite esté verde se quita.
- **VERIFICADO:** 16 ejecuciones de la CI, leyendo anotaciones y comentarios del
  commit. **Última: verde en los tres trabajos** (`Estático`, `Núcleo` y `App`)
  con **224 de 224** pruebas. El camino fue 37 → 19 → 8 → 3 → 2 → 1 → 0; los
  últimos en caer fueron el automix (una mezcla que ya estaba analizándose
  volvía a subir el tempo después de restaurarlo: ahora aborta si cambió el
  índice de la cola) y el modo bolsillo (vive en `ThemeController.pocketMode`,
  así que el interruptor de Ajustes y el botón de la cabecera son lo mismo; el
  test tenía que dejar vencer la ventana del doble toque de la página). Las
  cinco colas pasaron a guardarse con antirrebote y sin chocar en el `.tmp`.
- **NO VERIFICABLE AQUÍ:** el resto de plataformas (R33, R38) y cualquier cosa
  visual: no hay Flutter ni dispositivo en el sandbox.
- **COMMITS:** `f9b3d7c`, `1836737`, `8da2808`, `7307f9b`, `a2cfb5a`, `ff86f3a`,
  `f5b6567`, `9bb64fc`, `80b2658`, `b8e716d`, `2742abd`, `d9c7c06`, `2261ebb`,
  `bf59141`, `fba93b2`, `b664011`, `10af48a`, `a0be686`, `45237b2`
- **ABIERTO / RIESGOS:** R38 (Windows/macOS sin ejecutar). El paso
  `Diagnóstico del fallo` sigue en el flujo (solo se dispara si algo falla y es
  el único que usa `contents: write`, acotado al trabajo `App`): quitar cuando
  no haga falta.

---

## 2026-11-21 · turno 23 · Cierre maestro, pedido 10 de 10: R32, empaquetado y CI

- **PEDIDO:** `BLUETOOTH_CONNECT` (cierra R32), `packaging/windows/build_windows.ps1`
  y `packaging/macos/build_macos.sh` que compilen `cyberhex_core` con Zig y
  empaqueten el bundle de Flutter, `.github/workflows/ci.yml`
  (`zig build test -Ddecoder=miniaudio`, `zig build smoke`, `flutter analyze`,
  `flutter test` en push y PR), auditoría final y documentación con inventario
  final. PROHIBIDO romper los builds de Linux o Android. RIESGO: no.
- **HECHO:**
  - `MainActivity.kt`: `requestNotificationPermission()` pasa a
    `requestRuntimePermissions()`, que pide en un solo diálogo
    `POST_NOTIFICATIONS` (13+) y `BLUETOOTH_CONNECT` (12+), solo si faltan y
    solo una vez (en `onPostResume`). El manifiesto ya declaraba el permiso:
    el comentario ahora dice la verdad (se pide en runtime).
  - `MediaSessionService.kt`: el filtro de `ACTION_ACL_CONNECTED` se añade
    solo si `canWatchBluetooth()` (SDK < 31 o permiso concedido). Sin permiso
    deja de ser un filtro muerto y no hay riesgo de `SecurityException`.
  - `lib/core/native_player.dart`: `_libraryName` pasa de constante a getter por
    plataforma (`cyberhex_core.dll` / `libcyberhex_core.dylib` /
    `libcyberhex_core.so`) y `_open()` acepta Windows y macOS en vez de lanzar
    `UnsupportedError`. Linux y Android cargan exactamente el mismo `.so`.
  - `packaging/macos/build_macos.sh` (nuevo, ejecutable): núcleo con Zig →
    `libcyberhex_core.dylib` al `Contents/Frameworks` del `.app`,
    `install_name_tool -id @rpath/...`, rpath `@executable_path/../Frameworks`
    si falta y firma ad-hoc. `--decoder`, `--skip-flutter`, `--help`; si no hay
    `macos/` se detiene y dice `flutter create --platforms=macos .`.
  - `packaging/windows/build_windows.ps1` (nuevo): lo mismo para Windows, con
    `-Decoder` y `-SkipFlutter`; copia `cyberhex_core.dll` junto a
    `cyberhex.exe` en `build\windows\x64\runner\Release`.
  - `.github/workflows/ci.yml` (nuevo): job `core` (Zig 0.17.1: tests con
    `-Ddecoder=miniaudio`, humo con `-Dsmoke-dir`, y comprobación de que el
    `.so` exporta `ch_*`), job `static` (XML del manifiesto, `bash -n` del
    script de macOS, parser de PowerShell para el `.ps1`, YAML del propio flujo)
    y job `app` (`flutter pub get`, `flutter analyze --no-fatal-infos
    --no-fatal-warnings`, `flutter test`). En `push: ['**']` y `pull_request`,
    con `concurrency` y `permissions: contents: read`.
  - `docs/INFORME.md`: **R32** y **R9** cerrados, **R38** (Windows/macOS sin
    ejecutar) y **R39** (la CI no se ha visto correr) nuevos, sección de
    empaquetado, tabla de verificación ampliada, backlog limpiado (P0.6, P1.1,
    P1.3, P1.4, P2 CI ya hechos) y changelog con el cierre.
- **VERIFICADO:** tree-sitter-dart 56/56; paridad de `PlayerApi` 112/112;
  `bash -n` del script de macOS; YAML del flujo con `yaml.safe_load` (3 jobs) y
  sus pasos de Python ejecutados a mano (7 permisos, jobs correctos); escáner
  de llaves/paréntesis sobre los 8 `.kt`; `AndroidManifest.xml` parseado con
  `ElementTree`.
- **NO VERIFICABLE AQUÍ:** el compilador de Kotlin, PowerShell y macOS (no hay
  JDK, ni `pwsh`, ni Darwin), `flutter build windows/macos` (no hay SDK ni
  andamiaje) y la primera ejecución real de la CI (R39). El núcleo no se tocó:
  los builds de Linux y Android quedan como estaban.
- **COMMITS:** `cierre maestro` (este turno).
- **ABIERTO:** R30, R31 (Android sin compilar), R33 (runner GTK), R35–R39.
  Backlog: gapless real (`skip_samples`), UI de hojas CUE y sample rate nativo.

---

## 2026-11-21 · turno 22 · FASE 7B, pedido 9 de 10: radios, red, exportador, scrobbling y copia

- **PEDIDO:** emisoras propias con `.m3u`/`.pls` y streams HTTP/HTTPS (escritura
  `.tmp`→rename); WebDAV (Basic/Bearer) y enlaces de nube con `dart:io`,
  explorar/reproducir/cachear; exportador de rango (inicio/fin) → `renderWav`
  con EQ + 9D + estéreo, como master o tono de llamada; scrobbling >50 % o
  >4 min a ListenBrainz y Last.fm; copia `.json` unificada con export/import
  desde Ajustes. PROHIBIDO `core/`, `android/`, `pubspec.yaml`. RIESGO: no
  (sin cambios de comportamiento no pedidos).
- **HECHO:**
  - `lib/core/radio_store.dart` (600): `RadioStation` (+`builtin`, `host`,
    `isPlaylist`, JSON), `RadioSeed`, `RadioBuffer`, `RadioException` y
    `RadioStore` en `radios.json`; cuatro emisoras de fábrica; id estable por
    FNV-1a; `add/remove/rename/clear`; `parsePlaylistText` (m3u/m3u8/PLSv2),
    `importPlaylist`, `exportM3u`; `resolve` (listas encadenadas, 2 saltos) y
    `buffer` (ventana 12 s / 24 MB → `${systemTemp}/cyberhex_radio`, `.part` →
    `rename`, extensión por content-type, limpieza del `.part` si falla).
  - `lib/core/scrobbler.dart` (620): `ScrobbleSettings`, `PendingScrobble`,
    `Scrobbler` en `scrobbler.json`; umbral `max(4 min, mitad)` con mínimo 30 s;
    sigue la pista por `queue[queueIndex].path` con listeners de controlador y
    posición; `flush()` compartido entre llamadas simultáneas (no duplica),
    ListenBrainz (`/1/submit-listens`, `Token`), Last.fm (`track.scrobble` con
    `api_sig`), reintentos hasta 5 y tope de 200 en cola; endpoints inyectables;
    **MD5 propio** (RFC 1321) al final del archivo; `ScrobblerHost` para la
    instancia de la app.
  - `lib/core/backup_service.dart` (330): `BackupSection`/`BackupSummary`/
    `BackupReport` (resumen en español), 10 secciones, `snapshot()` que omite
    archivos corruptos, `suggestedName()`, `exportTo`/`importFrom` atómicos,
    `looksLikeBackup` y `availableSections`.
  - `lib/ui/radio_page.dart` (450): «Mis emisoras» + sugeridas, alta/renombrar/
    borrar, importar/exportar lista, progreso de bajada, reproducción desde el
    temporal y nota honesta de radio con búfer.
  - `lib/ui/network_page.dart` (720): `RemoteKind`, `RemoteServer`,
    `RemoteEntry`, `WebDavClient` (`PROPFIND Depth: 1`, Basic/Bearer, parser por
    regex de `response`/`href`/`collection`/`getcontentlength`, descarga
    `.part`→rename) y `NetworkStore` en `network.json`; vista de servidores,
    explorador con subida de nivel, descarga + reproducción en `cloud_cache`,
    enlace de nube directo y aviso de credenciales en claro.
  - `lib/ui/audio_export_sheet.dart` (330): rango sobre la duración de la pista,
    presets master/tono (30 s), interruptor de DSP, `getSaveLocation` y
    `renderWav(source, destino, start:, end:, withDsp:)`; nombre sugerido.
  - `lib/ui/settings_page.dart`: pasa a `StatefulWidget` (sin cambios de API:
    `SettingsPage(theme:, player:, desktop:)` sigue igual) y gana las secciones
    **Scrobbling** (interruptor, token de ListenBrainz, clave/secreto/sesión de
    Last.fm, pendientes y «Enviar ahora») y **Copia de seguridad** (exportar y
    restaurar con el diálogo del sistema), más el acceso al exportador.
  - `lib/ui/library_page.dart`: tres entradas nuevas en el menú (radios, red y
    nube, exportar la pista actual).
  - `lib/main.dart`: crea el `Scrobbler` al arrancar y lo publica en
    `ScrobblerHost` (una línea fuera del ALCANCE, sin tocar lo PROHIBIDO: sin
    ella la escucha solo se contaría con Ajustes abierto).
  - `test/backup_and_radio_test.dart` (28 casos): emisoras, listas reales,
    ventana contra `HttpServer`, MD5 y firma, umbral, envío a los dos servicios,
    sin red, copia/restauración, `207` con espacios codificados y cinco de
    widget.
- **VERIFICADO:** tree-sitter-dart 56/56; paridad de `PlayerApi` 112/112
  intacta; MD5 portado contra `hashlib` (tres vectores); lectura cruzada de los
  nombres de archivo JSON y de los miembros usados por las páginas nuevas;
  balanceo de llaves y revisadas las rutas de error del `.part`.
- **NO VERIFICABLE AQUÍ:** `flutter test`/`flutter analyze` (sin SDK), la
  descarga real desde radios públicas y WebDAV de verdad, y el sonido del tono
  de llamada exportado. RIESGO: el `Scrobbler` de `main.dart` no se puede
  ejercitar sin la app.
- **COMMITS:** `fase 7B` (este turno).
- **ABIERTO:** R35 (radio con búfer), R36 (credenciales en claro), R37 (WebDAV
  mínimo). Sigue el pedido 10 (cierre maestro).

---

## 2026-11-21 · turno 21 · FASE 7A, pedido 8 de 10: escritorio Linux (MPRIS2, %U, DnD)

- **PEDIDO:** `%U` al canal `cyberhex/intent`, MPRIS2 por GDBus, siempre encima,
  notificaciones de escritorio, atajos, drag & drop, selector de salida y S16 con
  dither. PROHIBIDO `core/`, `android/`, `pubspec.yaml`. RIESGO ACEPTABLE (sí).
- **HECHO:**
  - `linux/runner/my_application.cc` (594, reescrito):
    `G_APPLICATION_HANDLES_COMMAND_LINE` + instancia única, `onOpenFile` por el
    canal `cyberhex/intent` y `getInitialFile` en arranque en frío; canales
    `cyberhex/intent` y `cyberhex/desktop` creados antes del primer frame;
    `GtkWindow` como destino de `text/uri-list`/`text/plain` → `onDropPaths`;
    `setAlwaysOnTop` (`gtk_window_set_keep_above`), `notifyTrack`
    (`GNotification` con acción `app.raise`), `updateMetadata`/`updateState` →
    MPRIS y `notifySeek` → señal `Seeked`.
  - `linux/runner/mpris_bridge.{h,cc}` (65 + 598, nuevos): dos interfaces
    registradas en `/org/mpris/MediaPlayer2` con la misma `GDBusInterfaceVTable`,
    `PropertiesChanged` a mano, todas las propiedades y métodos del estándar, y
    traducción a órdenes de texto (`seekrel:`, `volume:`, `loop:`…).
  - `linux/runner/CMakeLists.txt`: añade `mpris_bridge.cc` (GIO ya entra con GTK).
  - `lib/platform/desktop_channel.dart` (276, nuevo): metadatos/estado en µs,
    transporte entrante, `setAlwaysOnTop`, `notifyTrack`, `notifySeek` y flujo
    `drops`; `MissingPluginException` ignorada.
  - `lib/ui/player_page.dart`: atajos (espacio, ←/→, Shift+←/→, ↑/↓, M, L, S) con
    `Focus(autofocus)` y `_runCommand`; drag & drop con `_onDroppedPaths`
    (primera pista suena, resto a la cola, carpetas por `scanDirectory`).
  - `lib/ui/settings_page.dart`: sección «Salida de audio y escritorio»
    (dispositivos, S16+TPDF, siempre encima, notificar pista).
  - `lib/main.dart`: `DesktopChannel` solo en Linux.
  - `test/desktop_channel_test.dart` (322): **11 casos** (MPRIS de ida y vuelta,
    topes, drop, sin runner, atajos).
- **VERIFICADO:** tree-sitter **49/49**; paridad `PlayerApi` 112/112; 5/5
  archivos del runner con llaves/paréntesis/corchetes balanceados y `#include`
  propios existentes; cifras: `lib` 16 909, `test` 4 941, **198 casos**.
- **NO VERIFICABLE AQUÍ:** **no hay `zig` en el sandbox** (ni `pkg-config`, ni
  cabeceras GTK, ni `cmake`), así que `zig build test -Ddecoder=miniaudio`,
  `zig build smoke` y `g++ -fsyntax-only` **no se pudieron ejecutar**: el núcleo
  sigue como estaba (no se tocó) y el runner solo pasó el balanceo (**R33**). Los
  atajos globales se delegan en MPRIS (**R34**).
- **COMMITS:** este turno, un commit en `linux/`, `lib/`, `test/` y `docs/`.
- **ABIERTO / RIESGOS:** R33 y R34. Pendientes los pedidos 9 y 10.

---

## 2026-11-21 · turno 20 · FASE 6B, pedido 7 de 10: widget, azulejo, coche y botones del casco

- **PEDIDO:** widgets 4x1/4x2 desde el `MediaSessionService` con `PendingIntent`
  `FLAG_IMMUTABLE` según SDK; `CyberHexTileService` con `@RequiresApi(N)`;
  `ACTION_MEDIA_BUTTON` con doble clic → siguiente y triple → anterior;
  auto-play configurable al conectar clavija/Bluetooth; acciones de la
  notificación elegibles; `CyberHexBrowserService` + `automotive_app_desc.xml`.
  PROHIBIDO `build.gradle.kts`, `settings.gradle.kts` y Maven nuevo.
  RIESGO ACEPTABLE (sí).
- **HECHO:**
  - `android/…/MediaSettings.kt` (234, nuevo): `MediaAction` con orden canónico y
    `toggle` obligatorio, `SharedPreferences` `cyberhex_media` (auto-play y
    botones), `apply` para el `configure` de Dart y `PlaybackCache` (última pista
    en preferencias + carátula en `filesDir/widget_art.png`).
  - `CyberHexWidgetProvider.kt` (186, nuevo): 4x1 con carátula, título,
    anterior/play-pausa/siguiente y progreso; `CyberHexWidgetLargeProvider` 4x2;
    `PendingIntent`s con `FLAG_IMMUTABLE` desde M; `refreshAll` repinta las dos
    variantes.
  - `CyberHexTileService.kt` (72, nuevo): `@RequiresApi(N)`, icono y estado desde
    `PlaybackCache`, toque → `toggle`/`play`, `refresh` con
    `requestListeningState`.
  - `CyberHexBrowserService.kt` (109, nuevo): `MediaBrowserService` del sistema,
    raíz `cyberhex_root` → `cyberhex_now`, token de la `MediaSession`.
  - `MediaSessionService.kt` (779): doble/triple clic del casco con ventana de
    420 ms, auto-play por `ACTION_HEADSET_PLUG`/`ACTION_ACL_CONNECTED`, acciones
    de notificación elegibles (compacta = tres primeras), «Cerrar» → `stop`,
    token publicado para el coche, caché del widget cada 5 s, `dartReady` para
    abrir la app si nadie escucha y `openApp()`.
  - `MediaBridge.kt` (232): `configure` + `dartReady`; `ThemeController` gana
    `autoPlayOnConnect` y `mediaActions` (JSON v1, sin migración: campos
    ausentes = valores por defecto); `MediaSessionChannel.updateMediaSettings`;
    `main.dart` empuja los ajustes al arrancar y en cada cambio; `SettingsPage`
    con la sección «Notificación y auriculares».
  - `res/`: `layout/widget_small.xml`, `layout/widget_large.xml`,
    `xml/widget_{small,large}_info.xml`, `xml/automotive_app_desc.xml`,
    `drawable/widget_background.xml`, `drawable/ic_tile_{play,pause}.xml`,
    `values/strings.xml`. Manifiesto: dos `<receiver>` de widget, azulejo con
    `BIND_QUICK_SETTINGS_TILE`, navegador con `BIND_MEDIA_BROWSER_SERVICE`,
    `meta-data` de Android Auto y `BLUETOOTH_CONNECT`.
  - `test/media_settings_test.dart` (143): **6 casos** (ajustes, JSON viejo,
    `configure`, `SettingsPage`).
- **VERIFICADO:** tree-sitter **47/47 sin errores**; paridad `PlayerApi` 112/112;
  los 8 Kotlin con llaves y paréntesis balanceados; los 9 XML nuevos parsean.
  Cifras: `lib` 16 321, `test` 4 619, **187 casos**.
- **NO VERIFICABLE AQUÍ:** sin JDK, Gradle ni emulador no se compila nada de
  `android/`: `RemoteViews`, el par de `<receiver>`, el azulejo en API 24+ y
  Android Auto quedan para el usuario (**R30**); el navegador solo publica la
  pista actual (**R31**); el auto-play por Bluetooth necesita
  `BLUETOOTH_CONNECT` concedido (**R32**); `androidx.annotation.RequiresApi` se
  da por disponible vía `flutter_embedding`.
- **COMMITS:** este turno, un commit en `android/`, `lib/`, `test/` y `docs/`.
- **ABIERTO / RIESGOS:** R30, R31, R32. Pendientes los pedidos 8–10.

---

## 2026-11-21 · turno 19 · FASE 6A, pedido 6 de 10: temas, carátula, gestos, mini-reproductor y bolsillo

- **PEDIDO:** cuatro temas + color dinámico de carátula, cuatro estilos de
  carátula, gestos (deslizar, doble toque, búsqueda fina), barra de acciones
  configurable, modo bolsillo, diseño de dos paneles y mini-reproductor.
  PROHIBIDO `core/`, `android/` y `pubspec.yaml`. RIESGO NO ACEPTABLE.
- **HECHO:**
  - `theme.dart` (315): `CyberHexThemeId`, `CyberHexPalette` (4 paletas completas),
    `CoverStyle`, `paletteOf(context)` y `buildCyberHexThemed`; el
    `buildCyberHexTheme()` de siempre sigue devolviendo neón.
  - `lib/core/theme_controller.dart` (309): tema, color dinámico desde la
    carátula (`instantiateImageCodec` a 32 px y media ponderada por saturación,
    con reserva determinista), estilo, bolsillo, acciones y `theme.json`.
  - `lib/ui/player_page.dart` (+581): cuatro estilos de carátula, gestos de la
    carátula, doble toque por zonas, búsqueda fina en `mm:ss.mmm`, barra de
    acciones configurable, modo bolsillo y dos paneles con clave
    `player-panes`/`player-cover` para las pruebas.
  - `lib/ui/mini_player.dart` (157) en biblioteca y listas; `settings_page.dart`
    (147) con tema, dinámico, carátula, bolsillo y acciones; `main.dart` monta el
    `MaterialApp` desde el controlador de tema.
  - `test/theme_and_gestures_test.dart` (378): **19 casos** nuevos.
- **VERIFICADO:** tree-sitter **46/46 sin errores**; paridad `PlayerApi` 112/112;
  cifras: `lib` 16 176, `test` 4 468, **181 casos**.
- **NO VERIFICABLE AQUÍ:** sin SDK no se ejecutan los 19 casos; los gestos no se
  prueban con el dedo (R29) y el tema Claro solo llega al reproductor, al mini y a
  los ajustes (R28); el color de la carátula depende de que el decodificador
  acepte el JPEG/PNG real.
- **COMMITS:** este turno, un commit en `lib/`, `test/` y `docs/`.
- **ABIERTO / RIESGOS:** **R28** migración de paleta a medias; **R29** gestos sin
  probar en hardware. Pendientes los pedidos 7–10.

---

## 2026-11-21 · turno 18 · FASE 5, pedido 5 de 10: listas, cinco colas, automix, estadísticas y descargas

- **PEDIDO:** playlists `.m3u`/`.m3u8`/`.pls` e inteligentes, hasta cinco colas
  simultáneas con memoria de posición en pistas largas, automix por BPM,
  historial/estadísticas y gestor de descargas desde catálogos abiertos o URL
  directa. PROHIBIDO `core/`, `android/` y `pubspec.yaml`. RIESGO NO ACEPTABLE.
- **HECHO:**
  - `lib/core/playlist_store.dart` (790): `Playlist`, `PlaylistStore` (CRUD,
    `.m3u`/`.m3u8`/`.pls` de ida y vuelta, `remember` de lo escaneado, listas
    inteligentes Top 25 / Nunca / Del mes), `MultiQueueStore` (cinco colas con
    índice y cola activa) y `LongTrackMemory` (>15 min, antirrebote de 2 s).
  - `lib/core/stats_store.dart` (354): `TrackStat`, `HistoryEntry` y `StatsStore`
    con totales, top de pistas y artistas, reparto por hora, historial de 1 000 y
    persistencia con antirrebote.
  - `lib/core/automix_engine.dart` (289): `AutomixPlan`/`AutomixPlanner` (puro,
    ±8 %, doble pulso) y `AutomixEngine` (pre-roll de 8 s, caché de BPM, probe
    inyectable, restauración del tempo).
  - `lib/core/audio_downloader.dart` (334): parsers puros del buscador y de la
    metadata de Archive, saneado de nombres, descarga por `HttpClient` con
    progreso y `.part` + `rename`; también URLs directas.
  - `lib/ui/playlists_page.dart` (518), `stats_page.dart` (367) y
    `downloader_page.dart` (338); `queue_sheet.dart` gana la barra de cinco colas
    y el interruptor de automix; `library_page.dart` gana el menú (Listas,
    Estadísticas, Descargas), el `remember` de lo escaneado y la retomada de
    pistas largas; `player_page.dart` es dueño de los almacenes y apunta las
    reproducciones.
  - `test/playlists_and_downloader_test.dart` (547): **22 casos** nuevos.
- **VERIFICADO:** tree-sitter **42/42 sin errores**; paridad `PlayerApi` 112/112;
  cifras: `lib` 14 885, `test` 4 090, **162 casos**; la descarga se ejecuta de
  verdad contra un `HttpServer` local (150 000 B con progreso) porque es un
  `test()` normal, no un `testWidgets` con reloj falso.
- **NO VERIFICABLE AQUÍ:** sin SDK no se ejecutan los 22 casos; sin red real no
  se comprueba la API de Internet Archive (R26); el automix no se oye (R27); el
  autoguardado de posición solo se prueba en memoria.
- **COMMITS:** este turno, un commit en `lib/`, `test/` y `docs/`.
- **ABIERTO / RIESGOS:** **R26** descargas sin red real; **R27** automix sin
  audio real. Pendientes los pedidos 6–10.

---

## 2026-11-21 · turno 17 · FASE 4, pedido 4 de 10: letras, estudio .lrc, etiquetas y tarjetas

- **PEDIDO:** visor de letras sincronizadas (salto al verso, pantalla completa
  difuminada, bilingüe, letras incrustadas), estudio de letras `.lrc` en vivo,
  editor de metadatos y carátulas (individual y por álbum) y tarjetas
  compartibles. PROHIBIDO `core/`, `android/` y `pubspec.yaml`. RIESGO NO
  ACEPTABLE.
- **HECHO:**
  - `lib/core/lyrics_parser.dart` (462): `LyricLine`/`Lyrics`/`LyricsParser`
    (marcas múltiples, metadatos, `offset`, bilingüe por marca repetida **y** por
    `|`, búsqueda binaria de la línea actual) + `LrcWriter` (ida y vuelta y
    guardado junto al audio). Letras incrustadas: `USLT` de ID3v2 (UTF-8,
    Latin-1 y UTF-16 con BOM) y `LYRICS`/`UNSYNCEDLYRICS` de FLAC.
  - `lib/core/tag_editor.dart` (773): primitivas `Id3v2` y `Flac` (marcos,
    *syncsafe*, bloques, comentarios, PICTURE), `TrackTags`, `TagEditor` de
    lectura/escritura (ID3v2.3 nuevo delante del audio; cadena de bloques FLAC
    reconstruida), `albumSiblings` y `TagWriteReport`.
  - `lib/ui/lyrics_page.dart` (433): fondo difuminado con `ImageFiltered`, línea
    activa, autoscroll con `Scrollable.ensureVisible`, salto al tocar y
    traducción conmutable.
  - `lib/ui/lyrics_creator_page.dart` (445): pegar → preparar → marcar al ritmo,
    ±0,1 s, deshacer y guardado real del `.lrc` con los metadatos del motor.
  - `lib/ui/tag_editor_sheet.dart` (424) y `lib/ui/share_card_sheet.dart` (476,
    con `ShareCard` público y `shareWaveform` determinista).
  - `player_page.dart`: botones «Letras», «Etiquetas» y «Compartir».
  - `test/lyrics_and_tags_test.dart` (550): **28 casos** nuevos.
- **VERIFICADO:** tree-sitter **33/33 sin errores**; paridad `PlayerApi` 112/112
  intacta; cifras: `lib` 11 890, `test` 3 543, **140 casos**; `git status` solo
  con `lib/`, `test/` y `docs/` (ni `core/`, ni `android/`, ni `pubspec.yaml`).
- **NO VERIFICABLE AQUÍ:** sin SDK de Flutter los 28 casos están escritos y **no
  ejecutados**; sin archivos reales del usuario no se puede comprobar el escritor
  de etiquetas contra carátulas grandes ni FLAC con bloques atípicos (R24); la
  exportación PNG usa `getSaveLocation` y el diálogo del sistema no existe aquí.
- **COMMITS:** este turno, un commit en `lib/`, `test/` y `docs/`.
- **ABIERTO / RIESGOS:** **R24** etiquetas sin validar con la biblioteca real;
  **R25** la onda de la tarjeta es decorativa (el núcleo no expone picos, P0.5).
  Pendientes los pedidos 5–10.

---

## 2026-11-21 · turno 16 · FASE 3, pedido 3 de 10: la UI de audio (laboratorio, vúmetro y presets)

- **PEDIDO:** llevar a la interfaz todo el DSP y lo nuevo del núcleo —que hasta
  ahora solo se podía llamar por API— con un pedido atómico y reversible.
  PROHIBIDO `core/`, `android/`, `pubspec.yaml`. Sin dependencias nuevas.
  RIESGO NO ACEPTABLE.
- **HECHO:**
  - `lib/core/eq_presets.dart` (215 líneas): `EqAnchor`/`EqPreset` con la curva
    por anclajes, `gainsFor` (interpolación en log-frecuencia, recorte ±18 dB,
    extremos planos), `compensationFrom` (+12 dB a lo no oído) y **10 presets**
    (Plano, Rock, Pop, Jazz, Clásica, Vocal, Graves, Agudos, Electrónica, Noche).
  - `lib/ui/visualizer_widget.dart` (351): vúmetro RMS/pico con marca de clip y
    espectro en `CustomPaint` con dos estilos (barras y columnas de hexágonos);
    suavizado asimétrico, sondeo a 30 Hz con temporizador propio y respeto de
    `disableAnimations`.
  - `lib/ui/audio_lab_sheet.dart` (821): cinco secciones plegables —espacial
    (9D, ancho, punch, crossfeed, karaoke, noche), mezcla (balance, canales,
    ReplayGain global/álbum, velocidad, tono, S16), avance (crossfade, gapless,
    loop A-B, temporizador), paisaje y herramientas (BPM, exportar WAV con
    selector de destino, abrir `.cue` con lista de cortes, marcar aquí, preset
    de EQ)— más acciones con estado («Exportando…», errores del motor).
  - `lib/ui/hearing_test_sheet.dart` (271): prueba de audición de 10 bandas
    sobre la música que suena (sin generador de tonos: deja sola la banda a
    +12 dB y el resto a −18 dB), curva de compensación y **restauración del EQ**
    al cancelar (`_applied` evita deshacer lo aceptado).
  - `eq_sheet.dart`: chips con los 10 presets y acceso a la prueba; `player_page`
    pasa a `isScrollControlled` y gana el botón «Laboratorio», el atajo de
    paisaje y un visualizador compacto.
  - `test/audio_lab_test.dart` (300): **14 casos** nuevos.
- **VERIFICADO:** tree-sitter sobre `lib/` y `test/` → **27/27 sin errores**;
  paridad `PlayerApi` intacta (112 miembros, 0 faltantes en ambos); los miembros
  de `PlayerController`/`PlayerSnapshot` que usa la UI, comprobados por regex
  (solo falsos positivos de `ChangeNotifier`); recuento: `lib` **8 473** líneas,
  `test` **2 993**, **112 casos**. `pubspec.yaml` y `core/` sin tocar
  (`git status` solo con `lib/`, `test/` y `docs/`).
- **NO VERIFICABLE AQUÍ:** sin SDK de Flutter no hay `flutter analyze` ni
  `flutter test`: los 14 casos están escritos, **no ejecutados**. Tampoco se
  puede ver la hoja: alturas, desbordes en pantallas pequeñas, contraste y el
  resultado visual del visualizador (R22). El `getSaveLocation` del exportador y
  la lista de cortes `.cue` necesitan un escritorio real.
- **COMMITS:** este turno, un commit en `lib/`, `test/` y `docs/`.
- **ABIERTO / RIESGOS:** **R22** UI sin verificación visual; **R23** aplicar un
  preset son 36 llamadas a `setBand`; **R21** exportar/BPM sin barra de
  progreso. Pendientes los pedidos 4–10 (letras y etiquetas, listas y descargas,
  temas y gestos, Android nativo, Linux, radio/nube y CI).

---

## 2026-11-21 · turno 15 · FASE 3, pedido 2 de 10: toda la API en Dart y DSP en la sesión

- **PEDIDO:** enlazar en Dart **todo** lo que el núcleo expone y aún no llegaba a
  la app (medidores, espectro, balance, modo de canales, ReplayGain, velocidad,
  tono, crossfade, gapless, loop A-B, marcadores, temporizador, silencio,
  dispositivos de salida, letras) **y** lo nuevo del pedido 1 (paisajes, BPM,
  exportador WAV, `.cue`), con paridad 100 % `PlayerApi`/`NativePlayer`/
  `FakePlayer` y el DSP persistido en `SessionStore`. PROHIBIDO `core/`,
  `android/`, `pubspec.yaml`. RIESGO NO ACEPTABLE.
- **HECHO:**
  - `lib/core/player_api.dart`: `PlayerApi` pasa de 63 a **112 miembros**; seis
    modelos nuevos (`PlayerLevels`, `AudioMarker`, `AudioDevice`, `CueTrack`,
    `SilenceTrim`, `SoundscapePreset`) y `AudioSettings` (20 campos, `toJson`
    tolerante, `copyWith`, `==`/`hashCode`), que vive aquí para no importar en
    círculo controlador ↔ sesión.
  - `lib/core/native_player.dart`: 41 `lookup` nuevos, **todos** con
    `providesSymbol` y `null` si la `.so` es vieja (122 símbolos `ch_*` usados,
    verificado contra `nm -D`). Marcadores con handle perezoso liberado en
    `dispose()`; `.cue` leído y liberado en el mismo método; BPM, silencio y
    exportación en `Isolate.run`; `renderWav` traduce los códigos −1..−6 a
    mensajes en castellano. Guardas `_disposed` en todos los setters (también
    en los que eran de una línea).
  - `test/fake_player.dart`: 112/112 miembros implementados con contadores de
    llamada y recorte de rangos igual que el motor.
  - `lib/core/player_controller.dart`: 40 miembros nuevos de delegación, aviso
    `addAudioListener`/`_audioChanged` (para que la sesión guarde al mover un
    mando), `audioSettings()`/`applyAudioSettings()` y ayudas `cycleSoundscape`,
    `addMarkerHere`, `renderWav`.
  - `lib/core/session_store.dart`: `AudioSettings` dentro de `SessionSnapshot`
    (formato **2**, compatible con el 1), `SessionKeeper` lo restaura al
    arrancar y lo guarda con el antirrebote de 600 ms.
- **VERIFICADO:** tree-sitter-dart **22/22** archivos sin errores; comprobador
  propio de paridad: **112/112** en `NativePlayer` **y** `FakePlayer`; los 122
  símbolos `ch_*` que usa el `.dart` existen en el `.so` (`nm -D`, 199 totales);
  cifras: `lib` 6 699 líneas, `test` 2 693, **98 casos**; sin paquetes nuevos
  (`pubspec.yaml` intacto).
- **NO VERIFICABLE AQUÍ:** sin SDK de Flutter/Dart no se ejecuta
  `flutter analyze` ni `flutter test`: los 98 casos están escritos, no
  ejecutados. Sin teléfono, nada de FFI real (`providesSymbol` y los tipos se
  revisan a mano y con el comprobador de símbolos).
- **COMMITS:** este turno, un commit en `lib/`, `test/` y `docs/`.
- **ABIERTO / RIESGOS:** **R20** el núcleo no tiene getter de ReplayGain on/off
  (se recuerda en Dart; si molesta, entra en un pedido de núcleo); **R21**
  exportar y detectar BPM decodifican en el isolate sin barra de progreso.
  Pendientes los pedidos 3–10 (UI de audio, letras y etiquetas, listas y
  descargas, temas y gestos, Android nativo, Linux, radio/nube y CI).

## 2026-11-21 · turno 14 · FASE 3, pedido 1 de 10: paisajes, BPM y exportador WAV

- **PEDIDO:** Fase 3 completa en diez pedidos atómicos y reversibles, en orden
  estricto. Este turno abre el **pedido 1 (núcleo)**: `dsp_ambient.zig`,
  `bpm.zig`, CUE en memoria, paisaje en la cadena del motor y exportador WAV.
  PROHIBIDO tocar `lib/`, `android/`, `linux/`; no romper la ABI 3. RIESGO NO
  ACEPTABLE (solo `core/`).
- **HECHO:**
  - `core/src/dsp_ambient.zig` (nuevo): `Soundscape` con lluvia (paso alto 400 Hz
    + paso bajo 6 kHz con ráfagas), ruido marrón (integrador con fuga 0.012 ≈ 90 Hz
    y compensación ×4.8) y vinilo (mezcla blanco/filtrado + chasquidos). Un
    xorshift32 por canal, semilla fija, sin `malloc` ni candados; `set()`
    normaliza presets desconocidos a OFF y recorta el nivel; `isIdle()` corta el
    camino a coste cero. El marrón se recalibró en este turno: con la fuga
    anterior (420 Hz) sonaba a 0.53 de RMS (recortaba) y su delta espectral se
    parecía al de la lluvia; ahora 0.063 de RMS, pico 0.24 y delta 7.5× menor que
    la lluvia.
  - `core/src/bpm.zig` (nuevo): envolvente de energía en tramas de 10 ms, flujo
    (solo subidas), suavizado [0.25 0.5 0.25], centrado/normalizado,
    autocorrelación 60..200 BPM con prior logarítmico en 120, desempate por el
    desfase más corto y refinado parabólico. 5 tests: 120 exacto, 90/150, sin
    pulso → 0, barrido 62..198 (error ≤ 0.3 %), y entradas cortas o tasas raras.
    El suavizado fue lo que arregló 164 BPM (se leía 82 por el compás).
  - `core/src/cue.c`: el parser se parte en `parse_text()` (trabaja sobre un
    buffer) + `ch_cue_read()` (lee el fichero y resuelve `FILE` contra su carpeta)
    + **`ch_cue_parse(const char* text)`** (nuevo; `.cue` que llega de un zip, de
    la red o de compartir). Probado aparte con `gcc -fsanitize=address,undefined`:
    2 pistas, `INDEX 01 03:21:37` = 201.4933 s, `ch_cue_end` encadenado, fuera de
    rango → -1/"" y textos vacíos o nulos seguros, sin fugas.
  - `core/src/root.zig`: campo `soundscape` en `Engine` y mezcla **antes del
    limitador**; `ch_engine_set_soundscape` / `ch_engine_soundscape`;
    `ch_engine_detect_bpm(path)` (30 s, 5.7 MB, fuera del hilo de audio);
    `ExportChain` (EQ de 36 bandas con preamp → DSP → paisaje → balance →
    limitador) y `ch_engine_render_wav(src,dst,ini,fin)` +
    `ch_engine_render_wav_ex(engine,...)`: 48 kHz estéreo S16, ReplayGain de las
    etiquetas, techo −1 dBFS, dither TPDF por canal y cabecera RIFF escrita
    primero (sin `fseek`; si el decodificador no sabe la duración, dos pasadas).
  - `core/src/dsp_spatial.zig`: `Dsp.Settings` + `settings()`/`applySettings()` y
    un test, para clonar la cadena en el exportador sin arrastrar estado.
  - `core/include/cyberhex_core.h` y `core/API.md`: 6 símbolos documentados
    (paisaje ×2, BPM, exportador ×2, `ch_cue_parse`); `tests/smoke.c` amplía la
    prueba de humo con el camino completo por el ABI público.
- **VERIFICADO:** `zig build test -Ddecoder=miniaudio` → **48/48** (31 previos + 5
  de paisaje + 5 de BPM + 1 de `Dsp.Settings` + 6 nuevos de root, incluidos 4 de
  extremo a extremo que no se saltan). `zig build smoke -Dsmoke-dir=/tmp` →
  **0 fallos**, con `export: 576044 y 192044 bytes` (3 s y recorte de 1 s).
  `nm -D` → **199** símbolos `ch_*` (antes 193; +6). `zig fmt --check` limpio en
  lo tocado; `gcc -fsyntax-only -std=c2x -Wall -Wextra` limpio en `cue.c`,
  `smoke.c` y la cabecera, y un `abicheck.c` con punteros a los 6 símbolos nuevos
  compila. `zig build` instala el `.so` sin avisos.
- **NO VERIFICABLE AQUÍ:** sin dispositivo de audio real ni Android (el smoke usa
  el decodificador de miniaudio); nada de Dart en este pedido, así que tampoco
  `flutter analyze`/`flutter test`.
- **COMMITS:** este turno, un solo commit en `core/` + `docs/`.
- **ABIERTO / RIESGOS:** **R18** el paisaje aún no tiene mando en la UI (llega en
  el pedido 3); **R19** un tema de 5 min ocupa 57 MB como WAV S16 y tarda unos
  segundos. La ABI sigue en 3: los 6 símbolos son adiciones y la app los bindea
  con `providesSymbol` en el pedido 2. Nota de taller: el snapshot perdió los
  commits de la fase 2 en el índice local (seguían en `origin`); se recuperó
  `1d2344f` con `fetch` + `reset --hard` tras respaldar los ficheros en curso.

---

## 2026-11-21 · turno 13 · FASE 2: núcleo DSP audiófilo, 9D espacial y R14

- **PEDIDO:** Fase 2 en cuatro commits atómicos y reversibles: (1) fix R14
  (directorio persistente real); (2) 9D espacial + potenciador estéreo +
  karaoke en el núcleo; (3) crossfeed Bauer + modo noche + dither TPDF;
  (4) bindings y estado Dart de todo lo anterior. `RIESGO ACEPTABLE`: **no**
  en los cuatro.
- **HECHO (1, `84532c9`):** canal `cyberhex/storage` con `getAppDataDir` →
  `context.filesDir.absolutePath`, enganchado en `ensureEngine` (el motor nace
  antes que cualquier actividad) y, idempotente, en `configureFlutterEngine`.
  Dart: `StorageDirectory.prepare()` en `main()` resuelve
  `CYBERHEX_DATA_DIR` → canal Android → `$XDG_DATA_HOME/cyberhex` →
  `~/.local/share/cyberhex` → `%APPDATA%\CyberHex` → temporal, y crea el
  directorio. `SessionStore` y `FavoritesStore` lo usan por defecto, así que la
  pantalla de biblioteca también acierta sin tocarla. 7 tests nuevos.
- **HECHO (2, `1aca4cf`):** `core/src/dsp_spatial.zig` con `Spatial9D`
  (ITD ≤ 0.75 ms por línea de retardo, ILD de potencia constante y sombra
  craneal de 3 kHz en el oído que se aleja), `StereoEnhancer` (Mid/Side +
  punch por residuo armónico de `tanh` sobre < 120 Hz) y `VocalCut` (dos polos
  a 130 Hz con compensación del grave). 8 exports nuevos. De paso se arregla
  `sleepMs`, que llamaba a `poll` con una lista vacía y hacía imposible correr
  `zig build smoke` en Zig 0.17.
- **HECHO (3, `f857b78`):** `Crossfeed` Bauer (retardo de 12 muestras = 250 µs
  + paso bajo de 700 Hz) sustituyendo el inline; `NightMode` (RMS con ataque
  2 ms y relajación 300 ms, umbral -12 dBFS, hasta 4:1 y compensación);
  `ch_audio_quantize_s16` con dither TPDF (±1 LSB, dos uniformes de un
  xorshift32 por canal) y `ch_audio_set_s16` que reabre el dispositivo y
  reanuda. 6 exports nuevos.
- **HECHO (4, este commit):** 18 miembros nuevos en `PlayerApi` (63), todos
  con `providesSymbol`; `PlayerSnapshot` con los once campos DSP dentro de
  `copyWith`/`==`/`hashCode` (`Object.hashAll`); setters y alternancias en
  `PlayerController` con `_refresh()`; `FakePlayer` recortando igual que el
  motor. 8 tests nuevos.
- **VERIFICADO:** `zig build test -Ddecoder=miniaudio` **31/31**;
  `zig build smoke` **0 fallos**; `gcc -fsyntax-only -std=c2x -Wall -Wextra`
  limpio en `audio.c` y en la cabecera; `nm -D` del `.so`: 193 `ch_*` y los 12
  símbolos nuevos; tree-sitter-dart **22/22**; `PlayerApi` **63/63** en
  `NativePlayer` y `FakePlayer`; `lib` 5 100 líneas, `test` 1 970, 80 casos.
- **NO VERIFICABLE AQUÍ:** `flutter analyze`/`flutter test` y `kotlinc` (sin
  SDK): los 80 casos Dart están escritos, no ejecutados. Tampoco hay
  `/dev/snd` en este contenedor: la prueba de humo mide niveles porque el
  motor funciona sin dispositivo, pero un oído humano no ha escuchado el 9D.
- **COMMITS:** `84532c9` (1), `1aca4cf` (2), `f857b78` (3) y el de este turno.
- **ABIERTO / RIESGOS:** **R16** el DSP no tiene todavía interfaz (fase
  siguiente); **R17** coste de la cadena (despreciable y saltada con
  `isIdle()`); sigue **R15** (duración en la biblioteca). Pendiente de
  decisión del arquitecto: si el estado DSP debe viajar en
  `ch_engine_save_state` (hoy no) o quedarse solo en la sesión de Dart.

---

## 2026-11-21 · turno 12 · FASE 1B: cola, biblioteca y sesión

- **PEDIDO:** Fase 1B en tres commits atómicos y reversibles: (1) bindings FFI
  y estado de cola y biblioteca; (2) pantalla de cola + guardado automático de
  sesión; (3) pantalla de biblioteca con favoritos. `RIESGO ACEPTABLE`: **no**
  en los tres.
- **HECHO (1, `27b567f`):** `QueueItem` (path/title/artist) y `LibraryTrack`
  (path/title/extension/directory) inmutables con `==`/`hashCode`;
  `PlayerSnapshot` gana `queue`, `queueIndex` y `queueProtected`. 19 símbolos
  nuevos con `providesSymbol` (`play_index`, `load_add`, los nueve
  `queue_*`, los seis `ch_library_*`) que quedan en `null` con una `.so`
  vieja. Cola espejada en `_queuePaths` porque el contrato no exporta
  `queue_path`; `load_add` y el escaneo corren en `Isolate.run`. Controlador:
  `playAt`, `enqueue`, `playNext`, `loadAndPlay`, `moveQueueItem`,
  `removeQueueItem`, `clearQueue`, `scanDirectory` y el flag
  `queueProtected`, que hace que `openFile` use `load_add` en vez de `load`.
  `_refreshQueue()` solo relee ante `EV_QUEUE`/`EV_TRACK` o tras una mutación
  nuestra (el tick es de 80 ms y construir `QueueItem` cuesta). 11 tests
  nuevos.
- **HECHO (2, `ed2d444`):** `lib/ui/queue_sheet.dart` (hoja modal con
  `ReorderableListView`, `Dismissible`, salto al tocar, vaciar con
  confirmación y el interruptor «cola protegida») y botón de cola en la
  cabecera. `lib/core/session_store.dart`: `SessionSnapshot` +
  `SessionStore` (JSON con `.tmp`→rename, `fromJson` defensivo, nunca lanza) +
  `SessionKeeper`, que restaura al arrancar sin bloquear (ajustes, cola,
  `playAt`+`pause`+`seek` para no soltar audio) y guarda con 600 ms de
  antirrebote al pausar o cambiar de pista. `main.dart` solo lo monta con el
  motor real: con controlador inyectado no se toca el disco. 14 tests nuevos.
- **HECHO (3, este commit):** `lib/ui/library_page.dart` (pestañas
  Canciones/Álbumes/Artistas/Carpetas/Favoritos, búsqueda instantánea sin
  tildes, orden por título/artista/álbum/duración, filtro «ocultar < 30 s»,
  menú contextual con reproducir ahora / siguiente / añadir a la cola /
  favorito / ficha técnica) y `lib/core/favorites_store.dart` (JSON atómico,
  `ChangeNotifier`, `FavoritesStore.memory()` para pruebas). Artista y álbum
  salen de la jerarquía de carpetas porque el núcleo solo entrega rutas.
  Botón de biblioteca en la cabecera del reproductor. 11 tests de widget.
- **VERIFICADO:** tree-sitter-dart 22/22 sin errores; `PlayerApi` 45/45
  miembros implementados en `NativePlayer` **y** `FakePlayer`; cifras: `lib`
  4 602 líneas, `test` 1 632, 66 casos; sin dependencias nuevas; `core/`,
  `android/` y `pubspec.yaml` intactos.
- **NO VERIFICABLE AQUÍ:** `flutter analyze`/`flutter test` (sin SDK): los 66
  casos están escritos, no ejecutados. Los tres commits tocan solo
  `lib/`, `test/` y `docs/`.
- **COMMITS:** `27b567f` (1), `ed2d444` (2), y el de este turno (3).
- **ABIERTO / RIESGOS:** **R14** la sesión y los favoritos no llegan a un
  directorio privado en Android sin un canal nativo (15 líneas en `android/`,
  pedido aparte); **R15** sin consulta de duración por ruta, la ordenación por
  duración y el filtro de cortas solo ven lo ya reproducido. Pendiente de
  decisión: si la biblioteca debe recordar la última carpeta escaneada.

---

## 2026-11-21 · turno 11 · FASE 1A: Recientes, apertura desde el sistema y repeat/shuffle

- **PEDIDO:** Plan Maestro, fase 1A en tres commits atómicos: (1) P0.4 motor
  cacheado en la `Application` + R12 icono hexagonal; (2) P0.3 abrir audios con
  `ACTION_VIEW` y `%U`; (3) repetir/aleatorio desde el núcleo hasta la UI.
  `RIESGO ACEPTABLE`: sí, sí, **no**.
- **HECHO (1, `bff248c`):** `CyberHexApplication` (nueva) crea el
  `FlutterEngine` en `onCreate`, ejecuta `DartEntrypoint.createDefault()`, lo
  cachea como `"cyberhex_engine"` y engancha `MediaBridge` **antes** de que
  exista ventana. `MainActivity.provideFlutterEngine()` devuelve ese motor y
  `shouldDestroyEngineWithHost()` responde `false`. `MediaBridge.connect()`
  pasó a ser idempotente. Manifest: `android:name=".CyberHexApplication"`.
  `MediaSessionService` usa `R.drawable.ic_launcher_foreground` como `smallIcon`.
- **HECHO (2, `df02fef`):** manifest con `<intent-filter>` de `ACTION_VIEW`
  (`DEFAULT`+`BROWSABLE`, `content`/`file`, `audio/*`); `MainActivity` captura el
  `Uri` en `onCreate` (solo si `savedInstanceState == null`) y en `onNewIntent`,
  copia los `content://` a `cacheDir/shared_audio/shared_<hash>.<ext>`
  (extensión por MIME y luego por `DISPLAY_NAME`) y los entrega por el canal
  `cyberhex/intent` (`getInitialFile` / `onOpenFile`, con el primer archivo
  pendiente hasta que Dart pregunte). `packaging/linux/cyberhex.desktop`:
  `Exec=cyberhex %U` + `MimeType` de audio. Dart: `ExternalFileChannel`
  (carga y reproduce, ignora `MissingPluginException`), enganchado en
  `main.dart` y liberado en `dispose()`. 8 tests nuevos con
  `TestDefaultBinaryMessengerBinding`.
- **HECHO (3, este commit):** `PlayerSnapshot` gana `repeatMode` (0/1/2) y
  `shuffle`; `NativePlayer` bindea `ch_engine_set_repeat`, `ch_engine_repeat`,
  `ch_engine_set_shuffle` y `ch_engine_shuffle` con `providesSymbol`;
  `PlayerApi`/`PlayerController` exponen `cycleRepeat()` (0→1→2→0, leyendo del
  motor para no desincronizarse) y `toggleShuffle()`; `FakePlayer` los
  implementa; `player_page.dart` añade una fila con dos píldoras que **escriben
  el estado** ("Aleatorio: sí/no", "Repetir: no/todo/una") y cambian de color,
  icono (`repeat` ↔ `repeat_one`) y tooltip. 3 tests nuevos del controlador.
- **VERIFICADO:** tree-sitter-dart 16/16 limpio; comprobador de firmas 31/31 en
  `NativePlayer` y `FakePlayer`; canales cruzados `cyberhex/intent`
  (`getInitialFile` y `onOpenFile` con el mismo nombre a ambos lados) y el de
  medios intacto; manifest con dos `intent-filter` y XML válido; escáner de
  llaves/paréntesis en los 4 `.kt` balanceado. Sin tocar `core/`.
- **NO VERIFICABLE AQUÍ:** `flutter analyze`, `flutter test`, `kotlinc`, Gradle y
  toda prueba en el teléfono (no hay SDK ni JDK).
- **COMMITS:** `bff248c`, `df02fef`, este.
- **ABIERTO / RIESGOS:** el `.desktop` ya pasa `%U` pero el runner de Linux no
  entrega argv a Dart (P0.6); en escritorio el canal de intents no existe y todo
  pasa por `MissingPluginException`; falta el primer `flutter build apk` real.

---

## 2026-11-21 · turno 10 · Fusión de `main` y primer merge a `main`

- **PEDIDO:** "mergea todo". Antes hubo que integrar los dos commits que `main`
  ganó mientras trabajábamos (`core: A-B loop, crossfeed, mono/balance,
  medidores, estado persistente y hojas CUE; Android portable ARMv8-A` y
  `core: sonoridad EBU R128, picos, ganancia manual y guardar carátula`).
- **CONFLICTOS (3) y resolución:**
  - `core/build.zig`: la versión de `main` duplicaba la selección de
    decodificador ya refactorizada aquí. Se conserva la de la rama
    (`-Ddecoder=auto|ffmpeg|miniaudio`, `haveFfmpeg*`, mensajes claros) y se
    añaden las tres fuentes C nuevas de `main` (`cue.c`, `fileio.c`,
    `analysis.c`).
  - `core/src/root.zig`: fusión automática dejó **duplicados** que Zig no
    acepta (`balance_bits`, `ab_start`, `ab_end`, `ch_engine_set_balance`,
    `ch_engine_balance`) y un bucle `render` con dos versiones del mismo tramo.
    Se unificó: un solo `balance_bits`, un solo par A-B, un solo export de
    balance; `mono` desaparece como campo y **`ch_engine_set_mono` ahora escribe
    `chan_mode`** (0 estéreo, 1 mono, 2 intercambiados), así que la API vieja
    sigue funcionando y hay un solo mando de canales. El bucle quedó:
    fade con `fade_coeff` (respeta el fundido de pausa de ~50 ms) → modo de
    canales → **crossfeed Bauer** de `main` → balance por canal → limitador →
    medidores.
  - `core/API.md`: una sola cabecera
    `### Android: arm64-v8a portable (objetivo: Redmi Note 13, Snapdragon 685)`,
    conservando la sección de `-Ddecoder` y `zig build smoke`.
- **VERIFICADO AQUÍ:** `zig build test -Ddecoder=miniaudio` → *test success*
  (13 tests, ahora compilando también `cue.c`, `fileio.c` y `analysis.c`);
  `zig build -Drelease=true` → `.so` de 4,3 MB con **173 exports `ch_*`**;
  `gcc -fsyntax-only -std=c2x -Wall -Wextra` limpio en las 9 fuentes C;
  comprobador de símbolos: los **40** que pide `native_player.dart` están en la
  `.so` (ninguno queda sin `providesSymbol`); ABI sigue en **3**.
- **NO VERIFICABLE AQUÍ:** nada nuevo; sigue sin haber SDK de Flutter ni JDK.
- **COMMITS:** merge `main` → `arena/3351fdb0-cyberhex`, y el merge de la rama a
  `main` por PR.
- **ABIERTO / RIESGOS:** R11 (Recientes mata el motor), R12 (icono de
  notificación), R13 (FGS desde background). La nueva API de `main` (R128, CUE,
  picos) **no está bindeada en Dart todavía**: es P0.5.

---

## 2026-11-21 · turno 9 · P0.1: next/previous, canal de medios y servicio Kotlin

- **PEDIDO:** tres pedidos estrictos, un commit reversible cada uno: (1) exponer
  `next()`/`previous()` desde el FFI hasta `PlayerApi`; (2) puente Dart del canal
  `cyberhex/media` enganchado en `main.dart` solo en Android; (3) servicio en
  primer plano con `MediaSession` en Kotlin. `RIESGO ACEPTABLE`: no, no, **sí**.
- **HECHO (P1, commit `f43f040`):** `_Bindings` enlaza `ch_engine_next` y
  `ch_engine_previous` con `providesSymbol` (si la `.so` no los exporta quedan en
  `null` y son no-op); `PlayerApi` declara `next()`/`previous()`; `NativePlayer`,
  `PlayerController` (con `_refresh()`) y `FakePlayer` los implementan; 2 tests
  nuevos (llegan al motor / se ignoran tras `dispose`). No toca `core/`,
  `android/`, `pubspec.yaml` ni `lib/ui/`.
- **HECHO (P2, commit `fdf07ed`):** `lib/platform/media_session_channel.dart`
  (247 líneas): escucha el controlador y su `position`; `updateMetadata` al
  cambiar pista/etiquetas/duración/carátula; `updateState` con throttle por
  **segundo entero** de posición; comandos entrantes `play`, `pause`, `toggle`,
  `next`, `previous`, `seek` (recortado a `[0, duración]`), `setVolume`, `duck`
  (25 % del volumen guardado, restaurado exacto; `duck(true)` repetido no pierde
  el original); `MissingPluginException` ignorado; `main.dart` lo engancha bajo
  `Platform.isAndroid` y lo suelta en `dispose()` antes del controlador. 7 tests
  con `TestDefaultBinaryMessengerBinding`. Sin paquetes nuevos.
- **HECHO (P3, este commit):** `MediaSessionService.kt` (566 líneas) y
  `MediaBridge.kt` (205), `MainActivity.kt` (52), `AndroidManifest.xml`.
  FGS `mediaPlayback` (`START_NOT_STICKY`, `stopWithTask="false"`); pausa →
  `STOP_FOREGROUND_DETACH` (`stopForeground(false)` < API 24) con
  `setOngoing(false)` + `deleteIntent` para cerrar deslizando; `MediaMetadata`
  con duración y carátula (≤1024 px); `PlaybackState` con play/pause/play-pause/
  skip next/skip previous/seek/stop; receptor dinámico de
  `ACTION_AUDIO_BECOMING_NOISY`; audio focus completo (LOSS→pausa,
  LOSS_TRANSIENT→pausa+reanuda en GAIN, CAN_DUCK→`duck(true)`/`duck(false)`);
  `FLAG_IMMUTABLE` desde API 23; ramas por SDK en 26/29/33; `POST_NOTIFICATIONS`
  en runtime desde `onPostResume`. `MediaBridge` encola hasta 16 comandos si el
  canal no está adjunto y los drena en `configureFlutterEngine`.
- **VERIFICADO:** tree-sitter-dart 14/14 sin errores; comprobador de firmas
  (25/25 miembros en `NativePlayer` y `FakePlayer`); grep cruzado del canal
  (Dart acepta los 7 comandos que Kotlin emite; Kotlin acepta los 2 métodos que
  Dart envía; mismo nombre de canal); `ElementTree` valida el manifest (6
  permisos, servicio `mediaPlayback`); escáner de llaves/paréntesis en los 3
  `.kt` (balanceados). Sin `core/`, `build.gradle.kts`, `settings.gradle.kts` ni
  `libs.versions.toml` en el diff.
- **NO VERIFICABLE AQUÍ:** `flutter analyze`, `flutter test`, `kotlinc`, Gradle y
  cualquier prueba en el teléfono (no hay SDK ni JDK). El Kotlin se entrega
  "escrito, no compilado".
- **COMMITS:** `f43f040` (P1), `fdf07ed` (P2), este (P3).
- **ABIERTO / RIESGOS:** R11 (quitar la tarea de Recientes destruye el
  `FlutterEngine` y con él el audio → P0.4), R12 (falta un *small icon*
  monocromo propio), R13 (Android 12+ prohíbe arrancar el FGS desde background:
  hoy se arranca al pulsar play con la app delante).

---

## 2026-11-21 · turno 8 · Informe para el arquitecto

- **PEDIDO:** resumen del trabajo y traspaso a un arquitecto externo; todo lo
  que se haga debe quedar documentado en `.md` para control y visión.
- **HECHO:** creado `docs/INFORME.md` (estado real, contratos, riesgos, backlog
  P0–P3, entorno del agente, protocolo de pedidos) y esta bitácora. Sin cambios
  de código.
- **VERIFICADO:** datos del informe medidos, no estimados: 26 commits, 5 691
  líneas de núcleo, 1 762 de app, 327 de tests, 97 exports FFI, ABI 3, 13 tests
  Zig, 11 Dart.
- **NO VERIFICABLE AQUÍ:** —
- **COMMITS:** `docs: informe maestro y bitácora para el arquitecto`
- **ABIERTO:** ningún pedido del arquitecto todavía. Siguiente candidato P0:
  MediaSession + servicio en primer plano (Android) o biblioteca/cola (Dart).

---

## 2026-11-21 · turno 7 · Escritorio Arch + icono y permisos en Android

- **PEDIDO:** "app de escritorio para Arch y app completa para Android", sin web.
- **HECHO:**
  - `linux/CMakeLists.txt`: vigila `include/`, `vendor/`, `build.zig.zon`;
    `-DCYBERHEX_DECODER`; `touch` tras compilar para que el `--prefix` de Zig no
    dispare recompilaciones.
  - `packaging/linux/`: `PKGBUILD`, `cyberhex.desktop`, `cyberhex.svg`.
  - Ventana `CyberHex` 1000×780.
  - Android: icono adaptativo propio (hexágono), permisos `READ_MEDIA_AUDIO`,
    `READ_EXTERNAL_STORAGE` ≤12 y `WAKE_LOCK`; los de servicio en primer plano
    quedan comentados hasta que exista el servicio.
- **VERIFICADO:** harness de CMake 4.4 + Zig 0.17.1 sobre el bloque real
  (compila, 2ª pasada no-op, `touch build.zig` recompila). XMLs del icono
  válidos. `.so` con los símbolos nuevos.
- **NO VERIFICABLE AQUÍ:** `flutter build linux`, `flutter build apk`, `makepkg`.
- **COMMITS:** `276868c`, `c1ff6af`, `a9767fd`, `a3e5f31`, `c2755c3`
- **ABIERTO:** R10 (la música se corta al salir de la app), R2 (sin FFmpeg en
  Android no hay `.m4a`), abrir archivos desde el gestor.

---

## 2026-11-21 · turno 6 · Núcleo multiplataforma: decoder auto y prueba de humo

- **PEDIDO:** "enfoquémonos al 100 % en el core, funciones y todo" con dos
  versiones (PC y Android).
- **HECHO:**
  - `build.zig`: `-Ddecoder=auto|ffmpeg|miniaudio`; en PC detecta FFmpeg con
    `pkg-config`, en Android comprueba `third_party/ffmpeg-android/<abi>/lib`;
    si falta, avisa y compila con miniaudio. `-Ddecoder=ffmpeg` falla con
    mensaje claro (paso `addFail`, sin traza de pila).
  - `core/tests/smoke.c` + `zig build smoke`: sintetiza un WAV, reproduce y
    comprueba niveles, pausa, loop A-B, eventos, preamp, ReplayGain, balance y
    modo de canales. Portable a Android (`nanosleep`, sin libm).
  - Núcleo: `ch_engine_set_balance`, `ch_engine_set_channel_mode`,
    `ch_engine_abi_version` (ABI 3), versión 0.8.0.
  - `native_player.dart`: bindings de las cinco funciones nuevas.
- **VERIFICADO:** `zig build test` 13/13; `zig build smoke` **0 fallos**;
  build nativo y cruzado aarch64; `-Ddecoder=ffmpeg` falla como debe.
- **NO VERIFICABLE AQUÍ:** nada nuevo de Dart.
- **COMMITS:** `6a5e44a`, `77dc231`, `f5f5f46`, `1bfe206`
- **ABIERTO:** latencia/búfer configurable, crossfeed, dither, CUE.

---

## 2026-11-21 · turno 5 · Verificación real y corrección de banderas

- **PEDIDO:** "¿no podés hacer esto?" (`flutter analyze && flutter test`,
  `zig build`).
- **HECHO:** intento de instalar Dart/Flutter (imposible: solo hay salida a
  github/npm/pypi y el SDK vive en `storage.googleapis.com`). Sustitutos:
  tree-sitter-dart sobre los 12 archivos, verificación del layout de `ch_event`
  contra el header, revisión de imports y constantes de tema, cross-compile
  aarch64, y corrección de la documentación de banderas de Zig 0.17.
- **VERIFICADO:** 12/12 archivos Dart sin errores de sintaxis; `sizeof(ch_event)`
  = 24 B con offsets 0/4/8/16 = `_ChEvent`; `--release=*` y `-Drelease=*`
  válidos, `-Doptimize=*` **no**.
- **NO VERIFICABLE AQUÍ:** tipos de Dart (necesita el analizador real).
- **COMMITS:** `1dc1399` (y correcciones de docs en turnos siguientes)
- **ABIERTO:** R1 (nadie ha pasado `flutter analyze`).

---

## 2026-11-21 · turno 4 · Motor de audio: vúmetro, preamp, fade, A-B

- **PEDIDO:** "añadir al motor de audio" (segunda mitad de la tanda elegida).
- **HECHO:** `ch_engine_levels` (RMS/pico por canal, caída 200 ms, a cero al
  pausar), `ch_engine_set_eq_preamp`, `ch_engine_set_replaygain_mode` (+R128),
  `ch_engine_set_pause_fade`, `ch_engine_set_loop/loop_start/loop_end`,
  `ch_engine_skipped_tracks`; `openNextAuto` salta pistas ilegibles. La posición
  cuenta el audio del fundido (**arregla B6**).
- **VERIFICADO:** `zig test` 13/13; `.so` con los 11 símbolos; humo en C: RMS
  0,3514 y pico 0,4984 para un tono de 0,5, pausa con delta `0,00000`, 10/10
  muestras dentro del tramo A-B.
- **NO VERIFICABLE AQUÍ:** la UI del vúmetro (no existe).
- **COMMITS:** `d82e41b`, `1aa636d`, `e2b8308`
- **ABIERTO:** que A-B se cancele al cambiar de pista (documentado), R4.

---

## 2026-11-21 · turno 3 · Motor de estado en Dart

- **PEDIDO:** "añadir al motor de estado" (primera mitad de la tanda elegida).
- **HECHO:** `PlayerApi`, `PlayerSnapshot`, `PlayerEvent`; `PlayerController`
  (bombeo 80 ms, `ValueNotifier` de posición, snapshot con `==`); `NativePlayer`
  implementa el contrato y por fin consume `ch_engine_poll_event`; `main.dart`
  crea el motor; `PlayerPage` pasa a `ListenableBuilder`; `FakePlayer` + 10
  tests Dart sin la `.so`.
- **VERIFICADO:** sintaxis (tree-sitter) y revisión manual; el resto queda del
  lado del usuario.
- **NO VERIFICABLE AQUÍ:** `flutter test`, `flutter analyze`.
- **COMMITS:** `46772ef`, `e0767b3`, `1dc1399`
- **ABIERTO:** R1.

---

## 2026-11-21 · turnos 1–2 · Auditoría y dos tandas de correcciones

- **PEDIDO:** "analiza esto", "¿qué podés mejorar?", ejecutar fases 1 y 2.
- **HECHO:** `ANALISIS.md` con hallazgos A/B/C; EQ de 36 bandas real (antes 10
  con etiquetas inventadas) y `set_band_gain` que conserva el resto; metadatos y
  carátula en la UI; carga en isolate con spinner; tarea de Gradle incremental;
  cola sin vaciar (`play_index`/`load_add`); fuera los spinlocks del callback;
  reinicio del EQ por banda; biblioteca a prueba de ciclos y O(n²); la pantalla
  deja de reconstruirse cada 250 ms; README real y LICENSE MIT.
- **VERIFICADO:** `gcc -fsyntax-only` de los 5 `.c`; `zig test` 6→12 tests; humo
  C con WAV; ASan/UBSan sobre la biblioteca.
- **NO VERIFICABLE AQUÍ:** nada de Flutter.
- **COMMITS:** `2a330cd`, `cb70420`, `db40214`, `2f55173`, `b519832`, `cf08ef1`,
  `3db1560`, `ba04bf0`, `ced0785`, `0962ae3`, `6e19f24`
- **ABIERTO:** A4 (FFmpeg en git), B8 (Android en segundo plano), B9 ampliado.

---

## 2026-12-01 · borrar/ocultar pistas y widget con título real

- **PEDIDO:** poder «borrar» una canción de dos formas (quitarla de la
  biblioteca sin tocar el archivo o borrarla del teléfono) y que el widget de
  inicio muestre el nombre de la canción.
- **HECHO:**
  - `HiddenTracksStore` (`hidden_tracks.json`): persiste las rutas ocultas y
    `scanDirectory` las filtra, así un reescaneo no las devuelve.
  - `PlayerController.hideTrack`, `restoreHiddenTracks` y `deleteTrack`; este
    último saca la pista de la cola, borra el archivo y limpia el oculto.
  - Menú de pista con «Quitar de la biblioteca» y «Borrar del teléfono»
    (confirmación explícita, aviso de que es permanente). El menú de la
    biblioteca ofrece «Mostrar N ocultas».
  - `NativePlayer.syncTrackInfo` toma la ruta de la cola cuando el motor cambia
    de pista por `playAt`/`next`/gapless; los archivos sin etiqueta llegan a
    Android con su título y el widget deja de caer a «CyberHex».
  - Pruebas: `playList` abre la pista pedida, ignora duplicados y acota el
    índice; ocultar sobrevive al reescaneo; borrar elimina archivo, cola y
    biblioteca.
- **VERIFICADO:** `flutter test --no-pub` **276/276**; `flutter analyze --no-pub`
  0 errores.
- **VERSIÓN:** `1.1.5+7`.

---

## 2026-12-10 · turno · Karaoke que quita la voz, modo coro y adiós a la saturación

- **PEDIDO:** que el karaoke quite la voz de verdad (no solo baje el volumen) y
  un «modo coro» con varias voces como un coro de personas. Además, algunas
  pistas «se saturaban» respecto a otros reproductores.
- **HECHO:**
  - `VocalCut` pasa a pasa-banda de 4.º orden (dos biquads por lado) en la banda
    de voz (~130 Hz–7 kHz): los bordes caen el doble de rápido, así que quita la
    voz sin comerse graves ni aire. Curva de profundidad perceptual: al 85 % del
    interruptor ya cancela ~97 % de la voz centrada. Compensación de ganancia
    (`VOCAL_MAKEUP`) para que no parezca que solo baja el volumen. El lateral
    (instrumentos en L−R) queda intacto.
  - `Chorus` nuevo: 1..4 copias de la señal con LFO propio (velocidad, retardo
    y paneo distintos), como varias personas cantando. Realtime, sin reservar.
  - Cadena `Dsp` ordenada como karaoke → coro → 9D → ancho/punch → crossfeed →
    noche; exportado en `Settings`/`applySettings`/`isIdle` y en el clon del
    exportador WAV.
  - Exports `ch_engine_set_chorus` / `ch_engine_chorus`; binding FFI
    (`setChorusVoices`/`chorusVoices`), campo `AudioSettings.chorusVoices` y
    control «Coro (voces)» en el Laboratorio de audio.
  - **Saturación:** techo analógico suave `softClip()` al final del render (por
    encima de 0.98 curva con `tanh` hacia 1.0, inaudible por debajo) y limitador
    activado por defecto en el motor. Así ninguna ruta (EQ, refuerzo, DSP)
    recorta en seco aunque el usuario apague el limitador.
- **VERIFICADO:** `zig test core/src/dsp_spatial.zig` **19/19** (incluye «al 85 %
  ya quita casi toda la voz y respeta el lateral» y «coro: apagado es identidad
  y encendido no se dispara»); `flutter test --no-pub` **352/352**;
  `flutter analyze --no-pub` 0 errores. Núcleo arm64 recompilado
  (`md5 7f277a1ac6d7e3fd043b98aea2fa4d65`), APK arm64 34,9 MB.
- **PENDIENTE:** instalar en el Redmi (desconectado por USB inestable) y probar
  en el aparato que la notificación no pausa y que karaoke/coro suenan como se
  espera.
- **VERSIÓN:** `1.2.34+42`.

## 2026-12-13 — Reproductor estilo Mochy (1.2.36+46)

- **QUÉ:** el reproductor a pantalla completa arranca por defecto con el look
  Mochy (`PlayerLayout.flagship`: «Vidrio líquido y portada a sangre»), en vez
  del `classic` antiguo. No cambia el motor; solo el layout por defecto. Se
  añade migración única: quien tenía guardado el default viejo (clásico +
  disco giratorio) pasa a flagship; las elecciones explícitas se respetan.
- **MODO HÍBRIDO:** se mantiene la fila «Online» de Inicio (YouTube Music,
  Spotify, SoundCloud, Bandcamp) que abre el reproductor web oficial dentro de
  la app vía `WebMusicPage` (sin extraer audio por DRM).
- **VERIFICADO:** `flutter analyze --no-pub` sin errores (solo `info` de
  imports preexistentes); `flutter test --no-pub` **353/353**; APK arm64
  34,9 MB; instalado en el Redmi `ci8dx8bmemsss4jr`, `logcat -s CyberHex.Media`
  → `servicio creado: ducking + coro potencia constante + reproductor Mochy
  (build 1.2.36)`, sin FATAL.
- **VERSIÓN:** `1.2.36+46`.

## 2026-12-13 — Soporte DTS (1.2.37+47)

- **QUÉ:** se reconoce la extensión `.dts` (DTS Coherent Acoustics). La
  decodificación ya la daba FFmpeg: el núcleo Android enlaza `libavcodec` con
  todos los decodificadores nativos, incluido `ff_dca_decoder` (verificado con
  `nm`). Solo faltaba que la app listara la extensión.
- **DÓNDE:** `core/src/library.c` (`default_exts`), `lib/ui/player_page.dart`
  (selector de archivos), `lib/ui/network_page.dart` (`isAudio`),
  `lib/core/audio_downloader.dart` (`_looksLikeAudio`). El badge de formato la
  muestra como «DTS» sin cambios.
- **LÍMITE:** el decodificador `dca` saca solo el core; DTS-HD/MA lossless no se
  decodifica entero. Solo se promete reproducir `.dts` (core).
- **VERIFICADO:** núcleo arm64 recompilado (`md5 b6bac178fa980859393b2ab5663a1ce0`),
  APK arm64 34,9 MB, instalado en `ci8dx8bmemsss4jr`; `logcat -s CyberHex.Media`
  → `... reproductor Mochy + DTS (build 1.2.37)`, sin FATAL.
- **VERSIÓN:** `1.2.37+47`.

## 2026-12-13 — Rediseño real del reproductor Flagship Mochy (1.2.38+48)

- **QUÉ (visual, sin tocar motor):**
  - Fondo del Flagship = **portada difuminada** (sigma 64) con velo más suave
    (alpha 0.34/0.52) en vez de la portada cruda tapada por el degradado; se ve
    el color real de la carátula como ambiente.
  - **Panel de controles** más «vidrio líquido»: blur 30, degradado blanco
    translúcido, borde más marcado y sombra; radio 28.
  - **Halo** en la carátula: resplandor del color de acento + sombra, y carátula
    Flagship más grande (máx. 400 px).
  - Badge de formato junto al título ya existía (`_FormatPill`).
- **VERIFICADO:** `flutter analyze --no-pub` sin errores en player_page;
  `flutter test --no-pub` **353/353**; APK arm64 34,9 MB; instalado en el Redmi
  `ci8dx8bmemsss4jr`; `logcat -s CyberHex.Media` → `... Mochy Flagship + DTS
  (build 1.2.38)`, sin FATAL.
- **VERSIÓN:** `1.2.38+48`.

## 2026-12-14 — Refuerzo de volumen hasta 500 % (1.2.39+49)

- **QUÉ:** el tope de «Refuerzo de volumen» sube de 300 % a **500 %** (factor
  1.0–5.0). Cambios en `native_player.dart` (clamp + ganancia dB), `player_api.dart`
  (clamp al cargar sesión), `audio_lab_sheet.dart` (slider max 5), y el ciclo del
  reproductor `_boostSteps = [1, 1.5, 2, 2.5, 3, 4, 5]`. El limitador (techo
  ~-1 dBFS) sigue protegiendo; a 500 % comprime más.
- **TEST:** actualizado a «se acota a 500 %» (setVolumeBoost(9) → 5) y
  `fake_player` clamp a 5.0.
- **VERIFICADO:** `flutter analyze --no-pub` sin errores; `flutter test --no-pub`
  **353/353**; APK arm64 34,9 MB construido.
- **PENDIENTE:** el Redmi `ci8dx8bmemsss4jr` se desconectó durante la instalación
  (`device not found`). Instalar al reconectar USB.
- **VERSIÓN:** `1.2.39+49`.

## 2026-12-15 — 12 estilos, app de PC, música del cell y sincronización (1.2.40+50)

- **Android:** instalado `1.2.40+50` en el Redmi `ci8dx8bmemsss4jr`
  (versionName 1.2.40, versionCode 50), sin FATAL.
- **Estilos nuevos (3, total 12):** `minimal` (carátula pequeña, controles
  compactos sin espectro), `neon` (disco girando sobre panel de cristal) y
  `cinema` (portada amplia con espectro y fondo difuminado). Enum en
  `lib/theme.dart`; UI en `player_page.dart` (`_coverArea`, `_controls`,
  `_background`, `_icon`).
- **App de PC (Linux):** `zig build -Drelease=true` → bundle en `zig-out/`
  (incluye `libcyberhex_core.so` x86_64 + `libapp.so` AOT). Instalada en
  `~/.local/opt/cyberhex/`, lanzador `~/.local/bin/cyberhex` y
  `~/.local/share/applications/cyberhex.desktop` + icono. `ldd` sin librerías
  faltantes.
- **Música del cell → PC:** `adb pull /sdcard/Music/.` → `~/Música/Desde_Telefono`
  (201 archivos, ~1,04 GB).
- **Sincronización automática:** `~/.local/bin/cyberhex-cell-music-sync.sh`
  (compara tamaño/mtime de `/sdcard/Music` vía `adb stat` y copia solo lo nuevo
  o cambiado; nunca borra en el PC) + timer de usuario
  `cyberhex-cell-music-sync.timer` cada 2 min, habilitado y probado.
- **TEST:** `flutter analyze --no-pub` sin errores; `flutter test --no-pub`
  **353/353**.
- **VERSIÓN:** `1.2.40+50`.
