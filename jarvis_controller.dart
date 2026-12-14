import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import '../brain/claude_brain.dart';
import '../brain/jarvis_protocol.dart';
import '../core/haptics.dart';
import '../core/jarvis_signals.dart';
import '../core/sentence_splitter.dart';
import '../core/wake_word.dart';
import 'action_router.dart';
import 'device_bridge.dart';
import 'memory_vault.dart';
import 'mic_level_service.dart';
import 'secure_settings.dart';
import 'telemetry_service.dart';
import 'voice_service.dart';

/// Conductor of the whole assistant: voice in, Claude brain, device actions,
/// voice out. The HUD only talks to this class.
class JarvisController extends ChangeNotifier with WidgetsBindingObserver {
  JarvisController({
    required this.signals,
    required this.telemetry,
    required this.settings,
    required this.vault,
    required this.mic,
  });

  static const int _maxHistoryMessages = 12;

  final JarvisSignals signals;
  final TelemetryService telemetry;
  final SecureSettings settings;
  final MemoryVault vault;
  final MicLevelService mic;

  final DeviceBridge bridge = DeviceBridge();
  final VoiceService voice = VoiceService();
  late final ClaudeBrain brain = ClaudeBrain(settings);
  late final ActionRouter router = ActionRouter(
    bridge: bridge,
    vault: vault,
    settings: settings,
  );

  /// Pushes the scanner screen. Set by the app once a Navigator exists.
  Future<void> Function(String prompt, bool autoCapture)? openScanner;

  final List<BrainMessage> _history = <BrainMessage>[];

  bool _disposed = false;
  bool _backgrounded = false;
  bool _standby = false;
  bool _loopRunning = false;
  bool _sessionActive = false;
  bool _listening = false;
  bool _pttRequested = false;
  bool _brainBusy = false;
  bool _cancelled = false;
  bool _alert = false;
  int _holds = 0;
  double _peak = 8.0;
  Timer? _alertTimer;

  /// True while the wake-word loop is armed.
  bool get standby => _standby;

  /// True while a request is being processed or spoken.
  bool get busy => _brainBusy;

  // ------------------------------------------------------------- lifecycle

