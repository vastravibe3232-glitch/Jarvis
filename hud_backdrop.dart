import 'package:flutter/material.dart';

import '../theme/jarvis_theme.dart';

/// Static obsidian backdrop: radial glow, tactical grid and vignette.
class HudBackdrop extends StatelessWidget {
  const HudBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    return const RepaintBoundary(
      child: CustomPaint(
        painter: _BackdropPainter(),
        size: Size.infinite,
      ),
    );
  }
}

class _BackdropPainter extends CustomPainter {
  const _BackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Rect rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = JarvisColors.obsidian);

    final Offset center = Offset(size.width / 2, size.height * 0.5);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            JarvisColors.cyan.fade(0.10),
            JarvisColors.cyan.fade(0.0),
          ],
        ).createShader(
          Rect.fromCircle(center: center, radius: size.longestSide * 0.6),
        ),
    );

    const double cell = 28;
    final Paint minor = Paint()
      ..color = JarvisColors.cyan.fade(0.04)
      ..strokeWidth = 1;
    final Paint major = Paint()
      ..color = JarvisColors.cyan.fade(0.09)
      ..strokeWidth = 1;

    int index = 0;
    for (double x = 0; x <= size.width; x += cell, index++) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        index % 4 == 0 ? major : minor,
      );
    }
    index = 0;
    for (double y = 0; y <= size.height; y += cell, index++) {
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        index % 4 == 0 ? major : minor,
      );
    }

    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          radius: 0.95,
          colors: <Color>[
            JarvisColors.obsidian.fade(0.0),
            JarvisColors.obsidian.fade(0.85),
          ],
          stops: const <double>[0.55, 1.0],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
