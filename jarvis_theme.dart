import 'package:flutter/material.dart';

import '../core/jarvis_signals.dart';

/// Stark-style palette: neon cyan on obsidian.
class JarvisColors {
  JarvisColors._();

  static const Color cyan = Color(0xFF00F0FF);
  static const Color cyanBright = Color(0xFF8CF8FF);
  static const Color iceWhite = Color(0xFFDDFDFF);
  static const Color obsidian = Color(0xFF05080F);
  static const Color obsidianLift = Color(0xFF0A111C);
  static const Color amber = Color(0xFFFFB347);
  static const Color alert = Color(0xFFFF4D5E);
  static const Color go = Color(0xFF3DFFB0);
}

extension ColorFade on Color {
  /// Same colour at the given opacity (0..1).
  Color fade(double opacity) {
    final double o = opacity < 0.0 ? 0.0 : (opacity > 1.0 ? 1.0 : opacity);
    return withAlpha((o * 255).round());
  }
}

extension PhaseStyle on JarvisPhase {
  String get label => switch (this) {
        JarvisPhase.idle => 'STANDBY',
        JarvisPhase.listening => 'LISTENING',
        JarvisPhase.thinking => 'PROCESSING',
        JarvisPhase.speaking => 'RESPONDING',
        JarvisPhase.alert => 'ALERT',
      };

  Color get accent => switch (this) {
        JarvisPhase.idle => JarvisColors.cyan,
        JarvisPhase.listening => JarvisColors.cyan,
        JarvisPhase.thinking => JarvisColors.amber,
        JarvisPhase.speaking => JarvisColors.cyanBright,
        JarvisPhase.alert => JarvisColors.alert,
      };
}

/// Monospace telemetry typography.
class JarvisText {
  JarvisText._();

  static const String mono = 'monospace';

  static const TextStyle title = TextStyle(
    fontFamily: mono,
    fontSize: 16,
    fontWeight: FontWeight.w800,
    letterSpacing: 3.2,
    color: JarvisColors.cyan,
  );

  static const TextStyle clock = TextStyle(
    fontFamily: mono,
    fontSize: 15,
    fontWeight: FontWeight.w700,
    letterSpacing: 2.0,
    color: JarvisColors.iceWhite,
  );

  static const TextStyle value = TextStyle(
    fontFamily: mono,
    fontSize: 14,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.4,
    color: JarvisColors.iceWhite,
  );

  static const TextStyle reading = TextStyle(
    fontFamily: mono,
    fontSize: 12.5,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.3,
    color: JarvisColors.iceWhite,
  );

  static final TextStyle sub = TextStyle(
    fontFamily: mono,
    fontSize: 9.5,
    letterSpacing: 1.3,
    color: JarvisColors.cyan.fade(0.6),
  );

  static final TextStyle label = TextStyle(
    fontFamily: mono,
    fontSize: 9.5,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.8,
    color: JarvisColors.cyan.fade(0.7),
  );

  static final TextStyle caption = TextStyle(
    fontFamily: mono,
    fontSize: 10.5,
    fontWeight: FontWeight.w600,
    letterSpacing: 1.6,
    color: JarvisColors.cyan.fade(0.85),
  );

  static const TextStyle console = TextStyle(
    fontFamily: mono,
    fontSize: 11,
    height: 1.3,
    color: JarvisColors.iceWhite,
  );
}

class JarvisTheme {
  JarvisTheme._();

  /// Gaussian blur behind glass panels. Set to 0 to disable on very low-end devices.
  static const double glassBlur = 10.0;

  static ThemeData dark() {
    final ThemeData base = ThemeData.dark(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: JarvisColors.obsidian,
      colorScheme: ColorScheme.dark(
        primary: JarvisColors.cyan,
        secondary: JarvisColors.cyan,
        surface: JarvisColors.obsidian,
        onSurface: JarvisColors.iceWhite,
        error: JarvisColors.alert,
      ),
      textTheme: base.textTheme.apply(
        fontFamily: JarvisText.mono,
        bodyColor: JarvisColors.iceWhite,
        displayColor: JarvisColors.iceWhite,
      ),
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
    );
  }
}