  Future<void> start() async {
    WidgetsBinding.instance.addObserver(this);
    voice.onSpeakingChanged = (bool _) => _refreshPhase();
    router.onScan = (String prompt, bool auto) async {
      final Future<void> Function(String, bool)? open = openScanner;
      if (open == null) throw StateError('scanner unavailable');
      await open(prompt, auto);
    };

    await vault.open();
    signals.log(
      LogSource.system,
      vault.persistent
          ? 'MEMORY VAULT ONLINE // AES-256 // ${vault.count} RECORDS'
          : 'MEMORY VAULT VOLATILE: ENCRYPTED STORAGE UNAVAILABLE',
    );

    unawaited(voice.initTts());

    if (settings.hasKey) {
      signals.log(LogSource.system, 'LANGUAGE CORE READY // ${settings.model.toUpperCase()}');
    } else {
      signals.log(LogSource.warning, 'NO API KEY // OPEN CONFIG TO ARM LANGUAGE CORE');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final bool away =
        state == AppLifecycleState.paused || state == AppLifecycleState.hidden;
    if (away == _backgrounded) return;
    _backgrounded = away;
    if (away) {
      // Android will not let a background app keep the microphone.
      unawaited(voice.cancelListening());
      unawaited(mic.stop());
    }
    _refreshPhase();
  }

  @override
  void dispose() {
    _disposed = true;
    _standby = false;
    _alertTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    brain.cancel();
    unawaited(voice.dispose());
    super.dispose();
  }

  // ------------------------------------------------------------- UI actions

  /// Tap on the arc reactor.
  Future<void> onTapCore() async {
    if (mic.active) {
      await _toggleAmbient();
      return;
    }
    if (_brainBusy || voice.speaking) {
      await interrupt();
      return;
    }
    if (_sessionActive && _listening) {
      await voice.stopListening();
      return;
    }
    if (_standby) {
      _pttRequested = true;
      await voice.cancelListening();
      return;
    }
    if (!_requireKey()) return;
    await _pushToTalk();
  }

  /// Arms or disarms the always-listening "Jarvis" wake-word loop.
  Future<void> toggleStandby() async {
    if (_standby) {
      _standby = false;
      _pttRequested = false;
      await voice.cancelListening();
      signals.setStatusLine(null);
      signals.log(LogSource.system, 'WAKE-WORD STANDBY DISARMED');
    } else {
      if (!_requireKey()) return;
      if (!await _ensureStt()) return;
      _standby = true;
      signals.log(LogSource.system, 'WAKE-WORD STANDBY ARMED: SAY "JARVIS"');
      signals.setStatusLine('WAKE-WORD STANDBY // SAY "JARVIS"');
      unawaited(_wakeLoop());
    }
    _refreshPhase();
    notifyListeners();
  }

  /// Runs a typed command through the same pipeline as a spoken one.
  Future<void> submitText(String text) async {
    final String trimmed = text.trim();
    if (trimmed.isEmpty) return;
    if (!_requireKey()) return;
    if (_brainBusy) {
      signals.log(LogSource.warning, 'BUSY: TAP THE CORE TO INTERRUPT');
      return;
    }
    await handleUtterance(trimmed);
  }

  /// Stops the model, the speech output and any action chain in progress.
  Future<void> interrupt() async {
    _cancelled = true;
    brain.cancel();
    await voice.stopSpeaking();
    signals.log(LogSource.system, 'INTERRUPTED');
  }

  /// Pauses listening while another screen (the scanner) needs the audio path.
  void holdListening() {
    _holds++;
    unawaited(voice.cancelListening());
    _refreshPhase();
  }

  void releaseListening() {
    if (_holds > 0) _holds--;
    _refreshPhase();
  }

  // ------------------------------------------------------------- listening

  bool get _paused => _backgrounded || _holds > 0;

  Future<bool> _ensureStt() async {
    final bool ready = await voice.initStt();
    if (!ready) {
      signals.log(
        LogSource.warning,
        'SPEECH ENGINE OFFLINE: ALLOW MICROPHONE AND INSTALL GOOGLE SPEECH SERVICES',
      );
      Haptics.alert();
    }
    return ready;
  }

  bool _requireKey() {
    if (settings.hasKey) return true;
    signals.log(LogSource.warning, 'NO API KEY // OPEN CONFIG');
    Haptics.alert();
    voice.say(
      'I need an API key before I can think, ${settings.addressAs}. '
      'Please open the configuration panel.',
    );
    return false;
  }

  void _onLevel(double rmsDb) {
    _peak = math.max(rmsDb, _peak * 0.995);
    final double span = math.max(10.0, _peak + 2.0);
    signals.pushLevel((rmsDb + 2.0) / span);
  }

  Future<void> _toggleAmbient() async {
    if (mic.active) {
      await mic.stop();
      signals.log(LogSource.system, 'AUDIO MONITOR SAFED');
    } else {
      final bool ok = await mic.start();
      if (ok) signals.log(LogSource.system, 'AUDIO MONITOR ARMED');
    }
    _refreshPhase();
  }

  /// One push-to-talk capture followed by the full conversation turn.
  Future<void> _pushToTalk() async {
    if (_sessionActive || _paused) return;
    if (!await _ensureStt()) {
      // No speech engine: fall back to the ambient level meter so the core still reacts.
      await _toggleAmbient();
      return;
    }

    _sessionActive = true;
    _listening = true;
    _refreshPhase();

    String? transcript;
    try {
      transcript = await voice.listenOnce(
        onPartial: (String partial) => signals.setStatusLine('"$partial"'),
        onLevel: _onLevel,
      );
    } finally {
      _sessionActive = false;
      _listening = false;
      signals.silence();
      signals.setStatusLine(_standby ? 'WAKE-WORD STANDBY // SAY "JARVIS"' : null);
      _refreshPhase();
    }

    if (transcript != null) {
      await handleUtterance(transcript);
    } else if (!_backgrounded && !_pttRequested) {
      signals.log(LogSource.system, 'NO SPEECH DETECTED');
    }
  }

  Future<void> _wakeLoop() async {
    if (_loopRunning) return;
    _loopRunning = true;
    try {
      while (_standby && !_disposed) {
        if (_paused || _brainBusy || voice.speaking) {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          continue;
        }

        if (_pttRequested) {
          _pttRequested = false;
          await _pushToTalk();
          continue;
        }

        _sessionActive = true;
        String? heard;
        try {
          heard = await voice.listenOnce(
            listenFor: const Duration(seconds: 40),
            pauseFor: const Duration(seconds: 3),
            onLevel: _onLevel,
          );
        } finally {
          _sessionActive = false;
          signals.silence();
        }

        if (!_standby || _disposed) break;
        if (_pttRequested) continue;

        if (heard == null) {
          final String? error = voice.lastError;
          if (error == 'error_permission' || error == 'error_insufficient_permissions') {
            _standby = false;
            signals.setStatusLine(null);
            signals.log(LogSource.warning, 'MICROPHONE ACCESS LOST: STANDBY DISARMED');
            break;
          }
          final bool quiet = error == null ||
              error == 'error_no_match' ||
              error == 'error_speech_timeout';
          await Future<void>.delayed(Duration(milliseconds: quiet ? 200 : 1500));
          continue;
        }

        final String? command = WakeWord.extract(heard);
        if (command == null) continue;

        Haptics.press();
        if (command.isEmpty) {
          voice.say('Yes, ${settings.addressAs}?');
          await voice.waitUntilSilent();
          await _pushToTalk();
        } else {
          await handleUtterance(command);
        }
      }
    } finally {
      _loopRunning = false;
      if (!_disposed) {
        signals.setStatusLine(_standby ? 'WAKE-WORD STANDBY // SAY "JARVIS"' : null);
        _refreshPhase();
        notifyListeners();
      }
    }
  }

  // ------------------------------------------------------------ conversation

  /// Entry point for every command, spoken or typed.
  Future<void> handleUtterance(String raw) async {
    final String text = raw.trim();
    if (text.isEmpty) return;

    signals.log(LogSource.user, text);

    String prompt = text;
    final VaultEntry? macro = vault.matchMacro(text);
    if (macro != null) {
      signals.log(LogSource.system, 'MACRO: ${macro.title.toUpperCase()}');
      prompt = 'Run my saved voice macro "${macro.trigger}". '
          'Its stored instruction is: ${macro.content}';
    }

    await _converse(prompt);
  }

  Future<void> _converse(String prompt) async {
    if (_brainBusy) return;
    _brainBusy = true;
    _cancelled = false;
    _refreshPhase();

    final SentenceSplitter splitter = SentenceSplitter();
    final StringBuffer reply = StringBuffer();
    final List<String> actionNotes = <String>[];
    Future<void> toolChain = Future<void>.value();
    bool produced = false;

    try {
      final String system = JarvisProtocol.systemPrompt(
        addressAs: settings.addressAs,
        now: DateTime.now(),
        device: telemetry.snapshot.describe(),
        memory: vault.digest(),
      );

      await for (final BrainEvent event in brain.chat(
        history: _history,
        userText: prompt,
        system: system,
      )) {
        if (_cancelled) break;

        if (event is BrainText) {
          produced = true;
          reply.write(event.text);
          for (final String sentence in splitter.add(event.text)) {
            voice.say(sentence);
          }
        } else if (event is BrainToolCall) {
          produced = true;
          actionNotes.add(event.name);
          // Tools run strictly in the order the model emitted them.
          toolChain = toolChain.then((_) => _runTool(event));
        }
      }

      if (!_cancelled) {
        final String rest = splitter.flush();
        if (rest.isNotEmpty) voice.say(rest);
      }

      await toolChain;

      final String spoken = reply.toString().trim();
      if (spoken.isNotEmpty) signals.log(LogSource.jarvis, spoken);

      if (produced) _remember(prompt, spoken, actionNotes);

      if (!_cancelled) await voice.waitUntilSilent();
    } on BrainException catch (error) {
      if (!_cancelled) _fault(error);
    } catch (error) {
      if (!_cancelled) _fault(BrainException('LINK FAILURE: $error'));
    } finally {
      _brainBusy = false;
      _refreshPhase();
    }
  }

  Future<void> _runTool(BrainToolCall call) async {
    signals.log(LogSource.system, 'EXEC ${call.name.toUpperCase()}');
    Haptics.confirm();

    final ActionResult result = await router.execute(call.name, call.input);
    if (result.ok) {
      if (result.detail.isNotEmpty) signals.log(LogSource.system, result.detail);
      return;
    }

    Haptics.alert();
    signals.log(
      LogSource.warning,
      result.detail.isNotEmpty ? result.detail : (result.spoken ?? 'ACTION FAILED'),
    );
    final String? spoken = result.spoken;
    if (spoken != null && !_cancelled) voice.say(spoken);
  }

  void _remember(String prompt, String spoken, List<String> actions) {
    final StringBuffer assistant = StringBuffer(spoken);
    if (actions.isNotEmpty) {
      if (assistant.isNotEmpty) assistant.write(' ');
      assistant.write('[device actions run: ${actions.join(', ')}]');
    }
    if (assistant.isEmpty) return;

    _history
      ..add(BrainMessage('user', prompt))
      ..add(BrainMessage('assistant', assistant.toString()));

    while (_history.length > _maxHistoryMessages) {
      _history.removeAt(0);
    }
    while (_history.isNotEmpty && _history.first.role != 'user') {
      _history.removeAt(0);
    }
  }

  // ------------------------------------------------------------------ vision

  /// Sends a camera frame to Claude and speaks the answer. [onText] receives
  /// the growing reply so the scanner can show it live.
  Future<String> analyzeImage(
    Uint8List jpeg,
    String prompt, {
    void Function(String text)? onText,
  }) async {
    if (_brainBusy) return '';
    if (!_requireKey()) return '';

    _brainBusy = true;
    _cancelled = false;
    _refreshPhase();

    final StringBuffer reply = StringBuffer();
    final SentenceSplitter splitter = SentenceSplitter();

    try {
      signals.log(LogSource.system, 'VISION UPLINK // ${(jpeg.length / 1024).round()} KB');

      await for (final BrainEvent event in brain.vision(
        jpeg: jpeg,
        prompt: prompt,
        system: JarvisProtocol.visionPrompt(addressAs: settings.addressAs),
      )) {
        if (_cancelled) break;
        if (event is BrainText) {
          reply.write(event.text);
          onText?.call(reply.toString());
          for (final String sentence in splitter.add(event.text)) {
            voice.say(sentence);
          }
        }
      }

      if (!_cancelled) {
        final String rest = splitter.flush();
        if (rest.isNotEmpty) voice.say(rest);
      }

      final String spoken = reply.toString().trim();
      if (spoken.isNotEmpty) signals.log(LogSource.jarvis, spoken);

      if (!_cancelled) await voice.waitUntilSilent();
    } on BrainException catch (error) {
      if (!_cancelled) _fault(error);
    } catch (error) {
      if (!_cancelled) _fault(BrainException('VISION FAULT: $error'));
    } finally {
      _brainBusy = false;
      _refreshPhase();
    }
    return reply.toString().trim();
  }

  // -------------------------------------------------------------- phase/fault

  void _fault(BrainException error) {
    signals.log(LogSource.warning, error.message.toUpperCase());
    Haptics.alert();

    _alert = true;
    _refreshPhase();
    _alertTimer?.cancel();
    _alertTimer = Timer(const Duration(milliseconds: 1400), () {
      _alert = false;
      _refreshPhase();
    });

    voice.say(error.spoken ?? "I'm afraid I've lost the uplink, ${settings.addressAs}.");
  }

  void _refreshPhase() {
    if (_disposed) return;

    final JarvisPhase next;
    if (_alert) {
      next = JarvisPhase.alert;
    } else if (voice.speaking) {
      next = JarvisPhase.speaking;
    } else if (_brainBusy) {
      next = JarvisPhase.thinking;
    } else if (_listening || _standby || mic.active) {
      next = JarvisPhase.listening;
    } else {
      next = JarvisPhase.idle;
    }

    signals.setPhase(next);
    notifyListeners();
  }
}
