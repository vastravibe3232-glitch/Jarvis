import 'package:flutter/material.dart';

import '../../core/haptics.dart';
import '../../theme/jarvis_theme.dart';

/// Monospace text field with a neon outline.
class HudField extends StatelessWidget {
  const HudField({
    super.key,
    required this.controller,
    this.label,
    this.hint,
    this.obscure = false,
    this.maxLines = 1,
    this.keyboardType,
    this.textInputAction,
    this.onSubmitted,
    this.autofocus = false,
    this.suffix,
  });

  final TextEditingController controller;
  final String? label;
  final String? hint;
  final bool obscure;
  final int maxLines;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;
  final Widget? suffix;

  @override
  Widget build(BuildContext context) {
    final String? heading = label;

    final OutlineInputBorder idle = OutlineInputBorder(
      borderRadius: BorderRadius.zero,
      borderSide: BorderSide(color: JarvisColors.cyan.fade(0.35)),
    );
    final OutlineInputBorder focus = OutlineInputBorder(
      borderRadius: BorderRadius.zero,
      borderSide: const BorderSide(color: JarvisColors.cyan, width: 1.4),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (heading != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Text(heading, style: JarvisText.label),
          ),
        TextField(
          controller: controller,
          obscureText: obscure,
          maxLines: obscure ? 1 : maxLines,
          minLines: 1,
          autofocus: autofocus,
          autocorrect: false,
          enableSuggestions: !obscure,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          onSubmitted: onSubmitted,
          cursorColor: JarvisColors.cyan,
          style: JarvisText.reading,
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: JarvisColors.cyan.fade(0.05),
            hintText: hint,
            hintStyle: JarvisText.sub,
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
            enabledBorder: idle,
            focusedBorder: focus,
            border: idle,
            suffixIcon: suffix,
          ),
        ),
      ],
    );
  }
}

/// Square-knob switch in the HUD style.
class HudToggle extends StatelessWidget {
  const HudToggle({
    super.key,
    required this.value,
    required this.onChanged,
    required this.label,
    this.sub,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
  final String label;
  final String? sub;

  @override
  Widget build(BuildContext context) {
    final String? subText = sub;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        Haptics.tap();
        onChanged(!value);
      },
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(label, style: JarvisText.label),
                if (subText != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(subText, style: JarvisText.sub),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: 44,
            height: 22,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: value ? JarvisColors.cyan.fade(0.22) : Colors.transparent,
              border: Border.all(
                color: value ? JarvisColors.cyan : JarvisColors.cyan.fade(0.4),
              ),
            ),
            child: AnimatedAlign(
              duration: const Duration(milliseconds: 160),
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                width: 14,
                height: 14,
                color: value ? JarvisColors.cyan : JarvisColors.cyan.fade(0.45),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Rectangular command button with optional icon.
class HudButton extends StatelessWidget {
  const HudButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.filled = false,
    this.color = JarvisColors.cyan,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool filled;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final VoidCallback? handler = onTap;
    final IconData? glyph = icon;
    final bool enabled = handler != null;
    final Color tone = enabled ? color : color.fade(0.35);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled
          ? () {
              Haptics.tap();
              handler();
            }
          : null,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 12),
        decoration: BoxDecoration(
          color: filled ? tone.fade(0.2) : Colors.transparent,
          border: Border.all(color: tone.fade(filled ? 0.95 : 0.55)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            if (glyph != null) ...<Widget>[
              Icon(glyph, size: 15, color: tone),
              const SizedBox(width: 7),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: JarvisText.label.copyWith(color: tone, letterSpacing: 1.6),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
