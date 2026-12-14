import 'package:flutter/material.dart';

import '../../core/haptics.dart';
import '../../core/jarvis_signals.dart';
import '../../services/jarvis_controller.dart';
import '../../theme/jarvis_theme.dart';

/// Bottom command strip: listen, wake-word, type, scan, vault, config.
class ActionDock extends StatelessWidget {
  const ActionDock({
    super.key,
    required this.controller,
    required this.onType,
    required this.onScan,
    required this.onVault,
    required this.onConfig,
  });

  final JarvisController controller;
  final VoidCallback onType;
  final VoidCallback onScan;
  final VoidCallback onVault;
  final VoidCallback onConfig;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[controller, controller.signals]),
      builder: (BuildContext context, Widget? _) {
        final JarvisPhase phase = controller.signals.phase;
        final bool listening = phase == JarvisPhase.listening && !controller.standby;

        return Row(
          children: <Widget>[
            _DockButton(
              icon: Icons.mic,
              label: 'LISTEN',
              active: listening,
              onTap: controller.onTapCore,
            ),
            const SizedBox(width: 6),
            _DockButton(
              icon: Icons.hearing,
              label: 'WAKE',
              active: controller.standby,
              onTap: controller.toggleStandby,
            ),
            const SizedBox(width: 6),
            _DockButton(icon: Icons.keyboard, label: 'TYPE', onTap: onType),
            const SizedBox(width: 6),
            _DockButton(icon: Icons.center_focus_strong, label: 'SCAN', onTap: onScan),
            const SizedBox(width: 6),
            _DockButton(icon: Icons.lock_outline, label: 'VAULT', onTap: onVault),
            const SizedBox(width: 6),
            _DockButton(icon: Icons.tune, label: 'CONFIG', onTap: onConfig),
          ],
        );
      },
    );
  }
}

class _DockButton extends StatelessWidget {
  const _DockButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final Color tone = active ? JarvisColors.cyanBright : JarvisColors.cyan;

    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          Haptics.tap();
          onTap();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 52,
          decoration: BoxDecoration(
            color: active ? JarvisColors.cyan.fade(0.2) : JarvisColors.cyan.fade(0.04),
            border: Border.all(
              color: active ? JarvisColors.cyan : JarvisColors.cyan.fade(0.32),
            ),
            boxShadow: active
                ? <BoxShadow>[
                    BoxShadow(color: JarvisColors.cyan.fade(0.35), blurRadius: 10),
                  ]
                : const <BoxShadow>[],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(icon, size: 18, color: tone),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                style: JarvisText.label.copyWith(
                  fontSize: 8.5,
                  letterSpacing: 1.1,
                  color: tone,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
