import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../core/haptics.dart';
import '../../core/jarvis_signals.dart';
import '../../theme/jarvis_theme.dart';

/// Animated arc-reactor / neural-waveform core.
///
/// Pulses with the live microphone level while listening, with a synthetic
/// speech envelope while the assistant talks, and with its own rhythm when
/// idle, thinking or alerting.
class ArcReactor extends StatefulWidget {
  const ArcReactor({
    super.key,
    required this.signals,
    this.onTap,
    this.onLongPress,
  });

  final JarvisSignals signals;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  State<ArcReactor> createState() => _ArcReactorState();
}

class _ArcReactorState extends State<ArcReactor>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _ReactorModel _model = _ReactorModel();

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(
      (Duration elapsed) => _model.advance(elapsed, widget.signals),
    )..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        Haptics.press();
        widget.onTap?.call();
      },
      onLongPress: () {
        Haptics.confirm();
        widget.onLongPress?.call();
      },
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _ReactorPainter(_model),
          size: Size.infinite,
        ),
      ),
    );
  }
}

/// Per-frame animation state, advanced by the ticker.
class _ReactorModel extends ChangeNotifier {
  double time = 0.0;
  double level = 0.0;
  double spin = 0.0;
  JarvisPhase phase = JarvisPhase.idle;
  Color color = JarvisColors.cyan;

  double _lastSeconds = 0.0;

  void advance(Duration elapsed, JarvisSignals signals) {
    final double now = elapsed.inMicroseconds / 1000000.0;
    double dt = now - _lastSeconds;
    _lastSeconds = now;
    if (dt <= 0.0 || dt > 0.25) dt = 1.0 / 60.0;

    time = now;
    phase = signals.phase;

    final double target = switch (phase) {
      JarvisPhase.idle => 0.10 + 0.05 * math.sin(now * 1.6),
      JarvisPhase.listening => 0.06 + signals.micLevel * 0.94,
      JarvisPhase.thinking => 0.34 + 0.12 * math.sin(now * 6.0),
      JarvisPhase.speaking => _speechEnvelope(now),
      JarvisPhase.alert => math.sin(now * 14.0) > 0 ? 0.9 : 0.25,
    };

    // Fast attack, slower release: reads like a real level meter.
    final double rate = target > level ? 16.0 : 5.5;
    level += (target - level) * (1.0 - math.exp(-rate * dt));

    final double speed = switch (phase) {
      JarvisPhase.idle => 0.22,
      JarvisPhase.listening => 0.45 + level * 1.1,
      JarvisPhase.thinking => 2.4,
      JarvisPhase.speaking => 0.7 + level * 0.9,
      JarvisPhase.alert => 3.2,
    };
    spin += speed * dt;

    color = Color.lerp(color, phase.accent, 1.0 - math.exp(-6.0 * dt)) ??
        phase.accent;

    notifyListeners();
  }

  /// Syllable-like envelope that stands in for TTS amplitude, which Android
  /// does not expose.
  static double _speechEnvelope(double t) {
    final double syllable = math.sin(t * 7.3).abs();
    final double phrase = 0.55 + 0.45 * math.sin(t * 1.9 + 1.3);
    final double jitter =
        0.5 + 0.5 * math.sin(t * 23.0 + math.sin(t * 3.1) * 4.0);
    final double value = 0.18 + 0.62 * syllable * phrase + 0.2 * jitter * syllable;
    return value < 0.0 ? 0.0 : (value > 1.0 ? 1.0 : value);
  }
}

class _ReactorPainter extends CustomPainter {
  _ReactorPainter(this.model) : super(repaint: model);

  final _ReactorModel model;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = size.center(Offset.zero);
    final double r = size.shortestSide / 2;
    if (r <= 4) return;

    final double t = model.time;
    final double lvl = model.level;
    final double spin = model.spin;
    final Color col = model.color;

    // 1. Ambient glow
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: <Color>[col.fade(0.16 + 0.22 * lvl), col.fade(0.0)],
          stops: const <double>[0.25, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );

    // 2. Instrument tick ring
    _paintTicks(canvas, c, r * 0.97, col, -spin * 0.18);

    // 3. Segmented rings
    _paintSegmentedRing(
      canvas, c, r * 0.88, col,
      rot: spin,
      segments: 4,
      fill: 0.62,
      width: r * 0.024,
      alpha: 0.9,
      glow: true,
    );
    _paintSegmentedRing(
      canvas, c, r * 0.80, col,
      rot: -spin * 1.6,
      segments: 36,
      fill: 0.55,
      width: 2.0,
      alpha: 0.45,
    );
    _paintSegmentedRing(
      canvas, c, r * 0.70, col,
      rot: spin * 0.7 + math.pi / 3,
      segments: 3,
      fill: 0.30,
      width: r * 0.03,
      alpha: 0.75,
    );

    // 4. Reactor coils
    _paintCoils(canvas, c, r, col, spin * 0.12, t, lvl);

    // 5. Thin guide circles
    final Paint guide = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = col.fade(0.35);
    canvas.drawCircle(c, r * 0.64, guide);
    canvas.drawCircle(c, r * 0.44, guide);

    // 6. Neural waveform ring
    _paintWave(canvas, c, r, col, t, lvl);

