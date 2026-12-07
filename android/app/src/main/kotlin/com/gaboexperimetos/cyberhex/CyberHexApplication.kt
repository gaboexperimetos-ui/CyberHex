package com.gaboexperimetos.cyberhex

import android.app.Application
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.Settings
import android.util.Log
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.Executors

/**
 * Application de CyberHex: crea el `FlutterEngine` **antes** que cualquier
 * actividad y lo deja en [FlutterEngineCache] bajo [ENGINE_ID].
 *
 * Por qué:
 *  * El motor de audio vive en Dart. Si el motor pertenece a `MainActivity`,
 *    al quitar la app de "Recientes" la actividad se destruye, el motor también
 *    y la música se corta aunque el servicio en primer plano siga vivo.
 *  * Cacheándolo aquí, el isolate de Dart sobrevive a la actividad: cerrar la
 *    ventana solo desengancha la vista, el `MediaSessionService` sigue
 *    publicando la notificación y el audio no se interrumpe.
 *
 * `MainActivity.provideFlutterEngine` devuelve este mismo motor y
 * `shouldDestroyEngineWithHost()` responde `false`, que es el contrato que
 * Flutter exige para no destruir un motor que no creó la actividad.
 *
 * Nota: se extiende `android.app.Application` y no
 * `io.flutter.app.FlutterApplication` porque esta última está deprecada desde
 * Flutter 3.29 y ya no aporta nada (era una subclase vacía de `Application`,
 * con su propio `onCreate` obsoleto); así el build no depende de una API en
 * retirada.
 */
class CyberHexApplication : Application() {

    override fun onCreate() {
        super.onCreate()
        // Arranca Dart (y con él el motor de audio) en cuanto nace el proceso:
        // así la reproducción no depende de que haya una ventana visible.
        ensureEngine(this)
    }

    companion object {
        /** Clave del motor en [FlutterEngineCache]. */
        const val ENGINE_ID = "cyberhex_engine"

        /** Motor cacheado, o `null` si todavía no se creó. */
        fun cachedEngine(): FlutterEngine? = FlutterEngineCache.getInstance().get(ENGINE_ID)

        /**
         * Devuelve el motor cacheado y, si no existe, lo crea, ejecuta su
         * entrypoint por defecto y lo engancha al [MediaBridge].
         *
         * Es idempotente: se puede llamar desde `Application.onCreate` y desde
         * `MainActivity.provideFlutterEngine` sin crear dos motores.
         */
        fun ensureEngine(context: Context): FlutterEngine {
            cachedEngine()?.let { return it }

            val appContext = context.applicationContext ?: context
            val engine = FlutterEngine(appContext)
            engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
            FlutterEngineCache.getInstance().put(ENGINE_ID, engine)

            // El canal se engancha aquí (no en la actividad): los botones del
            // casco y de la notificación tienen que funcionar sin ventana.
            MediaBridge.connect(engine, appContext)
            // Y el de almacenamiento también: Dart pregunta por el directorio
            // de datos en su `main()`, antes de que exista ninguna actividad.
            StorageBridge.connect(engine, appContext)
            return engine
        }
    }
}

/**
 * Canal `cyberhex/storage`: entrega a Dart el directorio privado de la app.
 *
 * Por qué existe: en Android puro en Dart no hay forma de llegar a
 * `context.filesDir` sin `path_provider` (una dependencia más) o sin este
 * canal. `cacheDir` es lo que el sistema puede vaciar cuando le falta espacio,
 * y por eso la sesión y los favoritos se perdían (R14 del informe).
 *
 * Contrato (§8.6): un único método, `getAppDataDir` → `String` con la ruta
 * absoluta de `filesDir`. Si el canal no existe (escritorio, pruebas), Dart
 * cae al temporal y sigue funcionando.
 */
internal object StorageBridge {
    private const val CHANNEL = "cyberhex/storage"
    private const val TAG = "CyberHex.Storage"

    private var channel: MethodChannel? = null

