import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'secure_settings.dart';

/// One remembered item: a note, routine, fact or voice macro.
@immutable
class VaultEntry {
  const VaultEntry({
    required this.id,
    required this.kind,
    required this.title,
    required this.content,
    required this.trigger,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;

  /// One of `note`, `routine`, `fact`, `macro`.
  final String kind;
  final String title;
  final String content;

  /// Spoken phrase that fires a macro. Empty for every other kind.
  final String trigger;
  final DateTime createdAt;
  final DateTime updatedAt;

  VaultEntry copyWith({String? content, String? trigger, DateTime? updatedAt}) {
    return VaultEntry(
      id: id,
      kind: kind,
      title: title,
      content: content ?? this.content,
      trigger: trigger ?? this.trigger,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'kind': kind,
        'title': title,
        'content': content,
        'trigger': trigger,
        'created': createdAt.millisecondsSinceEpoch,
        'updated': updatedAt.millisecondsSinceEpoch,
      };

  static VaultEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    try {
      final String id = raw['id']?.toString() ?? '';
      final String kind = raw['kind']?.toString() ?? '';
      final String title = raw['title']?.toString() ?? '';
      if (id.isEmpty || kind.isEmpty || title.isEmpty) return null;
      final int created = (raw['created'] as num?)?.toInt() ?? 0;
      final int updated = (raw['updated'] as num?)?.toInt() ?? created;
      return VaultEntry(
        id: id,
        kind: kind,
        title: title,
        content: raw['content']?.toString() ?? '',
        trigger: raw['trigger']?.toString() ?? '',
        createdAt: DateTime.fromMillisecondsSinceEpoch(created),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(updated),
      );
    } catch (_) {
      return null;
    }
  }
}

/// Persistent memory that survives restarts. Entries are stored as JSON in a
/// Hive box encrypted with AES-256; the key lives in Android Keystore-backed
/// secure storage. If encryption cannot be set up the vault still works for
/// the current session but is flagged as volatile.
class MemoryVault extends ChangeNotifier {
  MemoryVault(this._settings);

  static const String _boxName = 'jarvis_vault';
  static const int maxEntries = 200;
  static const List<String> kinds = <String>['note', 'routine', 'fact', 'macro'];

  final SecureSettings _settings;
  final Map<String, VaultEntry> _entries = <String, VaultEntry>{};
  Box<String>? _box;

  bool get persistent => _box != null;
  int get count => _entries.length;

  /// Newest first.
  List<VaultEntry> get entries {
    final List<VaultEntry> list = _entries.values.toList()
      ..sort((VaultEntry a, VaultEntry b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  List<VaultEntry> get macros =>
      entries.where((VaultEntry e) => e.kind == 'macro').toList();

  static String normalize(String input) {
    return input
        .toLowerCase()
        .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  Future<void> open() async {
    try {
      await Hive.initFlutter('jarvis_vault');
      final List<int> key = await _settings.vaultKey();

      Box<String> box;
      try {
        box = await Hive.openBox<String>(
          _boxName,
          encryptionCipher: HiveAesCipher(key),
        );
      } catch (_) {
        // Key mismatch or corrupt file: start a fresh encrypted box.
        await Hive.deleteBoxFromDisk(_boxName);
        box = await Hive.openBox<String>(
          _boxName,
          encryptionCipher: HiveAesCipher(key),
        );
      }

      _box = box;
      for (final String raw in box.values) {
        try {
          final VaultEntry? entry = VaultEntry.fromJson(jsonDecode(raw));
          if (entry != null) _entries[entry.id] = entry;
        } catch (_) {
          // Skip unreadable records.
        }
      }
    } catch (_) {
      _box = null;
    }
    notifyListeners();
  }

  /// Creates or updates an entry. An existing entry with the same kind and
  /// title is overwritten so repeated "remember" commands do not pile up.
  VaultEntry save({
    required String kind,
    required String title,
    required String content,
    String trigger = '',
  }) {
    final String safeKind = kinds.contains(kind) ? kind : 'note';
    final String cleanTitle = _clip(title, 80);
    final String cleanContent = _clip(content, 600);
    final String cleanTrigger = _clip(trigger, 80);
    final DateTime now = DateTime.now();

    VaultEntry? existing;
    for (final VaultEntry e in _entries.values) {
      if (e.kind == safeKind && normalize(e.title) == normalize(cleanTitle)) {
        existing = e;
        break;
      }
    }

    final VaultEntry entry = existing != null
        ? existing.copyWith(
            content: cleanContent,
            trigger: cleanTrigger,
            updatedAt: now,
          )
        : VaultEntry(
            id: now.microsecondsSinceEpoch.toString(),
            kind: safeKind,
            title: cleanTitle,
            content: cleanContent,
            trigger: cleanTrigger,
            createdAt: now,
            updatedAt: now,
          );

    _entries[entry.id] = entry;
    _persist(entry);
    _trim();
    notifyListeners();
    return entry;
  }

  /// Removes entries whose title (or macro trigger) matches [query].
  /// An exact match wins; otherwise any entry containing the query goes.
  /// Returns the titles that were removed.
  List<String> forget(String query) {
    final String q = normalize(query);
    if (q.length < 2) return <String>[];

    List<VaultEntry> targets = _entries.values
        .where((VaultEntry e) =>
            normalize(e.title) == q ||
            (e.trigger.isNotEmpty && normalize(e.trigger) == q))
        .toList();

    if (targets.isEmpty) {
      targets = _entries.values
          .where((VaultEntry e) =>
              normalize(e.title).contains(q) ||
              (e.trigger.isNotEmpty && normalize(e.trigger).contains(q)))
          .toList();
    }

    final List<String> removed = <String>[];
    for (final VaultEntry e in targets) {
      _entries.remove(e.id);
      unawaited(_box?.delete(e.id));
      removed.add(e.title);
    }
    if (removed.isNotEmpty) notifyListeners();
    return removed;
  }

  void removeById(String id) {
    if (_entries.remove(id) == null) return;
    unawaited(_box?.delete(id));
    notifyListeners();
  }

  Future<void> clear() async {
    _entries.clear();
    await _box?.clear();
    notifyListeners();
  }

  /// The macro whose trigger equals the whole utterance, if any.
  VaultEntry? matchMacro(String utterance) {
    final String spoken = normalize(utterance);
    if (spoken.isEmpty) return null;
    for (final VaultEntry e in _entries.values) {
      if (e.kind == 'macro' && e.trigger.isNotEmpty && normalize(e.trigger) == spoken) {
        return e;
      }
    }
    return null;
  }

  /// Compact text of the vault for the language model, newest first.
  String digest({int maxChars = 2000}) {
    final StringBuffer out = StringBuffer();
    for (final VaultEntry e in entries) {
      final String line = e.kind == 'macro'
          ? '- macro "${e.trigger}": ${e.content}'
          : '- ${e.kind} "${e.title}": ${e.content}';
      if (out.length + line.length + 1 > maxChars) break;
      out.writeln(line);
    }
    return out.toString().trim();
  }

  void _persist(VaultEntry entry) {
    unawaited(_box?.put(entry.id, jsonEncode(entry.toJson())));
  }

  void _trim() {
    if (_entries.length <= maxEntries) return;
    final List<VaultEntry> oldestFirst = _entries.values.toList()
      ..sort((VaultEntry a, VaultEntry b) => a.updatedAt.compareTo(b.updatedAt));
    final int excess = _entries.length - maxEntries;
    for (final VaultEntry e in oldestFirst.take(excess)) {
      _entries.remove(e.id);
      unawaited(_box?.delete(e.id));
    }
  }

  static String _clip(String input, int max) {
    final String flat = input.replaceAll(RegExp(r'\s+'), ' ').trim();
    return flat.length <= max ? flat : flat.substring(0, max);
  }
}