    // 7. Core
    _paintCore(canvas, c, r, col, lvl, spin);
  }

  void _paintTicks(Canvas canvas, Offset c, double radius, Color col, double rot) {
    const int count = 120;
    final Path minor = Path();
    final Path major = Path();
    for (int i = 0; i < count; i++) {
      final double a = rot + i * 2 * math.pi / count;
      final bool isMajor = i % 10 == 0;
      final double len = isMajor
          ? radius * 0.065
          : (i % 5 == 0 ? radius * 0.045 : radius * 0.025);
      final double cs = math.cos(a);
      final double sn = math.sin(a);
      final Path p = isMajor ? major : minor;
      p.moveTo(c.dx + cs * radius, c.dy + sn * radius);
      p.lineTo(c.dx + cs * (radius - len), c.dy + sn * (radius - len));
    }
    canvas.drawPath(
      minor,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = col.fade(0.35),
    );
    canvas.drawPath(
      major,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = col.fade(0.85),
    );
  }

  void _paintSegmentedRing(
    Canvas canvas,
    Offset c,
    double radius,
    Color col, {
    required double rot,
    required int segments,
    required double fill,
    required double width,
    required double alpha,
    bool glow = false,
  }) {
    final Rect rect = Rect.fromCircle(center: c, radius: radius);
    final double step = 2 * math.pi / segments;
    final double sweep = step * fill;
    final Path path = Path();
    for (int i = 0; i < segments; i++) {
      path.addArc(rect, rot + i * step, sweep);
    }

    if (glow) {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width * 2.2
          ..color = col.fade(alpha * 0.5)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.butt
        ..color = col.fade(alpha),
    );
  }

  void _paintCoils(
    Canvas canvas,
    Offset c,
    double r,
    Color col,
    double rot,
    double t,
    double lvl,
  ) {
    const int coils = 10;
    const double gap = 0.09;
    final double step = 2 * math.pi / coils;

    final Paint edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = col.fade(0.85);

    for (int i = 0; i < coils; i++) {
      final double a0 = rot + i * step + gap / 2;
      final double a1 = rot + (i + 1) * step - gap / 2;
      final Path seg = _annularSector(c, r * 0.47, r * 0.60, a0, a1);
      final double shimmer = 0.6 + 0.4 * math.sin(t * 3.0 + i);
      canvas.drawPath(
        seg,
        Paint()..color = col.fade(0.07 + 0.30 * lvl * shimmer),
      );
      canvas.drawPath(seg, edge);
    }
  }

  Path _annularSector(
    Offset c,
    double inner,
    double outer,
    double a0,
    double a1,
  ) {
    final Path p = Path();
    p.moveTo(c.dx + outer * math.cos(a0), c.dy + outer * math.sin(a0));
    p.arcTo(Rect.fromCircle(center: c, radius: outer), a0, a1 - a0, false);
    p.lineTo(c.dx + inner * math.cos(a1), c.dy + inner * math.sin(a1));
    p.arcTo(Rect.fromCircle(center: c, radius: inner), a1, a0 - a1, false);
    p.close();
    return p;
  }

  void _paintWave(
    Canvas canvas,
    Offset c,
    double r,
    Color col,
    double t,
    double lvl,
  ) {
    final double base = r * 0.34;
    final double amp = r * (0.012 + 0.065 * lvl);
    final double boost = model.phase == JarvisPhase.speaking ? 1.6 : 1.0;

    Path build(double shift, double ampMul) {
      const int n = 200;
      final Path p = Path();
      for (int i = 0; i <= n; i++) {
        final double a = i * 2 * math.pi / n;
        final double d = 0.5 * math.sin(a * 3 + t * 2.1 * boost + shift) +
            0.3 * math.sin(a * 7 - t * 3.3 * boost + shift * 1.7) +
            0.2 * math.sin(a * 13 + t * 5.1 + shift * 0.6);
        final double rad = base + d * amp * ampMul;
        final double x = c.dx + rad * math.cos(a);
        final double y = c.dy + rad * math.sin(a);
        if (i == 0) {
          p.moveTo(x, y);
        } else {
          p.lineTo(x, y);
        }
      }
      p.close();
      return p;
    }

    final Path outer = build(0.0, 1.0);
    final Path inner = build(2.1, 0.7);

    canvas.drawPath(
      outer,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.4
        ..color = col.fade(0.5)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawPath(
      outer,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.7
        ..color = col.fade(0.95),
    );
    canvas.drawPath(
      inner,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = col.fade(0.55),
    );
  }

  void _paintCore(
    Canvas canvas,
    Offset c,
    double r,
    Color col,
    double lvl,
    double spin,
  ) {
    final double coreR = r * (0.17 + 0.03 * lvl);

    canvas.drawCircle(
      c,
      coreR * 2.0,
      Paint()
        ..color = col.fade(0.25 + 0.35 * lvl)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.08),
    );

    final Color hot = Color.lerp(col, Colors.white, 0.35) ?? col;
    canvas.drawCircle(
      c,
      coreR,
      Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            Colors.white.fade(0.95),
            hot.fade(0.9),
            col.fade(0.55),
          ],
          stops: const <double>[0.0, 0.55, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: coreR)),
    );
    canvas.drawCircle(
      c,
      coreR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = col,
    );

    // Inner triangle
    final Path tri = Path();
    for (int i = 0; i < 3; i++) {
      final double a = -math.pi / 2 + i * 2 * math.pi / 3 + spin * 0.4;
      final double x = c.dx + math.cos(a) * coreR * 0.62;
      final double y = c.dy + math.sin(a) * coreR * 0.62;
      if (i == 0) {
        tri.moveTo(x, y);
      } else {
        tri.lineTo(x, y);
      }
    }
    tri.close();
    canvas.drawPath(
      tri,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.white.fade(0.8),
    );
  }

  @override
  bool shouldRepaint(covariant _ReactorPainter oldDelegate) =>
      oldDelegate.model != model;
}