    /**
     * Extraer audio de un vídeo copia muestras (no recodifica): puede tardar
     * con archivos de varios GB, así que va fuera del hilo de UI. El resultado
     * del `MethodChannel` sí hay que devolverlo en el hilo principal.
     */
    private val worker = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    /** Idempotente: se puede llamar desde la Application y desde la actividad. */
    fun connect(engine: FlutterEngine, context: Context) {
        if (channel != null) return
        val appContext = context.applicationContext ?: context
        val methodChannel = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
        methodChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getAppDataDir" -> {
                    val dir = appContext.filesDir
                    if (dir == null) {
                        result.error("sin_directorio", "filesDir no disponible", null)
                    } else {
                        // Se crea por si el sistema limpió la carpeta: escribir
                        // en una ruta que no existe es el otro modo de perder
                        // datos.
                        if (!dir.exists()) dir.mkdirs()
                        Log.i(TAG, "filesDir: ${dir.absolutePath}")
                        result.success(dir.absolutePath)
                    }
                }

                // Abrir un enlace en el navegador o en la app oficial
                // (Spotify, YouTube Music…). `ACTION_VIEW` no necesita consultar
                // qué apps lo atienden; si no hay ninguna, lanza y se informa.
                "openUrl" -> {
                    val url = call.argument<String>("url")
                    if (url.isNullOrBlank()) {
                        result.error("url_vacia", "URL vacía", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url))
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        appContext.startActivity(intent)
                        result.success(true)
                    } catch (error: Exception) {
                        Log.w(TAG, "No se pudo abrir $url ($error)")
                        result.error("sin_app", "No hay app para abrir el enlace", null)
                    }
                }

                // Editar etiquetas exige escribir en archivos que no son de la
                // app. En Android 11+ eso solo lo permite «acceso a todos los
                // archivos»; leer música con READ_MEDIA_AUDIO no basta.
                "hasAllFilesAccess" -> {
                    val granted = Build.VERSION.SDK_INT < Build.VERSION_CODES.R ||
                        Environment.isExternalStorageManager()
                    result.success(granted)
                }

                "requestAllFilesAccess" -> {
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
                        result.success(true)
                    } else {
                        val opened = openAllFilesSettings(appContext)
                        if (opened) {
                            result.success(true)
                        } else {
                            result.error("sin_ajustes", "No se pudo abrir los ajustes", null)
                        }
                    }
                }

                // Borrado real del archivo. `File.delete()` basta cuando la app
                // tiene «acceso a todos los archivos»; si el archivo lo indexa
                // MediaStore se quita también de ahí para que no quede un
                // fantasma en la galería ni en la biblioteca del sistema.
                "deleteAudioFile" -> {
                    val path = call.argument<String>("path")
                    if (path.isNullOrBlank()) {
                        result.error("ruta_vacia", "Ruta vacía", null)
                        return@setMethodCallHandler
                    }
                    val file = File(path)
                    var deleted = try {
                        !file.exists() || file.delete()
                    } catch (error: Exception) {
                        Log.w(TAG, "File.delete falló para $path ($error)")
                        false
                    }
                    if (!deleted && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        deleted = try {
                            val where = "${MediaStore.Audio.Media.DATA} = ?"
                            appContext.contentResolver.delete(
                                MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                                where,
                                arrayOf(path),
                            ) > 0
                        } catch (error: Exception) {
                            Log.w(TAG, "MediaStore no pudo borrar $path ($error)")
                            false
                        }
                    }
                    if (deleted) {
                        result.success(null)
                    } else {
                        val hint =
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
                                !Environment.isExternalStorageManager()
                            ) {
                                "Concede «Acceso a todos los archivos» a CyberHex y vuelve a intentarlo."
                            } else {
                                "El archivo puede estar en una tarjeta de solo lectura o en uso."
                            }
                        result.error("no_borrado", hint, null)
                    }
                }

                // Lista los vídeos del teléfono para que el usuario elija de
                // cuáles extraer la música. La consulta va fuera del hilo de UI
                // por si hay miles de archivos.
                "listVideos" -> {
                    val outputDir = call.argument<String>("outputDir")
                        ?: defaultOutputDir()
                    worker.execute {
                        val videos = try {
                            queryVideos(appContext, outputDir)
                        } catch (error: Exception) {
                            Log.w(TAG, "No se pudieron listar los vídeos ($error)")
                            emptyList<Map<String, Any?>>()
                        }
                        mainHandler.post { result.success(videos) }
                    }
                }

                // Extrae la pista de audio del vídeo a un `.m4a` sin
                // recodificar: es una copia de las muestras, no una conversión.
                "extractAudio" -> {
                    val source = call.argument<String>("source")
                    val name = call.argument<String>("name")
                    val outputDir = call.argument<String>("outputDir")
                        ?: defaultOutputDir()
                    if (source.isNullOrBlank()) {
                        result.error("ruta_vacia", "Ruta vacía", null)
                        return@setMethodCallHandler
                    }
                    worker.execute {
                        try {
                            val out = extractAudio(appContext, source, name, outputDir)
                            mainHandler.post { result.success(out) }
                        } catch (error: Exception) {
                            Log.w(TAG, "No se pudo extraer audio de $source ($error)")
                            mainHandler.post {
                                result.error(
                                    "no_extraido",
                                    error.message ?: "No se pudo extraer el audio.",
                                    null,
                                )
                            }
                        }
                    }
                }

                else -> result.notImplemented()
            }
        }
        channel = methodChannel
    }

    private fun defaultOutputDir(): String =
        File(Environment.getExternalStorageDirectory(), "Music/CyberHex").absolutePath

    /** Vídeos indexados por el sistema, con lo que necesita la lista de selección. */
    @Suppress("DEPRECATION")
    private fun queryVideos(context: Context, outputDir: String): List<Map<String, Any?>> {
        val out = ArrayList<Map<String, Any?>>()
        val collection = MediaStore.Video.Media.EXTERNAL_CONTENT_URI
        val projection = arrayOf(
            MediaStore.Video.Media._ID,
            MediaStore.Video.Media.DISPLAY_NAME,
            MediaStore.Video.Media.DATA,
            MediaStore.Video.Media.DURATION,
            MediaStore.Video.Media.SIZE,
            MediaStore.Video.Media.MIME_TYPE,
        )
        context.contentResolver.query(
            collection,
            projection,
            null,
            null,
            "${MediaStore.Video.Media.DATE_ADDED} DESC",
        )?.use { cursor ->
            val idIndex = cursor.getColumnIndexOrThrow(MediaStore.Video.Media._ID)
            val nameIndex = cursor.getColumnIndexOrThrow(MediaStore.Video.Media.DISPLAY_NAME)
            val pathIndex = cursor.getColumnIndexOrThrow(MediaStore.Video.Media.DATA)
            val durationIndex = cursor.getColumnIndexOrThrow(MediaStore.Video.Media.DURATION)
            val sizeIndex = cursor.getColumnIndexOrThrow(MediaStore.Video.Media.SIZE)
            val mimeIndex = cursor.getColumnIndexOrThrow(MediaStore.Video.Media.MIME_TYPE)
            while (cursor.moveToNext() && out.size < 2000) {
                val id = cursor.getLong(idIndex)
                val path = cursor.getString(pathIndex) ?: ""
                val name = cursor.getString(nameIndex) ?: File(path).name
                if (name.isBlank()) continue
                val target = File(outputDir, "${safeBaseName(name)}.m4a")
                out.add(
                    mapOf(
                        "path" to path,
                        "uri" to ContentUris.withAppendedId(collection, id).toString(),
                        "name" to name,
                        "durationMs" to cursor.getLong(durationIndex),
                        "size" to cursor.getLong(sizeIndex),
                        "mime" to (cursor.getString(mimeIndex) ?: ""),
                        "extracted" to target.exists(),
                    )
                )
            }
        }
        return out
    }

    /**
     * Copia la pista de audio del vídeo a un `.m4a` (contenedor MP4) con
     * `MediaExtractor` + `MediaMuxer`. No reencodea: conserva el códec original.
     * Si el códec no cabe en MP4 (por ejemplo Opus/Vorbis de un WebM), falla
     * con un mensaje claro en vez de escribir un archivo roto.
     */
    @Throws(Exception::class)
    private fun extractAudio(
        context: Context,
        source: String,
        displayName: String?,
        outputDir: String,
    ): Map<String, Any?> {
        val extractor = MediaExtractor()
        try {
            if (source.startsWith("content://")) {
                extractor.setDataSource(context, Uri.parse(source), null)
            } else {
                extractor.setDataSource(source)
            }
            var audioTrack = -1
            var format: MediaFormat? = null
            for (index in 0 until extractor.trackCount) {
                val candidate = extractor.getTrackFormat(index)
                val mime = candidate.getString(MediaFormat.KEY_MIME) ?: ""
                if (mime.startsWith("audio/")) {
                    audioTrack = index
                    format = candidate
                    break
                }
            }
            if (audioTrack < 0 || format == null) {
                throw IllegalStateException("El vídeo no tiene pista de audio.")
            }
            val dir = File(outputDir)
            if (!dir.exists() && !dir.mkdirs()) {
                throw IllegalStateException("No se pudo crear $outputDir.")
            }
            val base = safeBaseName(displayName ?: source.substringAfterLast('/'))
            var target = File(dir, "${base}.m4a")
            var suffix = 2
            while (target.exists()) {
                target = File(dir, "${base} ($suffix).m4a")
                suffix++
            }
            extractor.selectTrack(audioTrack)
            val muxer = MediaMuxer(
                target.absolutePath,
                MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4,
            )
            var started = false
            try {
                val track = muxer.addTrack(format)
                muxer.start()
                started = true
                val buffer = ByteBuffer.allocateDirect(1 shl 20)
                val info = MediaCodec.BufferInfo()
                while (true) {
                    val size = extractor.readSampleData(buffer, 0)
                    if (size < 0) break
                    info.offset = 0
                    info.size = size
                    info.presentationTimeUs = extractor.sampleTime
                    info.flags = extractor.sampleFlags
                    muxer.writeSampleData(track, buffer, info)
                    extractor.advance()
                }
            } finally {
                if (started) {
                    try {
                        muxer.stop()
                    } catch (error: Exception) {
                        Log.w(TAG, "MediaMuxer.stop falló ($error)")
                    }
                }
                muxer.release()
            }
            if (!target.exists() || target.length() <= 0L) {
                target.delete()
                throw IllegalStateException(
                    "El audio no se pudo copiar (códec no compatible con M4A).",
                )
            }
            return mapOf("path" to target.absolutePath, "name" to target.name)
        } finally {
            extractor.release()
        }
    }

    /** Nombre seguro para el sistema de archivos, sin la extensión. */
    private fun safeBaseName(name: String): String {
        val base = name.substringBeforeLast('.', name)
        val cleaned = base
            .map { ch -> if (ch.code < 0x20 || ch in "\\/:*?\"<>|") '_' else ch }
            .joinToString("")
            .trim()
            .take(120)
            .trimEnd('.', ' ')
        return cleaned.ifBlank { "audio" }
    }

    /** Abre la pantalla de «acceso a todos los archivos» de esta app. */
    private fun openAllFilesSettings(context: Context): Boolean {
        val specific = Intent(
            Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
            Uri.parse("package:${context.packageName}")
        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        return try {
            context.startActivity(specific)
            true
        } catch (error: Exception) {
            Log.w(TAG, "Sin ajustes por app ($error); se prueba la lista general")
            val general = Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            try {
                context.startActivity(general)
                true
            } catch (inner: Exception) {
                Log.e(TAG, "No se pudo abrir los ajustes de almacenamiento: $inner")
                false
            }
        }
    }
}
