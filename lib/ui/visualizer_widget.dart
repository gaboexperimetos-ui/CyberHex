import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/player_api.dart';
import '../core/player_controller.dart';
import '../theme.dart';

/// Estilo del analizador de espectro.
enum VisualizerStyle {
  /// Barras verticales clásicas.
  bars,

  /// Hexágonos apilados: la columna más alta se convierte en panal.
  hexagon,

  /// Onda simétrica que respira con el nivel de cada banda.
  wave,

  /// Anillos concéntricos que se encienden con el espectro.
  rings,

  /// Matriz de puntos que sube como una ecualización de LEDs.
  dots;

  String get label => switch (this) {
    VisualizerStyle.bars => 'Barras',
    VisualizerStyle.hexagon => 'Hexágonos',
    VisualizerStyle.wave => 'Onda',
    VisualizerStyle.rings => 'Anillos',
    VisualizerStyle.dots => 'Puntos',
  };

  VisualizerStyle get next => values[(index + 1) % values.length];
}

/// Vúmetro (RMS y pico por canal) + espectro, leyendo del motor.
///
/// Sondea a ~30 Hz con un temporizador propio: no toca el snapshot ni provoca
/// repintados de la pantalla entera, y `levels()`/`spectrum()` no bloquean (lo
/// dice el contrato del núcleo). Con la animación desactivada se queda en un
/// solo fotograma para no gastar batería.
class VisualizerWidget extends StatefulWidget {
  const VisualizerWidget({
    super.key,
    required this.controller,
    this.style = VisualizerStyle.bars,
    this.bands = 28,
    this.height = 168,
    this.showMeters = true,
    this.color,
  });

  final PlayerController controller;
  final VisualizerStyle style;
  final int bands;
  final double height;
  final bool showMeters;
  final Color? color;

  @override
  State<VisualizerWidget> createState() => _VisualizerWidgetState();
}

class _VisualizerWidgetState extends State<VisualizerWidget> {
  static const Duration _interval = Duration(milliseconds: 33);

  Timer? _timer;
  List<double> _spectrum = const <double>[];
  PlayerLevels _levels = PlayerLevels.silent;

  /// Suavizado por banda: sube rápido, baja lento (como un vúmetro de verdad).
  late List<double> _smooth = List<double>.filled(widget.bands, 0);

  @override
  void initState() {
    super.initState();
    _smooth = List<double>.filled(widget.bands, 0);
    _timer = Timer.periodic(_interval, (_) => _poll());
    _poll();
  }

  @override
  void didUpdateWidget(VisualizerWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bands != widget.bands) {
      _smooth = List<double>.filled(widget.bands, 0);
      _spectrum = const <double>[];
      _poll();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }

  void _poll() {
    if (!mounted) return;
    final raw = widget.controller.spectrum(widget.bands);
    final levels = widget.controller.levels();
    var changed = false;
    if (raw.length == widget.bands) {
      for (var i = 0; i < raw.length; i++) {
        final target = raw[i].clamp(0.0, 1.0).toDouble();
        final next = target > _smooth[i]
            ? _smooth[i] + (target - _smooth[i]) * 0.65
            : _smooth[i] * 0.72;
        // Suelo: sin esto las bandas se quedan con un residuo visible y el
        // visualizador parece «siempre encendido».
        final floored = next < 0.015 ? 0.0 : next;
        if ((floored - _smooth[i]).abs() > 0.001) changed = true;
        _smooth[i] = floored;
      }
      if (_spectrum.length != raw.length) changed = true;
      _spectrum = List<double>.of(raw);
    }
    if (levels != _levels) changed = true;
    _levels = levels;
    if (changed) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion && _timer != null) {
      _timer?.cancel();
      _timer = null;
    }
    final palette = paletteOf(context);
    final color = widget.color ?? palette.accent;
    final energy = ((_levels.rmsLeft + _levels.rmsRight) / 2).clamp(0.0, 1.0);
    return Semantics(
      label: 'Visualizador: ${widget.style.label}',
      value: _levels.isSilent ? 'silencio' : _levels.toString(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: widget.height,
            width: double.infinity,
            child: DecoratedBox(
              // La franja respira con el nivel: el halo crece y se enciende al
              // ritmo, con el color de la portada.
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: color.withValues(alpha: 0.08 + energy * 0.34),
                    blurRadius: 6 + energy * 22,
                    spreadRadius: energy * 2,
                  ),
                ],
              ),
              child: CustomPaint(
                painter: _SpectrumPainter(
                  values: _smooth,
                  style: widget.style,
                  color: color,
                  surface: palette.surface,
                  border: palette.border,
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
          if (widget.showMeters) ...[
            const SizedBox(height: 8),
            _MeterRow(levels: _levels, color: color),
          ],
        ],
      ),
    );
  }
}

