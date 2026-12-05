import 'dart:io';

import 'package:flutter/services.dart';

/// Un vídeo del teléfono del que se puede sacar la pista de audio.
///
/// El sistema entrega una ruta (`path`) para los archivos a los que la app
/// tiene acceso directo y siempre un `uri` de MediaStore, que sirve como
/// respaldo cuando `path` llega vacío (Android 10+ puede ocultarlo).
class VideoFile {
  const VideoFile({
    required this.path,
    required this.uri,
    required this.name,
    this.durationMs = 0,
    this.sizeBytes = 0,
    this.mime = '',
    this.extracted = false,
  });

  factory VideoFile.fromMap(Map<Object?, Object?> map) => VideoFile(
    path: (map['path'] as String?) ?? '',
    uri: (map['uri'] as String?) ?? '',
    name: (map['name'] as String?) ?? '',
    durationMs: (map['durationMs'] as num?)?.toInt() ?? 0,
    sizeBytes: (map['size'] as num?)?.toInt() ?? 0,
    mime: (map['mime'] as String?) ?? '',
    extracted: map['extracted'] == true,
  );

  final String path;
  final String uri;
  final String name;
  final int durationMs;
  final int sizeBytes;
  final String mime;

  /// `true` si ya existe un `.m4a` con ese nombre en la carpeta de destino.
  final bool extracted;

  /// Ruta o `content://` que se pasa al extractor.
  String get source => path.isNotEmpty ? path : uri;

  /// Carpeta del vídeo, para enseñar de dónde sale.
  String get folder {
    final value = path.isNotEmpty ? path : uri;
    final cut = value.lastIndexOf(RegExp(r'[/\\]'));
    return cut <= 0 ? value : value.substring(0, cut);
  }

  @override
  bool operator ==(Object other) =>
      other is VideoFile && other.source == source && other.name == name;

  @override
  int get hashCode => Object.hash(source, name);
}

/// Resultado de extraer el audio de un vídeo.
class VideoExtractionResult {
  const VideoExtractionResult({this.path, this.error});

  final String? path;
  final String? error;

  bool get ok => error == null && path != null && path!.isNotEmpty;
}

/// Puente con el canal nativo `cyberhex/storage` para listar vídeos y copiar su
/// pista de audio a un `.m4a` sin recodificar.
///
/// Solo existe en Android; en escritorio [isSupported] es `false` y la interfaz
/// lo dice en vez de fallar.
class VideoExtractor {
  const VideoExtractor();

  static const MethodChannel _channel = MethodChannel('cyberhex/storage');

  bool get isSupported => Platform.isAndroid;

  /// Vídeos indexados por el sistema, los más recientes primero.
  Future<List<VideoFile>> list({required String outputDir}) async {
    if (!isSupported) return const <VideoFile>[];
    try {
      final raw = await _channel.invokeMethod<List<Object?>>('listVideos', <
        String,
        Object?
      >{'outputDir': outputDir});
      if (raw == null) return const <VideoFile>[];
      return <VideoFile>[
        for (final item in raw)
          if (item is Map) VideoFile.fromMap(item),
      ];
    } on MissingPluginException {
      return const <VideoFile>[];
    } on PlatformException {
      return const <VideoFile>[];
    }
  }

  /// Copia el audio de [video] a [outputDir]. Devuelve la ruta del `.m4a` o el
  /// motivo del fallo.
  Future<VideoExtractionResult> extract({
    required VideoFile video,
    required String outputDir,
  }) async {
    if (!isSupported) {
      return const VideoExtractionResult(
        error: 'La extracción de audio solo está disponible en Android.',
      );
    }
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'extractAudio',
        <String, Object?>{
          'source': video.source,
          'name': video.name,
          'outputDir': outputDir,
        },
      );
      final path = (raw?['path'] as String?) ?? '';
      if (path.isEmpty) {
        return const VideoExtractionResult(
          error: 'No se pudo extraer el audio.',
        );
      }
      return VideoExtractionResult(path: path);
    } on MissingPluginException {
      return const VideoExtractionResult(
        error: 'La extracción de audio solo está disponible en Android.',
      );
    } on PlatformException catch (error) {
      return VideoExtractionResult(
        error: error.message ?? 'No se pudo extraer el audio.',
      );
    }
  }
}
