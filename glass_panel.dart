import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../core/haptics.dart';
import '../../theme/jarvis_theme.dart';

/// Glassmorphic neon-cyan panel with tactical corner brackets.
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.title,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(12, 10, 12, 12),
    this.onTap,
  });

  final Widget child;
  final String? title;
  final Widget? trailing;
  final EdgeInsets padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final String? heading = title;
    final Widget? tail = trailing;

    Widget surface = Container(
      padding: padding,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            JarvisColors.cyan.fade(0.10),
            JarvisColors.cyan.fade(0.03),
          ],
        ),
        border: Border.all(color: JarvisColors.cyan.fade(0.24), width: 1),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (heading != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: <Widget>[
                  Container(width: 5, height: 5, color: JarvisColors.cyan),
                  const SizedBox(width: 7),
                  Text(heading, style: JarvisText.label),
                  const Spacer(),
                  if (tail != null) tail,
                ],
              ),
            ),
          child,
        ],
      ),
    );

    if (JarvisTheme.glassBlur > 0) {
      surface = BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: JarvisTheme.glassBlur,
          sigmaY: JarvisTheme.glassBlur,
        ),
        child: surface,
      );
    }

    Widget panel = CustomPaint(
      foregroundPainter: const _BracketPainter(),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: surface,
      ),
    );

    final VoidCallback? handler = onTap;
    if (handler != null) {
      panel = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          Haptics.tap();
          handler();
        },
        child: panel,
      );
    }
    return panel;
  }
}

class _BracketPainter extends CustomPainter {
  const _BracketPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const double l = 10;
    final Paint paint = Paint()
      ..color = JarvisColors.cyan.fade(0.95)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.square;

    final double w = size.width;
    final double h = size.height;
    final Path path = Path()
      ..moveTo(0, l)
      ..lineTo(0, 0)
      ..lineTo(l, 0)
      ..moveTo(w - l, 0)
      ..lineTo(w, 0)
      ..lineTo(w, l)
      ..moveTo(w, h - l)
      ..lineTo(w, h)
      ..lineTo(w - l, h)
      ..moveTo(l, h)
      ..lineTo(0, h)
      ..lineTo(0, h - l);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
