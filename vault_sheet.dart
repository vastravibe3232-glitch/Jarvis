import 'package:flutter/material.dart';

import '../../core/haptics.dart';
import '../../services/jarvis_controller.dart';
import '../../services/memory_vault.dart';
import '../../theme/jarvis_theme.dart';
import '../widgets/hud_controls.dart';
import 'sheet_frame.dart';

/// Browse, add and erase what J.A.R.V.I.S. remembers.
Future<void> showVaultSheet(BuildContext context, JarvisController controller) {
  return showHudSheet<void>(
    context,
    title: 'ENCRYPTED MEMORY VAULT',
    builder: (BuildContext sheetContext) => _VaultBody(controller: controller),
  );
}

class _VaultBody extends StatefulWidget {
  const _VaultBody({required this.controller});

  final JarvisController controller;

  @override
  State<_VaultBody> createState() => _VaultBodyState();
}

class _VaultBodyState extends State<_VaultBody> {
  final TextEditingController _note = TextEditingController();
  bool _confirmWipe = false;

  MemoryVault get _vault => widget.controller.vault;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _addNote() {
    final String text = _note.text.trim();
    if (text.isEmpty) return;
    final List<String> words = text.split(RegExp(r'\s+'));
    final String title = words.take(6).join(' ');
    _vault.save(kind: 'note', title: title, content: text);
    Haptics.confirm();
    _note.clear();
    FocusScope.of(context).unfocus();
  }

  Future<void> _wipe() async {
    if (!_confirmWipe) {
      setState(() => _confirmWipe = true);
      return;
    }
    await _vault.clear();
    if (!mounted) return;
    Haptics.alert();
    setState(() => _confirmWipe = false);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _vault,
      builder: (BuildContext context, Widget? _) {
        final List<VaultEntry> entries = _vault.entries;
        final bool secure = _vault.persistent;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  secure ? Icons.lock : Icons.lock_open,
                  size: 14,
                  color: secure ? JarvisColors.go : JarvisColors.amber,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    secure
                        ? 'AES-256 // ${entries.length} RECORDS // KEY IN ANDROID KEYSTORE'
                        : 'VOLATILE // ${entries.length} RECORDS // LOST ON RESTART',
                    style: JarvisText.sub.copyWith(
                      color: secure ? JarvisColors.go : JarvisColors.amber,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            HudField(
              controller: _note,
              label: 'ADD NOTE',
              hint: 'Or just tell me: "remember that..."',
              textInputAction: TextInputAction.done,
              onSubmitted: (String _) => _addNote(),
              suffix: GestureDetector(
                onTap: _addNote,
                child: const Icon(Icons.add, size: 20, color: JarvisColors.cyan),
              ),
            ),
            const SizedBox(height: 14),
            if (entries.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Center(
                  child: Text(
                    'VAULT EMPTY // SAY "REMEMBER..." OR DEFINE A MACRO',
                    textAlign: TextAlign.center,
                    style: JarvisText.sub,
                  ),
                ),
              )
            else
              for (final VaultEntry entry in entries)
                _EntryRow(
                  entry: entry,
                  onDelete: () {
                    Haptics.tap();
                    _vault.removeById(entry.id);
                  },
                ),
            if (entries.isNotEmpty) ...<Widget>[
              const SizedBox(height: 8),
              HudButton(
                label: _confirmWipe ? 'TAP AGAIN TO CONFIRM WIPE' : 'WIPE VAULT',
                icon: Icons.delete_outline,
                color: JarvisColors.alert,
                onTap: _wipe,
              ),
            ],
          ],
        );
      },
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.entry, required this.onDelete});

  final VaultEntry entry;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final bool macro = entry.kind == 'macro';
    final String headline = macro ? '"${entry.trigger}"' : entry.title;

    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
      decoration: BoxDecoration(
        color: JarvisColors.cyan.fade(0.04),
        border: Border.all(color: JarvisColors.cyan.fade(0.2)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
            decoration: BoxDecoration(
              border: Border.all(color: JarvisColors.cyan.fade(0.6)),
            ),
            child: Text(
              entry.kind.toUpperCase(),
              style: JarvisText.label.copyWith(fontSize: 8.5, letterSpacing: 1.2),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(headline, style: JarvisText.reading),
                if (entry.content.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      entry.content,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: JarvisText.console.copyWith(
                        color: JarvisColors.iceWhite.fade(0.7),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onDelete,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Icon(Icons.close, size: 16, color: JarvisColors.alert.fade(0.9)),
            ),
          ),
        ],
      ),
    );
  }
}
