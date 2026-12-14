import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive/hive.dart';

/// Configuration kept in Android Keystore-backed encrypted storage.
/// Holds the Anthropic API key, model choice, preferences and the vault key.
class SecureSettings extends ChangeNotifier {
  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  static const String _kApiKey = 'anthropic_api_key';
  static const String _kModel = 'model';
  static const String _kAddress = 'address_as';
  static const String _kCountry = 'country_code';
  static const String _kDirect = 'direct_dial';
  static const String _kVaultKey = 'vault_key';

  static const String defaultModel = 'claude-haiku-5-5';
  static const List<String> knownModels = <String>[
    'claude-haiku-5-5',
    'claude-sonnet-5-5',
    'claude-opus-5-5',
  ];

  String _apiKey = '';
  String _model = defaultModel;
  String _addressAs = 'sir';
  String _countryCode = '';
  bool _directDial = false;

  String get apiKey => _apiKey;
  String get model => _model;
  String get addressAs => _addressAs;

  /// Digits only, for example `91`. Used to complete local phone numbers.
  String get countryCode => _countryCode;

  /// When true, calls start immediately instead of opening the dialer.
  bool get directDial => _directDial;

  bool get hasKey => _apiKey.isNotEmpty;

  String get keyHint =>
      _apiKey.length < 8 ? '' : '••••${_apiKey.substring(_apiKey.length - 4)}';

  Future<void> load() async {
    try {
      final Map<String, String> all = await _storage.readAll();
      _apiKey = (all[_kApiKey] ?? '').trim();
      final String model = (all[_kModel] ?? '').trim();
      _model = model.isEmpty ? defaultModel : model;
      final String address = (all[_kAddress] ?? '').trim();
      _addressAs = address.isEmpty ? 'sir' : address;
      _countryCode = (all[_kCountry] ?? '').replaceAll(RegExp(r'[^0-9]'), '');
      _directDial = all[_kDirect] == 'true';
    } catch (_) {
      // Fall back to defaults; the user can re-enter everything in CONFIG.
    }
    notifyListeners();
  }

  /// Saves only the fields that are not null.
  Future<void> save({
    String? apiKey,
    String? model,
    String? addressAs,
    String? countryCode,
    bool? directDial,
  }) async {
    if (apiKey != null) {
      _apiKey = apiKey.trim();
      await _write(_kApiKey, _apiKey);
    }
    if (model != null) {
      final String trimmed = model.trim();
      _model = trimmed.isEmpty ? defaultModel : trimmed;
      await _write(_kModel, _model);
    }
    if (addressAs != null) {
      final String trimmed = addressAs.trim();
      _addressAs = trimmed.isEmpty ? 'sir' : trimmed;
      await _write(_kAddress, _addressAs);
    }
    if (countryCode != null) {
      _countryCode = countryCode.replaceAll(RegExp(r'[^0-9]'), '');
      await _write(_kCountry, _countryCode);
    }
    if (directDial != null) {
      _directDial = directDial;
      await _write(_kDirect, directDial ? 'true' : 'false');
    }
    notifyListeners();
  }

  /// 256-bit AES key for the memory vault. Generated once, then stored.
  /// Throws if the key cannot be persisted, so the vault never encrypts data
  /// with a key that would be lost on the next launch.
  Future<List<int>> vaultKey() async {
    String? stored;
    try {
      stored = await _storage.read(key: _kVaultKey);
    } catch (_) {
      stored = null;
    }

    if (stored != null) {
      try {
        final List<int> decoded = base64Url.decode(stored);
        if (decoded.length == 32) return decoded;
      } catch (_) {
        // Corrupt value: fall through and generate a fresh key.
      }
    }

    final List<int> fresh = Hive.generateSecureKey();
    await _storage.write(key: _kVaultKey, value: base64Url.encode(fresh));
    return fresh;
  }

  Future<void> _write(String key, String value) async {
    try {
      await _storage.write(key: key, value: value);
    } catch (_) {
      // Keep the in-memory value for this session even if persistence failed.
    }
  }
}
