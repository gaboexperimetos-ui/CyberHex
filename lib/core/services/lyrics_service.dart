import 'dart:convert';

import 'package:http/http.dart' as http;

/// Letra sincronizada de una pista (LRC).
class LrcLine {
  const LrcLine(this.seconds, this.text);

  final double seconds;
  final String text;
}

class LyricsResult {
  const LyricsResult({
    required this.plain,
    required this.lrc,
    this.rawLrc = '',
  });

  /// Letra completa en texto plano.
  final String plain;

  /// Líneas sincronizadas (vacío si la fuente no trajo tiempos).
  final List<LrcLine> lrc;

  /// Texto LRC original (con marcas y metadatos), si la fuente lo trajo.
  final String rawLrc;

  bool get hasLrc => lrc.isNotEmpty;
}

/// Busca la letra de una pista. Primero en Lrclib (letras reales sincronizadas)
/// y, si no hay, con un respaldo de IA opcional (por ejemplo un modelo local
/// que devuelva texto). Nunca inventa una letra "real": la IA solo se usa como
/// respaldo cuando la API no encuentra nada y el usuario lo tiene activado.
class LyricsService {
  LyricsService({this.aiEndpoint, this.aiApiKey});

  /// Endpoint OpenAI-compatible de respaldo. Por defecto, el router local de
  /// llama.cpp (`http://127.0.0.1:8004/v1/chat/completions`), sin depender de
  /// APIs externas de pago.
  static const String localEndpoint =
      'http://127.0.0.1:8004/v1/chat/completions';

  /// Modelo local que se pide al router.
  static const String localModel = 'bonsai-9b';

  /// Endpoint opcional de IA de respaldo (OpenAI-compatible). Si es null, no se
  /// usa IA y solo se consulta Lrclib.
  final String? aiEndpoint;

  /// Clave opcional para el endpoint de IA.
  final String? aiApiKey;

  static const _lrclib = 'https://lrclib.net/api';

  /// LRCLIB pide identificar al cliente (`User-Agent`) para tener límites de
  /// peticiones razonables; sin él trata la app como cliente genérico.
  static const Map<String, String> _headers = <String, String>{
    'User-Agent':
        'CyberHex/1.2.20 (+https://github.com/gaboexperimetos-ui/CyberHex)',
  };

  /// Devuelve la letra de `artist - title`. `album` y `durationSeconds` ayudan
  /// a la búsqueda. `useAiFallback` activa el respaldo de IA.
  Future<LyricsResult?> fetch({
    required String title,
    required String artist,
    String album = '',
    double durationSeconds = 0,
    bool useAiFallback = false,
  }) async {
    if (title.trim().isEmpty) return null;

    final byLr = await _fromLrclib(
      title: title,
      artist: artist,
      album: album,
      durationSeconds: durationSeconds,
    );
    if (byLr != null && byLr.plain.trim().isNotEmpty) return byLr;

    if (useAiFallback && aiEndpoint != null && aiEndpoint!.isNotEmpty) {
      final byAi = await _fromAi(title: title, artist: artist);
      if (byAi != null && byAi.plain.trim().isNotEmpty) return byAi;
    }
    return byLr;
  }

