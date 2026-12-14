import 'package:flutter/material.dart';

import '../../core/jarvis_signals.dart';
import '../../theme/jarvis_theme.dart';
import 'glass_panel.dart';

/// Scrolling comms log: newest line at the bottom.
class ConsolePanel extends StatelessWidget {
  const ConsolePanel({
    super.key,
    required this.signals,
    this.visibleLines = 5,
  });

  final JarvisSignals signals;
  final int visibleLines;

  static const double _lineHeight = 15.0;

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String _stamp(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}';

  static String _tag(LogSource source) => switch (source) {
        LogSource.system => '[SYS]',
        LogSource.user => '[USR]',
        LogSource.jarvis => '[JRV]',
        LogSource.warning => '[WRN]',
      };

  static Color _tone(LogSource source) => switch (source) {
        LogSource.system => JarvisColors.cyan.fade(0.75),
        LogSource.user => JarvisColors.iceWhite,
        LogSource.jarvis => JarvisColors.cyanBright,
        LogSource.warning => JarvisColors.amber,
      };

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      title: 'COMMS LOG',
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
      child: SizedBox(
        height: visibleLines * _lineHeight,
        child: ListenableBuilder(
          listenable: signals,
          builder: (BuildContext context, Widget? _) {
            final List<ConsoleLine> lines = signals.lines;
            return ListView.builder(
              reverse: true,
              padding: EdgeInsets.zero,
              physics: const BouncingScrollPhysics(),
              itemCount: lines.length,
              itemBuilder: (BuildContext context, int index) {
                final ConsoleLine line = lines[lines.length - 1 - index];
                final Color tone = _tone(line.source);
                return Text.rich(
                  TextSpan(
                    children: <InlineSpan>[
                      TextSpan(
                        text: '${_stamp(line.time)} ',
                        style: JarvisText.console.copyWith(
                          color: JarvisColors.cyan.fade(0.4),
                        ),
                      ),
                      TextSpan(
                        text: '${_tag(line.source)} ',
                        style: JarvisText.console.copyWith(
                          color: tone,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      TextSpan(
                        text: line.text,
                        style: JarvisText.console.copyWith(color: tone),
                      ),
                    ],
                  ),
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                );
              },
            );
          },
        ),
      ),
    );
  }
}
