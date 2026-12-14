import 'dart:async';

import 'package:noise_meter/noise_meter.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/jarvis_signals.dart';

/// Reads ambient microphone decibels and feeds them to [JarvisSignals] so the
/// arc reactor pulses with real sound. The voice pipeline pauses this service
/// while speech recognition owns the microphone.
class MicLevelService {
  MicLevelService(this._signals);

  final JarvisSignals _signals;
  NoiseMeter? _meter;
  StreamSubscription<NoiseReading>? _subscription;

  bool get active => _subscription != null;

  /// Requests microphone permission if needed and starts metering.
  Future<bool> start() async {
    if (_subscription != null) return true;

    final PermissionStatus status = await Permission.microphone.request();
    if (!status.isGranted) {
      _signals.log(
        LogSource.warning,
        status.isPermanentlyDenied
            ? 'MICROPHONE BLOCKED: ENABLE IT IN APP SETTINGS'
            : 'MICROPHONE ACCESS DENIED',
      );
      return false;
    }

    try {
      _meter ??= NoiseMeter();
      _subscription = _meter!.noise.listen(
        (NoiseReading reading) => _signals.pushDecibels(reading.meanDecibel),
        onError: (Object error) {
          _signals.log(LogSource.warning, 'AUDIO LINK FAULT');
          unawaited(stop());
        },
        cancelOnError: true,
      );
      return true;
    } catch (_) {
      _subscription = null;
      _signals.log(LogSource.warning, 'AUDIO LINK COULD NOT START');
      return false;
    }
  }

  Future<void> stop() async {
    final StreamSubscription<NoiseReading>? sub = _subscription;
    _subscription = null;
    await sub?.cancel();
    _signals.silence();
  }

  Future<void> dispose() => stop();
}