  Future<LyricsResult?> _fromLrclib({
    required String title,
    required String artist,
    required String album,
    required double durationSeconds,
  }) async {
    try {
      // Se prueban varias consultas: primero con duración (más precisa), luego
      // sin ella y, por último, solo el título. La duración exacta de LRCLIB a
      // veces no coincide (remaster, intro distinta) y antes dejaba sin letra
      // una canción que sí estaba.
      final base = <String, String>{'track_name': title};
      if (artist.trim().isNotEmpty) base['artist_name'] = artist.trim();
      if (album.isNotEmpty) base['album_name'] = album;
      final attempts = <Map<String, String>>[
        if (durationSeconds > 0)
          <String, String>{
            ...base,
            'duration': durationSeconds.toStringAsFixed(0),
          },
        base,
        if (artist.trim().isNotEmpty || album.isNotEmpty)
          <String, String>{'track_name': title},
      ];

      for (final q in attempts) {
        final searchUri = Uri.parse('$_lrclib/search')
            .replace(queryParameters: q);
        final res = await http
            .get(searchUri, headers: _headers)
            .timeout(const Duration(seconds: 8));
        if (res.statusCode != 200 || res.body.isEmpty) continue;
        final decoded = jsonDecode(res.body);
        if (decoded is! List) continue;
        final best = _bestLyrics(decoded, title: title, artist: artist);
        if (best != null) return best;
      }

      // 2) Fallback: get directo solo si conocemos artista y título exactos.
      if (artist.trim().isEmpty) {
        return null;
      }
      final getUri = Uri.parse('$_lrclib/get').replace(
        queryParameters: {'artist_name': artist.trim(), 'track_name': title},
      );
      final res2 = await http
          .get(getUri, headers: _headers)
          .timeout(const Duration(seconds: 8));
      if (res2.statusCode == 200) {
        final map = jsonDecode(res2.body) as Map<String, dynamic>;
        final plain = (map['plainLyrics'] ?? '') as String;
        final synced = (map['syncedLyrics'] ?? '') as String;
        final raw = _bestRaw(
          synced: synced,
          lyricsfile: (map['lyricsfile'] ?? '') as String,
          hasWordSync: map['hasWordSync'] == true,
        );
        if (plain.trim().isNotEmpty || raw.trim().isNotEmpty) {
          return LyricsResult(
            plain: plain.trim().isNotEmpty ? plain : _plainFromLrc(raw),
            lrc: parseLrc(raw),
            rawLrc: raw,
          );
        }
      }
    } catch (_) {
      // Sin red o error: se ignora y se prueba el respaldo.
    }
    return null;
  }

  /// De todos los resultados, el que mejor coincide con título y artista.
  ///
  /// Antes se devolvía el primero con letra, que a veces era una versión de
  /// otro intérprete. Se puntúa por parecido y se conserva el primero como
  /// desempate, así nunca se pierde una letra que antes aparecía.
  static LyricsResult? _bestLyrics(
    List list, {
    required String title,
    required String artist,
  }) {
    LyricsResult? best;
    var bestScore = -1.0;
    for (final item in list) {
      if (item is! Map) continue;
      final plain = (item['plainLyrics'] ?? '') as String;
      final synced = (item['syncedLyrics'] ?? '') as String;
      final raw = _bestRaw(
        synced: synced,
        lyricsfile: (item['lyricsfile'] ?? '') as String,
        hasWordSync: item['hasWordSync'] == true,
      );
      if (plain.trim().isEmpty && raw.trim().isEmpty) continue;
      final score = _lyricsScore(
        title: title,
        artist: artist,
        candidateTitle: (item['trackName'] ?? '') as String,
        candidateArtist: (item['artistName'] ?? '') as String,
      );
      if (score > bestScore) {
        bestScore = score;
        best = LyricsResult(
          plain: plain.trim().isNotEmpty ? plain : _plainFromLrc(raw),
          lrc: parseLrc(raw),
          rawLrc: raw,
        );
      }
    }
    return best;
  }

  static double _lyricsScore({
    required String title,
    required String artist,
    required String candidateTitle,
    required String candidateArtist,
  }) {
    final titleScore = _similarity(title, candidateTitle);
    if (artist.trim().isEmpty) return titleScore;
    return titleScore * 0.7 + _similarity(artist, candidateArtist) * 0.3;
  }

  static double _similarity(String a, String b) {
    final left = _normalize(a);
    final right = _normalize(b);
    if (left.isEmpty || right.isEmpty) return 0;
    if (left == right) return 1;
    if (left.contains(right) || right.contains(left)) return 0.85;
    final leftTokens = left.split(' ').toSet();
    final rightTokens = right.split(' ').toSet();
    final common = leftTokens.intersection(rightTokens).length;
    if (common == 0) return 0;
    return common /
        (leftTokens.length > rightTokens.length
            ? leftTokens.length
            : rightTokens.length);
  }