/// Dos barras horizontales por canal: RMS de fondo, pico encima y la marca de
/// pico retenida un momento (clip = rojo).
class _MeterRow extends StatelessWidget {
  const _MeterRow({required this.levels, required this.color});

  final PlayerLevels levels;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _MeterBar(
          label: 'L',
          rms: levels.rmsLeft,
          peak: levels.peakLeft,
          color: color,
        ),
        const SizedBox(height: 6),
        _MeterBar(
          label: 'R',
          rms: levels.rmsRight,
          peak: levels.peakRight,
          color: color,
        ),
      ],
    );
  }
}

class _MeterBar extends StatelessWidget {
  const _MeterBar({
    required this.label,
    required this.rms,
    required this.peak,
    required this.color,
  });

  final String label;
  final double rms;
  final double peak;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final palette = paletteOf(context);
    final clipped = peak >= 0.999;
    return Row(
      children: [
        SizedBox(
          width: 14,
          child: Text(
            label,
            style: TextStyle(fontSize: 10, color: palette.muted),
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: SizedBox(
              height: 8,
              child: Stack(
                children: [
                  Container(color: palette.surfaceHigh),
                  FractionallySizedBox(
                    widthFactor: rms.clamp(0.0, 1.0).toDouble(),
                    child: Container(color: color.withValues(alpha: 0.55)),
                  ),
                  FractionallySizedBox(
                    widthFactor: peak.clamp(0.0, 1.0).toDouble(),
                    child: Container(
                      color: clipped ? palette.error : color,
                      // El pico se ve como una línea fina: es el nivel real.
                      alignment: Alignment.centerRight,
                      child: const SizedBox(width: 2),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        SizedBox(
          width: 40,
          child: Text(
            clipped ? 'CLIP' : _db(peak),
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 10,
              color: clipped ? palette.error : palette.muted,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }

  static String _db(double value) {
    if (value <= 0) return '-∞';
    final db = 20 * (math.log(value) / math.ln10);
    return '${db.toStringAsFixed(db <= -10 ? 0 : 1)}';
  }
}

class _SpectrumPainter extends CustomPainter {
  const _SpectrumPainter({
    required this.values,
    required this.style,
    required this.color,
    required this.surface,
    required this.border,
  });

  final List<double> values;
  final VisualizerStyle style;
  final Color color;
  final Color surface;
  final Color border;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty || size.isEmpty) return;
    final background = Paint()..color = surface.withValues(alpha: 0.45);
    final rect = Rect.fromLTWH(0, 0, size.width, size.height);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(12)),
      background,
    );

    switch (style) {
      case VisualizerStyle.wave:
        _paintWave(canvas, size);
        return;
      case VisualizerStyle.rings:
        _paintRings(canvas, size);
        return;
      case VisualizerStyle.dots:
        _paintDots(canvas, size);
        return;
      case VisualizerStyle.bars:
      case VisualizerStyle.hexagon:
        break;
    }

    final gap = style == VisualizerStyle.bars ? 2.0 : 4.0;
    final slot = (size.width - gap * (values.length - 1)) / values.length;
    if (slot <= 0) return;

    for (var i = 0; i < values.length; i++) {
      final level = values[i].clamp(0.0, 1.0).toDouble();
      final left = i * (slot + gap);
      // Escala visual: el oído es logarítmico, la barra también.
      final scaled = math.pow(level, 0.75).toDouble();
      final height = math.max(scaled * (size.height - 12), 2.0);
      final paint = Paint()
        ..shader =
            LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: <Color>[color.withValues(alpha: 0.35), color],
            ).createShader(
              Rect.fromLTWH(left, size.height - height - 6, slot, height),
            );

      if (style == VisualizerStyle.bars) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(left, size.height - height - 6, slot, height),
            Radius.circular(math.min(slot / 2, 4)),
          ),
          paint,
        );
      } else {
        _paintHexColumn(canvas, left, slot, height, size.height, paint);
      }
    }
  }

  /// Onda simétrica: la mitad superior y la inferior comparten nivel, así el
  /// dibujo respira con el bombo y los graves.
  void _paintWave(Canvas canvas, Size size) {
    final n = values.length;
    if (n == 0) return;
    final center = size.height / 2;
    final maxAmp = math.max(center - 8, 2.0);
    final step = n == 1 ? 0.0 : size.width / (n - 1);
    double amp(int i) =>
        math.pow(values[i].clamp(0.0, 1.0), 0.75).toDouble() * maxAmp;

    final path = Path()..moveTo(0, center - amp(0));
    for (var i = 1; i < n; i++) {
      path.lineTo(i * step, center - amp(i));
    }
    for (var i = n - 1; i >= 0; i--) {
      path.lineTo(i * step, center + amp(i));
    }
    path.close();

    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[
          color.withValues(alpha: 0.80),
          color.withValues(alpha: 0.25),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(path, paint);

    final line = Paint()
      ..color = color.withValues(alpha: 0.55)
      ..strokeWidth = 1.2;
    canvas.drawLine(Offset(0, center), Offset(size.width, center), line);
  }

  /// Anillos concéntricos: cada banda enciende un radio distinto.
  void _paintRings(Canvas canvas, Size size) {
    final n = values.length;
    if (n == 0) return;
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = math.min(size.width, size.height) / 2 - 6;
    if (maxR <= 2) return;
    for (var i = 0; i < n; i++) {
      final level = math.pow(values[i].clamp(0.0, 1.0), 0.75).toDouble();
      final radius = maxR * (i + 1) / n;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2 + level * 3.8
        ..color = color.withValues(alpha: 0.10 + level * 0.85);
      canvas.drawCircle(center, radius, paint);
    }
    final core = Paint()..color = color.withValues(alpha: 0.9);
    canvas.drawCircle(center, 2.4, core);
  }

  /// Matriz de puntos tipo ecualizador de LEDs.
  void _paintDots(Canvas canvas, Size size) {
    final n = values.length;
    if (n == 0) return;
    const rows = 6;
    final cellW = (size.width - 12) / n;
    final cellH = (size.height - 12) / rows;
    final radius = math.min(cellW, cellH) * 0.30;
    if (radius <= 0.4) return;
    for (var i = 0; i < n; i++) {
      final level = math.pow(values[i].clamp(0.0, 1.0), 0.75).toDouble();
      final lit = (level * rows).ceil();
      for (var row = 0; row < rows; row++) {
        final center = Offset(
          6 + cellW * (i + 0.5),
          size.height - 6 - cellH * (row + 0.5),
        );
        final on = row < lit;
        final paint = Paint()
          ..color = on
              ? color.withValues(alpha: 0.35 + 0.65 * level)
              : border.withValues(alpha: 0.22);
        canvas.drawCircle(center, radius, paint);
      }
    }
  }

  /// Columna de hexágonos: cada celda ocupa 1/8 de la altura.
  void _paintHexColumn(
    Canvas canvas,
    double left,
    double width,
    double height,
    double totalHeight,
    Paint paint,
  ) {
    const cells = 8;
    final cellHeight = (totalHeight - 12) / cells;
    final lit = (height / (totalHeight - 12) * cells).ceil();
    final radius = math.min(width, cellHeight) / 2 - 1;
    if (radius <= 0.5) return;
    for (var c = 0; c < cells; c++) {
      final centerY = totalHeight - 6 - cellHeight * (c + 0.5);
      final center = Offset(left + width / 2, centerY);
      final cellPaint = c < lit
          ? paint
          : (Paint()..color = border.withValues(alpha: 0.35));
      canvas.drawPath(_hexagon(center, radius), cellPaint);
    }
  }

  static Path _hexagon(Offset center, double radius) {
    final path = Path();
    for (var i = 0; i < 6; i++) {
      final angle = math.pi / 3 * i - math.pi / 2;
      final point = Offset(
        center.dx + radius * math.cos(angle),
        center.dy + radius * math.sin(angle),
      );
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    return path..close();
  }

  @override
  bool shouldRepaint(_SpectrumPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.surface != surface ||
      oldDelegate.border != border ||
      oldDelegate.style != style ||
      oldDelegate.values.length != values.length ||
      _changed(oldDelegate.values, values);

  static bool _changed(List<double> a, List<double> b) {
    if (a.length != b.length) return true;
    for (var i = 0; i < a.length; i++) {
      if ((a[i] - b[i]).abs() > 0.002) return true;
    }
    return false;
  }
}
