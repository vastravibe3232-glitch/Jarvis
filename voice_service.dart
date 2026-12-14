import 'dart:async';

import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Speech recognition and British-style speech synthesis.
///
/// Listening is one-shot: [listenOnce] resolves with the final transcript or
/// null. The wake-word loop in the controller simply calls it repeatedly.
class VoiceService {
  final SpeechToText _stt = SpeechToText();
  final FlutterTts _tts = FlutterTts();

  bool _sttReady = false;
  bool _ttsReady = false;

  Completer<String?>? _session;
  String _words = '';

  /// Last recognizer error code, for example `error_no_match`.
  String? lastError;

  // Speech output state
  final List<String> _queue = <String>[];
  bool _pumping = false;
  bool _speaking = false;
  Completer<void> _stopSignal = Completer<void>();

  /// Called when speech output starts or stops.
  void Function(bool speaking)? onSpeakingChanged;

  bool get sttReady => _sttReady;
  bool get speaking => _speaking;
  bool get listening => _stt.isListening;

  // ------------------------------------------------------------ recognition

  Future<bool> initStt() async {
    if (_sttReady) return true;
    try {
      _sttReady = await _stt.initialize(
        onStatus: _onStatus,
        onError: _onError,
      );
    } catch (_) {
      _sttReady = false;
    }
    return _sttReady;
  }

  void _onStatus(String status) {
    if (status != 'done' && status != 'notListening') return;
    final Completer<String?>? session = _session;
    if (session == null) return;
    // Give a trailing final result a moment to arrive before closing.
    Future<void>.delayed(const Duration(milliseconds: 350), () {
      if (identical(_session, session)) _complete(session, _words);
    });
  }

  void _onError(SpeechRecognitionError error) {
    lastError = error.errorMsg;
    final Completer<String?>? session = _session;
    if (session != null) _complete(session, _words);
  }

  void _complete(Completer<String?>? session, String? words) {
    if (session == null || session.isCompleted) return;
    if (identical(_session, session)) _session = null;
    final String trimmed = (words ?? '').trim();
    session.complete(trimmed.isEmpty ? null : trimmed);
  }

  /// Listens until the speaker pauses. Returns the transcript, or null when
  /// nothing was heard, recognition failed, or listening was cancelled.
  Future<String?> listenOnce({
    Duration listenFor = const Duration(seconds: 25),
    Duration pauseFor = const Duration(milliseconds: 2500),
    void Function(String partial)? onPartial,
    void Function(double level)? onLevel,
  }) async {
    if (!await initStt()) return null;

    if (_stt.isListening) {
      try {
        await _stt.cancel();
      } catch (_) {
        // Ignore: we are about to start a new session anyway.
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }

    final Completer<String?> session = Completer<String?>();
    _session = session;
    _words = '';
    lastError = null;

    try {
      await _stt.listen(
        onResult: (SpeechRecognitionResult result) {
          if (!identical(_session, session)) return;
          _words = result.recognizedWords;
          onPartial?.call(_words);
          if (result.finalResult) _complete(session, _words);
        },
        listenFor: listenFor,
        pauseFor: pauseFor,
        onSoundLevelChange: (double level) => onLevel?.call(level),
        listenOptions: SpeechListenOptions(
          partialResults: true,
          cancelOnError: true,
          listenMode: ListenMode.dictation,
        ),
      );
    } catch (_) {
      _complete(session, null);
    }
    return session.future;
  }

  /// Ends the current session early, keeping whatever was heard.
  Future<void> stopListening() async {
    final Completer<String?>? session = _session;
    try {
      await _stt.stop();
    } catch (_) {
      // The safety timer below still closes the session.
    }
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (session != null && identical(_session, session)) {
        _complete(session, _words);
      }
    });
  }

  /// Aborts the current session and discards what was heard.
  Future<void> cancelListening() async {
    try {
      await _stt.cancel();
    } catch (_) {
      // Nothing to cancel.
    }
    _complete(_session, null);
  }

  // ----------------------------------------------------------------- speech

  Future<void> initTts() async {
    if (_ttsReady) return;
    try {
      await _tts.awaitSpeakCompletion(true);
      await _tts.setLanguage('en-GB');
      await _tts.setSpeechRate(0.47);
      await _tts.setPitch(0.88);
      await _tts.setVolume(1.0);
      await _pickBritishVoice();
      _ttsReady = true;
    } catch (_) {
      _ttsReady = false;
    }
  }

  Future<void> _pickBritishVoice() async {
    try {
      final dynamic voices = await _tts.getVoices;
      if (voices is! List) return;

      final List<Map<dynamic, dynamic>> british = <Map<dynamic, dynamic>>[];
      for (final dynamic voice in voices) {
        if (voice is! Map) continue;
        final String locale =
            (voice['locale']?.toString() ?? '').replaceAll('_', '-').toLowerCase();
        if (locale == 'en-gb') british.add(voice);
      }
      if (british.isEmpty) return;

      // Google's en-GB male voices carry these codes; prefer them, then any en-GB voice.
      const List<String> maleHints = <String>['gbd', 'rjs', 'gbb', 'male'];
      Map<dynamic, dynamic> chosen = british.first;
      for (final Map<dynamic, dynamic> voice in british) {
        final String name = (voice['name']?.toString() ?? '').toLowerCase();
        final bool looksMale =
            !name.contains('female') && maleHints.any((String hint) => name.contains(hint));
        if (looksMale) {
          chosen = voice;
          break;
        }
      }

      final String name = chosen['name']?.toString() ?? '';
      final String locale = chosen['locale']?.toString() ?? 'en-GB';
      if (name.isNotEmpty) {
        await _tts.setVoice(<String, String>{'name': name, 'locale': locale});
      }
    } catch (_) {
      // Keep the default en-GB engine voice.
    }
  }

  /// Queues text to be spoken. Returns immediately.
  void say(String text) {
    final String clean = _clean(text);
    if (clean.isEmpty) return;
    _queue.add(clean);
    unawaited(_pump());
  }

  Future<void> _pump() async {
    if (_pumping) return;
    _pumping = true;
    _setSpeaking(true);
    try {
      await initTts();
      while (_queue.isNotEmpty) {
        final String text = _queue.removeAt(0);
        final Completer<void> stop = _stopSignal;
        try {
          await Future.any<void>(<Future<void>>[
            _tts.speak(text).then<void>((dynamic _) {}),
            stop.future,
          ]).timeout(Duration(seconds: 10 + text.length ~/ 8));
        } catch (_) {
          // A timeout or engine error just moves on to the next sentence.
        }
      }
    } finally {
      _pumping = false;
      _setSpeaking(false);
    }
  }

  /// Completes once everything queued has been spoken.
  Future<void> waitUntilSilent() async {
    while (_pumping || _queue.isNotEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
  }

  /// Silences the current sentence and drops the queue.
  Future<void> stopSpeaking() async {
    _queue.clear();
    if (!_stopSignal.isCompleted) _stopSignal.complete();
    _stopSignal = Completer<void>();
    try {
      await _tts.stop();
    } catch (_) {
      // Already silent.
    }
  }

  void _setSpeaking(bool value) {
    if (_speaking == value) return;
    _speaking = value;
    onSpeakingChanged?.call(value);
  }

  static String _clean(String input) {
    String text = input.replaceAll(RegExp(r'https?://\S+'), '');
    text = text.replaceAll(RegExp(r'[*_`#>~]+'), ' ');
    text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return text.length > 3500 ? text.substring(0, 3500) : text;
  }

  Future<void> dispose() async {
    await cancelListening();
    await stopSpeaking();
  }
}
