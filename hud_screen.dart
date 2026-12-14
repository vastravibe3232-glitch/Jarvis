import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/jarvis_signals.dart';
import '../services/jarvis_controller.dart';
import '../theme/jarvis_theme.dart';
import 'hud_backdrop.dart';
import 'sheets/command_sheet.dart';
import 'sheets/settings_sheet.dart';
import 'sheets/vault_sheet.dart';
import 'widgets/action_dock.dart';
import 'widgets/arc_reactor.dart';
import 'widgets/console_panel.dart';
import 'widgets/hud_header.dart';
import 'widgets/telemetry_panel.dart';

/// Main tactical display.
///
/// Tap the reactor to speak, long-press it to arm the wake-word loop.
class HudScreen extends StatelessWidget {
  const HudScreen({super.key, required this.controller});

  final JarvisController controller;

  JarvisSignals get _signals => controller.signals;

  @override
  Widget build(BuildContext context) {
    final bool compact = MediaQuery.sizeOf(context).height < 700;

    return Scaffold(
      backgroundColor: JarvisColors.obsidian,
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: <Widget>[
          const Positioned.fill(child: HudBackdrop()),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
              child: Column(
                children: <Widget>[
                  HudHeader(signals: _signals),
                  const SizedBox(height: 8),
                  TelemetryPanel(telemetry: controller.telemetry),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (BuildContext context, BoxConstraints box) {
                        final double side =
                            math.max(0.0, math.min(box.maxWidth, box.maxHeight) - 8);
                        return Center(
                          child: SizedBox(
                            width: side,
                            height: side,
                            child: ArcReactor(
                              signals: _signals,
                              onTap: controller.onTapCore,
                              onLongPress: controller.toggleStandby,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  _PhaseCaption(signals: _signals, controller: controller),
                  const SizedBox(height: 8),
                  ConsolePanel(
                    signals: _signals,
                    visibleLines: compact ? 3 : 5,
                  ),
                  const SizedBox(height: 8),
                  ActionDock(
                    controller: controller,
                    onType: () => showCommandSheet(context, controller),
                    onScan: () => controller.openScanner?.call('', false),
                    onVault: () => showVaultSheet(context, controller),
                    onConfig: () => showSettingsSheet(context, controller),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One-line status under the reactor. Refreshes a few times a second so the
/// decibel read-out stays live without rebuilding the whole screen.
class _PhaseCaption extends StatefulWidget {
  const _PhaseCaption({required this.signals, required this.controller});

  final JarvisSignals signals;
  final JarvisController controller;

  @override
  State<_PhaseCaption> createState() => _PhaseCaptionState();
}

class _PhaseCaptionState extends State<_PhaseCaption> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 250), (Timer _) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final JarvisPhase phase = widget.signals.phase;
    final String? override = widget.signals.statusLine;

    final String text = override ??
        switch (phase) {
          JarvisPhase.idle => 'TAP CORE TO SPEAK // HOLD FOR WAKE-WORD',
          JarvisPhase.listening => widget.controller.standby
              ? 'WAKE-WORD STANDBY // SAY "JARVIS"'
              : 'AUDIO LINK ARMED // ${widget.signals.micDb.round()} dB',
          JarvisPhase.thinking => 'PROCESSING REQUEST',
          JarvisPhase.speaking => 'RESPONDING // TAP CORE TO INTERRUPT',
          JarvisPhase.alert => 'SYSTEM FAULT',
        };

    return SizedBox(
      height: 18,
      child: Center(
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: JarvisText.caption.copyWith(color: phase.accent.fade(0.9)),
        ),
      ),
    );
  }
}
