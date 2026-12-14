import 'package:flutter/material.dart';

import '../../services/jarvis_controller.dart';
import '../../theme/jarvis_theme.dart';
import '../widgets/hud_controls.dart';
import 'sheet_frame.dart';

/// Type a command instead of speaking it. Uses the same pipeline as voice.
Future<void> showCommandSheet(BuildContext context, JarvisController controller) {
  return showHudSheet<void>(
    context,
    title: 'MANUAL COMMAND ENTRY',
    builder: (BuildContext sheetContext) => _CommandBody(controller: controller),
  );
}

class _CommandBody extends StatefulWidget {
  const _CommandBody({required this.controller});

  final JarvisController controller;

  @override
  State<_CommandBody> createState() => _CommandBodyState();
}

class _CommandBodyState extends State<_CommandBody> {
  final TextEditingController _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _send() {
    final String value = _text.text.trim();
    if (value.isEmpty) return;
    Navigator.of(context).pop();
    widget.controller.submitText(value);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        HudField(
          controller: _text,
          label: 'COMMAND',
          hint: 'e.g. open maps and navigate to the airport',
          autofocus: true,
          textInputAction: TextInputAction.send,
          onSubmitted: (String _) => _send(),
        ),
        const SizedBox(height: 10),
        Text(
          'Runs exactly like a spoken command, including device actions.',
          style: JarvisText.sub,
        ),
        const SizedBox(height: 12),
        HudButton(
          label: 'TRANSMIT',
          icon: Icons.send,
          filled: true,
          onTap: _send,
        ),
      ],
    );
  }
}
