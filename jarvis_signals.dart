import 'package:flutter/foundation.dart';

/// What the assistant is doing right now. Drives the reactor and status chips.
enum JarvisPhase { idle, listening, thinking, speaking, alert }

/// Who produced a console line.
enum LogSource { system, user, jarvis, warning }

@immutable
class ConsoleLine {
  const ConsoleLine(this.time, this.source, this.text);

  final DateTime time;
  final LogSource source;
  final String text;
}

/// Shared live state between services (mic, voice, brain) and the HUD.
///
/// [micLevel] and [micDb] change many times per second, so they are plain
/// fields that the reactor reads every frame instead of notifying listeners.
/// Phase changes, status text and console lines do notify.
class JarvisSignals extends ChangeNotifier {
  static const int _maxLines = 80;

  JarvisPhase _phase = JarvisPhase.idle;
  String? _statusLine;
  final List<ConsoleLine> _lines = <ConsoleLine>[];

  /// Normalised microphone drive, 0.0 (silent) to 1.0 (loud).
  double micLevel = 0.0;

  /// Last microphone reading in decibels (approximate for speech-engine levels).
  double micDb = 0.0;

  JarvisPhase get phase => _phase;

  /// Optional text shown under the reactor in place of the default caption.
  String? get statusLine => _statusLine;

  List<ConsoleLine> get lines => List<ConsoleLine>.unmodifiable(_lines);

  void setPhase(JarvisPhase value) {
    if (value == _phase) return;
    _phase = value;
    notifyListeners();
  }

  void setStatusLine(String? value) {
    if (value == _statusLine) return;
    _statusLine = value;
    notifyListeners();
  }

  /// Feed a decibel reading (roughly 30 dB quiet room to 80 dB loud speech).
  void pushDecibels(double db) {
    micDb = db;
    micLevel = ((db - 32.0) / 48.0).clamp(0.0, 1.0).toDouble();
  }

  /// Feed an already-normalised 0..1 level.
  void pushLevel(double level) {
    micLevel = level.clamp(0.0, 1.0).toDouble();
    micDb = 30.0 + micLevel * 50.0;
  }

  void silence() {
    micLevel = 0.0;
    micDb = 0.0;
  }

  void log(LogSource source, String text) {
    _lines.add(ConsoleLine(DateTime.now(), source, text));
    if (_lines.length > _maxLines) {
      _lines.removeRange(0, _lines.length - _maxLines);
    }
    notifyListeners();
  }
}
