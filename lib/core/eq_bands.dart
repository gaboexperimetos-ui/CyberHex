/// Agrupación de las 36 bandas del núcleo en el número de bandas que el
/// usuario elige ver en el ecualizador.
///
/// El motor siempre trabaja con 36 bandas fijas (`ch_engine_eq_band_freq`). Esta
/// capa solo decide cuántos controles se muestran y qué bandas del núcleo
/// controla cada uno, para que se pueda usar un EQ de 5, 10, 16, 31 o 36 bandas
/// sin tocar el núcleo ni perder la curva de los presets.
library;

import 'dart:math' as math;

/// Recuentos de bandas que ofrece la interfaz.
class EqBandCounts {
  const EqBandCounts._();

  static const List<int> options = <int>[5, 10, 16, 31, 36];

  /// Por defecto 10: con 36 el dedo no acierta y la curva se ve plana.
  static const int defaultCount = 10;

  static bool isValid(int count) => options.contains(count);
}

/// Centros estándar (Hz) para cada recuento. Con 36 se usan las frecuencias
/// reales del núcleo, así que solo hacen falta las de los demás recuentos.
const Map<int, List<double>> _standardCenters = <int, List<double>>{
  5: <double>[60, 230, 910, 3600, 14000],
  10: <double>[31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000],
  16: <double>[
    25,
    40,
    63,
    100,
    160,
    250,
    400,
    630,
    1000,
    1600,
    2500,
    4000,
    6300,
    10000,
    16000,
    20000,
  ],
  31: <double>[
    20,
    25,
    31.5,
    40,
    50,
    63,
    80,
    100,
    125,
    160,
    200,
    250,
    315,
    400,
    500,
    630,
    800,
    1000,
    1250,
    1600,
    2000,
    2500,
    3150,
    4000,
    5000,
    6300,
    8000,
    10000,
    12500,
    16000,
    20000,
  ],
  36: <double>[
    20.0,
    24.4,
    29.7,
    36.2,
    44.0,
    53.7,
    65.4,
    79.6,
    97.0,
    118.2,
    143.9,
    175.3,
    213.6,
    260.2,
    317.0,
    386.1,
    470.4,
    573.0,
    698.1,
    850.4,
    1035.9,
    1261.9,
    1537.2,
    1872.7,
    2281.2,
    2779.0,
    3385.3,
    4124.0,
    5023.8,
    6119.9,
    7455.2,
    9081.8,
    11063.4,
    13477.3,
    16417.8,
    20000.0,
  ],
};

/// Reparto de las bandas del núcleo en las bandas visibles.
class EqBandLayout {
  const EqBandLayout({
    required this.centersHz,
    required this.engineIndices,
    required this.primaryIndex,
  });

  /// Frecuencia central de cada banda visible.
  final List<double> centersHz;

  /// Índices del núcleo que controla cada banda visible.
  final List<List<int>> engineIndices;

  /// Banda del núcleo cuyo valor se muestra en cada banda visible (la más
  /// cercana al centro).
  final List<int> primaryIndex;

  int get count => centersHz.length;
}

/// Construye el reparto para [count] bandas visibles sobre las frecuencias
/// reales [engineFreqs] que reporta el núcleo.
EqBandLayout buildEqLayout(int count, List<double> engineFreqs) {
  if (engineFreqs.isEmpty) {
    return const EqBandLayout(
      centersHz: <double>[],
      engineIndices: <List<int>>[],
      primaryIndex: <int>[],
    );
  }
  final safeCount = EqBandCounts.isValid(count)
      ? count
      : EqBandCounts.defaultCount;
  final centers = safeCount == engineFreqs.length
      ? engineFreqs
      : (_standardCenters[safeCount] ??
            _standardCenters[EqBandCounts.defaultCount]!);

  final groups = List<List<int>>.generate(safeCount, (_) => <int>[]);
  for (var j = 0; j < engineFreqs.length; j++) {
    final k = _nearest(centers, engineFreqs[j]);
    groups[k].add(j);
  }

  final primary = List<int>.filled(safeCount, 0);
  for (var k = 0; k < safeCount; k++) {
    if (groups[k].isEmpty) {
      groups[k].add(_nearest(engineFreqs, centers[k]));
    }
    var best = groups[k].first;
    var bestDistance = double.infinity;
    for (final j in groups[k]) {
      final distance = (math.log(engineFreqs[j]) - math.log(centers[k])).abs();
      if (distance < bestDistance) {
        bestDistance = distance;
        best = j;
      }
    }
    primary[k] = best;
  }

  return EqBandLayout(
    centersHz: List<double>.unmodifiable(centers),
    engineIndices: List<List<int>>.unmodifiable(<List<int>>[
      for (final group in groups) List<int>.unmodifiable(group),
    ]),
    primaryIndex: List<int>.unmodifiable(primary),
  );
}

/// Índice de la frecuencia de [freqs] más cercana a [hz] en escala logarítmica.
int _nearest(List<double> freqs, double hz) {
  final target = math.log(hz <= 0 ? 20 : hz);
  var best = 0;
  var bestDistance = double.infinity;
  for (var i = 0; i < freqs.length; i++) {
    final value = freqs[i] <= 0 ? 20.0 : freqs[i];
    final distance = (math.log(value) - target).abs();
    if (distance < bestDistance) {
      bestDistance = distance;
      best = i;
    }
  }
  return best;
}