  static String _normalize(String value) {
    var text = value.toLowerCase();
    text = text.replaceAll(RegExp(r'\([^)]*\)'), ' ');
    text = text.replaceAll(RegExp(r'\[[^\]]*\]'), ' ');
    text = text.replaceAll(RegExp(r'[^a-z0-9áéíóúüñ]+'), ' ');
    return text.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  Future<LyricsResult?> _fromAi({
    required String title,
    required String artist,
  }) async {
    try {
      final res = await http
          .post(
            Uri.parse(aiEndpoint!),
            headers: {
              'Content-Type': 'application/json',
              if (aiApiKey != null && aiApiKey!.isNotEmpty)
                'Authorization': 'Bearer $aiApiKey',
            },
            body: jsonEncode({
              'model': 'gpt-4o-mini',
              'messages': [
                {
                  'role': 'system',
                  'content':
                      'Devuelve SOLO la letra de la cancion indicada, sin '
                      'comentarios ni formato. Si no la conoces, responde "CANCEL".',
                },
                {'role': 'user', 'content': 'Letra de "$title" de "$artist".'},
              ],
            }),
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final map = jsonDecode(res.body) as Map<String, dynamic>;
        final choices = map['choices'] as List?;
        if (choices != null && choices.isNotEmpty) {
          final content = (choices.first['message']['content'] ?? '') as String;
          if (content.trim().isNotEmpty && content.trim() != 'CANCEL') {
            return LyricsResult(plain: content.trim(), lrc: const []);
          }
        }
      }
    } catch (_) {
      // IA no disponible.
    }
    return null;
  }

  /// Elige el mejor texto sincronizado disponible.
  ///
  /// Cuando LRCLIB marca la pista como `hasWordSync`, su [lyricsfile] (YAML)
  /// trae la temporización de cada palabra; se convierte a LRC mejorado
  /// (`<mm:ss.xx>palabra`) para que el reproductor pinte karaoke. Si no hay
  /// tiempos por palabra se conserva el `syncedLyrics` de siempre, que puede
  /// incluir traducciones bilingües que el YAML no lleva.
  static String _bestRaw({
    required String synced,
    required String lyricsfile,
    required bool hasWordSync,
  }) {
    if (hasWordSync && lyricsfile.trim().isNotEmpty) {
      final converted = lyricsfileToLrc(lyricsfile);
      if (converted.trim().isNotEmpty) return converted;
    }
    return synced;
  }

  /// Texto plano a partir de un LRC, para cuando la fuente no trae
  /// `plainLyrics` pero sí tiempos.
  static String _plainFromLrc(String lrc) =>
      parseLrc(lrc).map((line) => line.text).join('\n');

  /// Convierte el YAML `lyricsfile` de LRCLIB en LRC.
  ///
  /// El formato real (verificado contra `GET /api/get/{id}`) es:
  ///
  /// ```yaml
  /// lines:
  /// - text: Now he's thinkin' 'bout me every night, oh
  ///   start_ms: 8800
  ///   end_ms: 11778
  ///   words:
  ///   - text: 'Now '
  ///     start_ms: 8800
  /// ```
  ///
  /// Si la línea trae `words` con tiempo, se emite LRC mejorado con una marca
  /// por palabra; si no, una marca por línea. No es un parser YAML general: solo
  /// entiende esta forma, que es estable y la única que publica LRCLIB.
  static String lyricsfileToLrc(String yaml) {
    if (yaml.trim().isEmpty) return '';
    final lines = <_LfLine>[];
    _LfLine? current;
    _LfWord? word;
    int? lineIndent;
    var inLines = false;
    var inWords = false;

    for (final raw in yaml.split('\n')) {
      if (raw.trim().isEmpty) continue;
      final body = raw.trimLeft();
      final indent = raw.length - body.length;

      if (!inLines) {
        if (body == 'lines:') inLines = true;
        continue;
      }

      if (body.startsWith('- ')) {
        final rest = body.substring(2);
        lineIndent ??= indent;
        if (indent == lineIndent) {
          // Nueva línea de la letra.
          current = _LfLine();
          lines.add(current);
          word = null;
          inWords = false;
          _assignField(current, null, rest, toWord: false);
        } else if (current != null) {
          // Nueva palabra de la línea actual.
          word = _LfWord();
          current.words.add(word);
          _assignField(current, word, rest, toWord: true);
        }
        continue;
      }

      final colon = body.indexOf(':');
      if (colon <= 0 || current == null) continue;
      final key = body.substring(0, colon).trim();
      final value = body.substring(colon + 1);
      if (key == 'words') {
        inWords = true;
        word = null;
        continue;
      }
      final toWord = inWords && word != null && indent >= (lineIndent ?? 0) + 4;
      _assignField(current, word, '$key:$value', toWord: toWord);
    }

    final out = StringBuffer();
    for (final line in lines) {
      final start = line.startMs;
      if (start == null) continue;
      final tag = '[${_stamp(start / 1000)}]';
      final timed = line.words.where((w) => w.startMs != null).toList();
      if (line.words.isNotEmpty && timed.length == line.words.length) {
        out.write(tag);
        for (final w in timed) {
          out.write('<${_stamp(w.startMs! / 1000)}>${w.text}');
        }
        out.writeln();
      } else {
        out.writeln('$tag${line.text}');
      }
    }
    return out.toString();
  }

  static void _assignField(
    _LfLine line,
    _LfWord? word,
    String body, {
    required bool toWord,
  }) {
    final colon = body.indexOf(':');
    if (colon <= 0) return;
    final key = body.substring(0, colon).trim();
    final value = _yamlScalar(body.substring(colon + 1));
    if (toWord && word != null) {
      switch (key) {
        case 'text':
          word.text = value;
        case 'start_ms':
          word.startMs = int.tryParse(value);
      }
      return;
    }
    switch (key) {
      case 'text':
        line.text = value;
      case 'start_ms':
        line.startMs = int.tryParse(value);
      case 'end_ms':
        line.endMs = int.tryParse(value);
    }
  }

  /// Descomilla un escalar YAML de una sola línea (`'he''s '` → `he's `).
  static String _yamlScalar(String raw) {
    final value = raw.trim();
    if (value.length >= 2 && value.startsWith("'") && value.endsWith("'")) {
      return value.substring(1, value.length - 1).replaceAll("''", "'");
    }
    if (value.length >= 2 && value.startsWith('"') && value.endsWith('"')) {
      return value.substring(1, value.length - 1).replaceAll(r'\"', '"');
    }
    return value;
  }

  /// Marca `mm:ss.cc` igual que el `.lrc` que escribe el estudio de letras.
  static String _stamp(double seconds) {
    final total = (seconds * 100).round();
    final cents = total % 100;
    final whole = total ~/ 100;
    final minutes = whole ~/ 60;
    final secs = whole % 60;
    return '${minutes.toString().padLeft(2, '0')}:'
        '${secs.toString().padLeft(2, '0')}.'
        '${cents.toString().padLeft(2, '0')}';
  }

  /// Parsea un texto LRC (`[mm:ss.xx] texto`) a líneas de tiempo.
  static List<LrcLine> parseLrc(String text) {
    if (text.trim().isEmpty) return const [];
    final out = <LrcLine>[];
    final re = RegExp(r'\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]');
    for (final raw in text.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      final matches = re.allMatches(line).toList();
      if (matches.isEmpty) continue;
      for (final m in matches) {
        final min = int.parse(m.group(1)!);
        final sec = int.parse(m.group(2)!);
        final fracStr = m.group(3);
        final frac = fracStr == null
            ? 0.0
            : double.parse('0.${fracStr.padRight(3, '0')}');
        final seconds = min * 60.0 + sec + frac;
        final textAfter = line
            .substring(m.end)
            .replaceAll(RegExp(r'<[^>]+>'), '')
            .trim();
        out.add(LrcLine(seconds, textAfter));
      }
    }
    out.sort((a, b) => a.seconds.compareTo(b.seconds));
    return out;
  }
}

/// Línea cruda del `lyricsfile` YAML de LRCLIB.
class _LfLine {
  String text = '';
  int? startMs;
  int? endMs;
  final List<_LfWord> words = <_LfWord>[];
}

/// Palabra con su tiempo dentro de una línea del `lyricsfile`.
class _LfWord {
  String text = '';
  int? startMs;
}
