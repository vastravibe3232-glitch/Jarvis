import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/jarvis_signals.dart';
import 'services/jarvis_controller.dart';
import 'services/memory_vault.dart';
import 'services/mic_level_service.dart';
import 'services/secure_settings.dart';
import 'services/telemetry_service.dart';
import 'theme/jarvis_theme.dart';
import 'ui/hud_screen.dart';
import 'ui/scanner_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
    DeviceOrientation.portraitUp,
  ]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: JarvisColors.obsidian,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  final SecureSettings settings = SecureSettings();
  await settings.load();

  runApp(JarvisApp(settings: settings));
}

class JarvisApp extends StatefulWidget {
  const JarvisApp({super.key, required this.settings});

  final SecureSettings settings;

  @override
  State<JarvisApp> createState() => _JarvisAppState();
}

class _JarvisAppState extends State<JarvisApp> {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  late final JarvisSignals _signals;
  late final TelemetryService _telemetry;
  late final MicLevelService _mic;
  late final MemoryVault _vault;
  late final JarvisController _controller;

  @override
  void initState() {
    super.initState();
    _signals = JarvisSignals();
    _telemetry = TelemetryService(_signals);
    _mic = MicLevelService(_signals);
    _vault = MemoryVault(widget.settings);
    _controller = JarvisController(
      signals: _signals,
      telemetry: _telemetry,
      settings: widget.settings,
      vault: _vault,
      mic: _mic,
    );

    _controller.openScanner = _openScanner;

    _signals.log(LogSource.system, 'J.A.R.V.I.S. OS KERNEL ONLINE');
    unawaited(_telemetry.start());
    unawaited(_controller.start());
  }

  Future<void> _openScanner(String prompt, bool autoCapture) async {
    final NavigatorState? navigator = _navigatorKey.currentState;
    if (navigator == null) return;

    // Do not stack scanners if a voice command repeats.
    bool alreadyOpen = false;
    navigator.popUntil((Route<dynamic> route) {
      if (route.settings.name == _scannerRoute) alreadyOpen = true;
      return true;
    });
    if (alreadyOpen) return;

    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: _scannerRoute),
          builder: (BuildContext context) => ScannerScreen(
            jarvis: _controller,
            initialPrompt: prompt,
            autoCapture: autoCapture,
          ),
        ),
      ),
    );
  }

  static const String _scannerRoute = '/scanner';

  @override
  void dispose() {
    _controller.dispose();
    _telemetry.dispose();
    unawaited(_mic.dispose());
    _vault.dispose();
    _signals.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'J.A.R.V.I.S. OS',
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigatorKey,
      theme: JarvisTheme.dark(),
      home: HudScreen(controller: _controller),
    );
  }
}
