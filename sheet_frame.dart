import 'package:flutter/material.dart';

import '../../theme/jarvis_theme.dart';

/// Shows a themed bottom sheet that rises above the keyboard.
Future<T?> showHudSheet<T>(
  BuildContext context, {
  required String title,
  required WidgetBuilder builder,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.fade(0.6),
    builder: (BuildContext sheetContext) {
      return _SheetFrame(title: title, child: builder(sheetContext));
    },
  );
}

class _SheetFrame extends StatelessWidget {
  const _SheetFrame({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final double maxHeight = MediaQuery.sizeOf(context).height * 0.86;
    final double keyboard = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: Container(
        constraints: BoxConstraints(maxHeight: maxHeight),
        decoration: BoxDecoration(
          color: JarvisColors.obsidianLift,
          border: Border(
            top: BorderSide(color: JarvisColors.cyan.fade(0.7), width: 1.5),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const SizedBox(height: 8),
              Center(
                child: Container(
                  width: 38,
                  height: 3,
                  color: JarvisColors.cyan.fade(0.5),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Row(
                  children: <Widget>[
                    Container(width: 6, height: 6, color: JarvisColors.cyan),
                    const SizedBox(width: 8),
                    Text(title, style: JarvisText.caption),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  child: child,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
