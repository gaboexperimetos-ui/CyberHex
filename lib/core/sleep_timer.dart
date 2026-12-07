import 'dart:async';

import 'package:flutter/foundation.dart';

import 'player_controller.dart';

/// Temporizador para dormir con desvanecido de volumen.
///
/// Dos modos:
///  * **Duración**: pausa cuando vence el tiempo (5, 10, 30… minutos).
///  * **Fin de la pista**: pausa al terminar la que suena.
///
/// El temporizador vive fuera de la pantalla del reproductor (lo posee el
/// armazón), así que cerrar el reproductor o el panel no lo cancela. En los
/// últimos [fadeWindow] segundos baja el volumen de forma progresiva y, al
/// pausar, lo devuelve a su valor original; cancelar también lo restaura.
class SleepTimer extends ChangeNotifier {
  SleepTimer(
    this._player, {
    this.autoTick = true,
    DateTime Function()? clock,
    this._tickInterval = const Duration(milliseconds: 500),
  }) : _clock = clock ?? DateTime.now;

  // El ticker se crea al armar el temporizador (no antes): así no hay un
  // `Timer.periodic` girando toda la sesión.

  /// Segundos de desvanecido antes de pausar.
  static const Duration fadeWindow = Duration(seconds: 8);

  final PlayerController _player;
  final bool autoTick;
  final DateTime Function() _clock;
  final Duration _tickInterval;

  Timer? _ticker;
  DateTime? _endsAt;
  bool _endOfTrack = false;
  bool _fade = true;
  bool _fired = false;
  bool _disposed = false;
  bool _fading = false;
  double? _fadeBase;
  String _armedTitle = '';

  /// ¿Hay un temporizador armado?
  bool get active => !_disposed && (_endsAt != null || _endOfTrack);

  /// ¿Está armado para el final de la pista?
  bool get endOfTrack => _endOfTrack;

  /// ¿Se desvanece el volumen al final?
  bool get fadeOut => _fade;

  /// Tiempo restante en modo duración, o `null` en modo pista.
  Duration? get remaining {
    final endsAt = _endsAt;
    if (endsAt == null) return null;
    final left = endsAt.difference(_clock());
    return left.isNegative ? Duration.zero : left;
  }

  /// Tiempo restante en modo pista (si se conoce la duración).
  Duration? get trackRemaining {
    if (!_endOfTrack) return null;
    final total = _player.snapshot.duration;
    if (total <= 0) return null;
    final left = total - _player.position.value;
    return left <= 0 ? Duration.zero : Duration(seconds: left.ceil());
  }

  /// Arma el temporizador para [duration] desde ahora.
  void startDuration(Duration duration, {bool fadeOut = true}) {
    if (_disposed || duration <= Duration.zero) return;
    _resetFade();
    _endsAt = _clock().add(duration);
    _endOfTrack = false;
    _fade = fadeOut;
    _fired = false;
    _armedTitle = '';
    _startTicker();
    notifyListeners();
  }

  /// Arma el temporizador para que pare al terminar la pista actual.
  void startEndOfTrack({bool fadeOut = true}) {
    if (_disposed) return;
    _resetFade();
    _endsAt = null;
    _endOfTrack = true;
    _fade = fadeOut;
    _fired = false;
    _armedTitle = _player.snapshot.title;
    _startTicker();
    notifyListeners();
  }

  /// Cancela el temporizador y devuelve el volumen a su sitio.
  void cancel() {
    if (_disposed) return;
    _clear(restoreVolume: true);
    notifyListeners();
  }

  /// Activa o desactiva el desvanecido para el próximo arranque.
  void setFadeOut(bool value) {
    if (_disposed || _fade == value) return;
    _fade = value;
    if (!value) _restoreVolume();
    notifyListeners();
  }

  /// Un paso del temporizador. Público para pruebas con `autoTick: false`.
  void tick() {
    if (_disposed || !active || _fired) return;
    if (_endOfTrack) {
      final total = _player.snapshot.duration;
      final position = _player.position.value;
      final title = _player.snapshot.title;
      final changedTrack =
          _armedTitle.isNotEmpty && title.isNotEmpty && title != _armedTitle;
      final atEnd = total > 0 && position >= total - 0.4;
      if (changedTrack || atEnd) {
        _fire();
        return;
      }
      _applyFade(total > 0 ? total - position : null);
    } else {
      final left = _endsAt!.difference(_clock());
      if (left <= Duration.zero) {
        _fire();
        return;
      }
      _applyFade(left.inMilliseconds / 1000);
    }
    notifyListeners();
  }

  void _applyFade(double? secondsLeft) {
    if (!_fade || secondsLeft == null || secondsLeft > fadeWindow.inSeconds) {
      _restoreVolume();
      return;
    }
    final factor = (secondsLeft / fadeWindow.inSeconds).clamp(0.0, 1.0);
    _fadeBase ??= _player.snapshot.volume;
    _fading = true;
    _player.setVolume((_fadeBase! * factor).clamp(0.0, 1.0));
  }

  void _fire() {
    if (_fired) return;
    _fired = true;
    _player.pause();
    _clear(restoreVolume: true);
    notifyListeners();
  }

  void _clear({required bool restoreVolume}) {
    if (restoreVolume) _restoreVolume();
    _endsAt = null;
    _endOfTrack = false;
    _fired = false;
    _armedTitle = '';
    _ticker?.cancel();
    _ticker = null;
  }

  void _resetFade() {
    if (_fading) _restoreVolume();
    _fadeBase = null;
    _fading = false;
  }

  void _restoreVolume() {
    final base = _fadeBase;
    if (_fading && base != null) _player.setVolume(base);
    _fadeBase = null;
    _fading = false;
  }

  void _startTicker() {
    if (!autoTick || _ticker != null) return;
    _ticker = Timer.periodic(_tickInterval, (_) => tick());
  }

  @override
  void dispose() {
    _disposed = true;
    _restoreVolume();
    _ticker?.cancel();
    _ticker = null;
    super.dispose();
  }
}
