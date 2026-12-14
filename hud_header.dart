import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/jarvis_signals.dart';
import '../../theme/jarvis_theme.dart';

/// Title bar: logo, product name, live clock and assistant status.
class HudHeader extends StatefulWidget {
  const HudHeader({super.key, required this.signals});

  final JarvisSignals signals;

  @override
  State<HudHeader> createState() => _HudHeaderState();
}

class _HudHeaderState extends State<HudHeader> {
  static const List<String> _days = <String>[
    'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN',
  ];
  static const List<String> _months = <String>[
    'JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN',
    'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC',
  ];

  Timer? _timer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (Timer _) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _two(int n) => n.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    final String clock = '${_two(_now.hour)}:${_two(_now.minute)}:${_two(_now.second)}';
    final String date =
        '${_days[_now.weekday - 1]} ${_two(_now.day)} ${_months[_now.month - 1]} ${_now.year}';

    return SizedBox(
      height: 44,
      child: Row(
        children: <Widget>[
          const SizedBox(
            width: 32,
            height: 32,
            child: CustomPaint(painter: _MiniReactorPainter()),
          ),
          const SizedBox(width: 10),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text('J.A.R.V.I.S.', style: JarvisText.title),
              Text('TACTICAL OS // BUILD 1.0', style: JarvisText.sub),
            ],
          ),
          const Spacer(),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Text(clock, style: JarvisText.clock),
              ListenableBuilder(
                listenable: widget.signals,
                builder: (BuildContext context, Widget? _) {
                  final JarvisPhase phase = widget.signals.phase;
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: phase.accent,
                          boxShadow: <BoxShadow>[
                            BoxShadow(
                              color: phase.accent.fade(0.8),
                              blurRadius: 6,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${phase.label} // $date',
                        style: JarvisText.sub.copyWith(color: phase.accent.fade(0.85)),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniReactorPainter extends CustomPainter {
  const _MiniReactorPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = size.center(Offset.zero);
    final double r = size.shortestSide / 2;

    final Paint ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = JarvisColors.cyan.fade(0.9);
    canvas.drawCircle(c, r - 1, ring);
    canvas.drawCircle(c, r * 0.62, ring..strokeWidth = 1.0);

    final Rect arcRect = Rect.fromCircle(center: c, radius: r * 0.8);
    final Paint arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..color = JarvisColors.cyan;
    canvas.drawArc(arcRect, -0.4, 1.2, false, arc);
    canvas.drawArc(arcRect, 2.7, 1.2, false, arc);

    canvas.drawCircle(c, r * 0.26, Paint()..color = JarvisColors.cyanBright);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
