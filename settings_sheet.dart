import 'package:flutter/material.dart';

import '../../services/jarvis_controller.dart';
import '../../services/secure_settings.dart';
import '../../theme/jarvis_theme.dart';
import '../widgets/hud_controls.dart';
import 'sheet_frame.dart';

/// API key, model and behaviour settings.
Future<void> showSettingsSheet(BuildContext context, JarvisController controller) {
  return showHudSheet<void>(
    context,
    title: 'SYSTEM CONFIGURATION',
    builder: (BuildContext sheetContext) => _SettingsBody(controller: controller),
  );
}

class _SettingsBody extends StatefulWidget {
  const _SettingsBody({required this.controller});

  final JarvisController controller;

  @override
  State<_SettingsBody> createState() => _SettingsBodyState();
}

class _SettingsBodyState extends State<_SettingsBody> {
  late final TextEditingController _key = TextEditingController();
  late final TextEditingController _model;
  late final TextEditingController _address;
  late final TextEditingController _country;

  late bool _directDial;
  bool _revealKey = false;
  bool _testing = false;
  String? _status;
  Color _statusColor = JarvisColors.cyan;

  SecureSettings get _settings => widget.controller.settings;

  @override
  void initState() {
    super.initState();
    _model = TextEditingController(text: _settings.model);
    _address = TextEditingController(text: _settings.addressAs);
    _country = TextEditingController(text: _settings.countryCode);
    _directDial = _settings.directDial;
  }

  @override
  void dispose() {
    _key.dispose();
    _model.dispose();
    _address.dispose();
    _country.dispose();
    super.dispose();
  }

  Future<void> _persist() {
    final String typedKey = _key.text.trim();
    return _settings.save(
      apiKey: typedKey.isEmpty ? null : typedKey,
      model: _model.text,
      addressAs: _address.text,
      countryCode: _country.text,
      directDial: _directDial,
    );
  }

  Future<void> _saveAndClose() async {
    await _persist();
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  Future<void> _testLink() async {
    setState(() {
      _testing = true;
      _status = 'CONTACTING LANGUAGE CORE...';
      _statusColor = JarvisColors.amber;
    });

    await _persist();
    final String? problem = await widget.controller.brain.ping();
    if (!mounted) return;

    setState(() {
      _testing = false;
      _status = problem ?? 'LINK ESTABLISHED // ${_settings.model.toUpperCase()}';
      _statusColor = problem == null ? JarvisColors.go : JarvisColors.alert;
    });
  }

  @override
  Widget build(BuildContext context) {
    final String keyHint = _settings.hasKey
        ? 'KEY STORED ${_settings.keyHint} // TYPE TO REPLACE'
        : 'sk-ant-...';
    final String? status = _status;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        HudField(
          controller: _key,
          label: 'ANTHROPIC API KEY',
          hint: keyHint,
          obscure: !_revealKey,
          suffix: GestureDetector(
            onTap: () => setState(() => _revealKey = !_revealKey),
            child: Icon(
              _revealKey ? Icons.visibility_off : Icons.visibility,
              size: 18,
              color: JarvisColors.cyan.fade(0.8),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text('Stored in Android Keystore-backed encrypted storage.', style: JarvisText.sub),
        const SizedBox(height: 14),
        HudField(controller: _model, label: 'MODEL', hint: SecureSettings.defaultModel),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            for (final String model in SecureSettings.knownModels)
              _ModelChip(
                label: model.replaceFirst('claude-', '').toUpperCase(),
                selected: _model.text.trim() == model,
                onTap: () => setState(() => _model.text = model),
              ),
          ],
        ),
        const SizedBox(height: 14),
        HudField(controller: _address, label: 'ADDRESS ME AS', hint: 'sir'),
        const SizedBox(height: 14),
        HudField(
          controller: _country,
          label: 'DEFAULT COUNTRY CODE',
          hint: 'e.g. 91, used to complete local numbers for WhatsApp',
          keyboardType: TextInputType.number,
        ),
        const SizedBox(height: 16),
        HudToggle(
          value: _directDial,
          onChanged: (bool value) => setState(() => _directDial = value),
          label: 'DIRECT DIAL',
          sub: 'Place calls immediately instead of opening the dialer',
        ),
        const SizedBox(height: 16),
        if (status != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(status, style: JarvisText.caption.copyWith(color: _statusColor)),
          ),
        Row(
          children: <Widget>[
            Expanded(
              child: HudButton(
                label: _testing ? 'TESTING' : 'TEST LINK',
                icon: Icons.wifi_tethering,
                onTap: _testing ? null : _testLink,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: HudButton(
                label: 'SAVE',
                icon: Icons.check,
                filled: true,
                onTap: _testing ? null : _saveAndClose,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ModelChip extends StatelessWidget {
  const _ModelChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? JarvisColors.cyan.fade(0.2) : Colors.transparent,
          border: Border.all(
            color: selected ? JarvisColors.cyan : JarvisColors.cyan.fade(0.4),
          ),
        ),
        child: Text(
          label,
          style: JarvisText.label.copyWith(
            color: selected ? JarvisColors.cyan : JarvisColors.cyan.fade(0.7),
          ),
        ),
      ),
    );
  }
}
