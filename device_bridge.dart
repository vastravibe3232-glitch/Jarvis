import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

@immutable
class ContactMatch {
  const ContactMatch(this.name, this.number);

  final String name;
  final String number;
}

/// Dart side of the native Android bridge in MainActivity.kt.
class DeviceBridge {
  static const MethodChannel _channel = MethodChannel('com.jarvis.hud/system');

  /// Tracks the flashlight state so "toggle" works.
  bool torchOn = false;

  /// False when the user refused the contacts permission on the last lookup.
  bool contactsGranted = true;

  /// Message from the last failed native call, for the console log.
  String? lastError;

  Future<T?> _call<T>(String method, [Map<String, Object?>? args]) async {
    try {
      lastError = null;
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException catch (e) {
      lastError = e.message ?? e.code;
      return null;
    } on MissingPluginException {
      lastError = 'native bridge unavailable';
      return null;
    }
  }

  /// Launches the installed app that best matches [name]. Returns its label.
  Future<String?> launchApp(String name) =>
      _call<String>('launchApp', <String, Object?>{'name': name});

  Future<bool> openUri(String uri, {String? package}) async {
    final bool? ok = await _call<bool>(
      'openUri',
      <String, Object?>{'uri': uri, 'package': package},
    );
    return ok == true;
  }

  Future<bool> setAlarm(int hour, int minute, String label) async {
    final bool? ok = await _call<bool>(
      'setAlarm',
      <String, Object?>{'hour': hour, 'minute': minute, 'label': label},
    );
    return ok == true;
  }

  Future<bool> setTimer(int seconds, String label) async {
    final bool? ok = await _call<bool>(
      'setTimer',
      <String, Object?>{'seconds': seconds, 'label': label},
    );
    return ok == true;
  }

  /// Opens the dialer, or places the call straight away when [direct] is set
  /// and the phone permission is granted.
  Future<bool> dial(String number, {required bool direct}) async {
    bool allowDirect = false;
    if (direct) {
      final PermissionStatus status = await Permission.phone.request();
      allowDirect = status.isGranted;
    }
    final bool? ok = await _call<bool>(
      'dial',
      <String, Object?>{'number': number, 'direct': allowDirect},
    );
    return ok == true;
  }

  /// Opens the messaging app with the text pre-filled. The user presses send.
  Future<bool> composeSms(String number, String body) async {
    final bool? ok = await _call<bool>(
      'composeSms',
      <String, Object?>{'number': number, 'body': body},
    );
    return ok == true;
  }

  Future<List<ContactMatch>> findContacts(String query) async {
    final PermissionStatus status = await Permission.contacts.request();
    contactsGranted = status.isGranted;
    if (!contactsGranted) return const <ContactMatch>[];

    try {
      final List<Object?>? raw = await _channel.invokeListMethod<Object?>(
        'findContacts',
        <String, Object?>{'query': query},
      );
      if (raw == null) return const <ContactMatch>[];

      final List<ContactMatch> matches = <ContactMatch>[];
      for (final Object? item in raw) {
        if (item is! Map) continue;
        final String name = item['name']?.toString() ?? '';
        final String number = item['number']?.toString() ?? '';
        if (name.isNotEmpty && number.isNotEmpty) {
          matches.add(ContactMatch(name, number));
        }
      }
      return matches;
    } on PlatformException catch (e) {
      lastError = e.message ?? e.code;
      return const <ContactMatch>[];
    } on MissingPluginException {
      lastError = 'native bridge unavailable';
      return const <ContactMatch>[];
    }
  }

  /// Sets the app window brightness (0..1). Pass null to return to the
  /// system's own setting.
  Future<bool> setBrightness(double? level) async {
    final bool? ok = await _call<bool>(
      'setBrightness',
      <String, Object?>{'level': level ?? -1.0},
    );
    return ok == true;
  }

  Future<bool> setTorch(bool on) async {
    final bool? ok = await _call<bool>('setTorch', <String, Object?>{'on': on});
    if (ok == true) torchOn = on;
    return ok == true;
  }

  /// Sets the media volume, 0..100.
  Future<bool> setVolume(int percent) async {
    final bool? ok = await _call<bool>(
      'setVolume',
      <String, Object?>{'percent': percent},
    );
    return ok == true;
  }
}
