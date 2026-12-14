import '../brain/jarvis_protocol.dart';
import 'device_bridge.dart';
import 'memory_vault.dart';
import 'secure_settings.dart';

/// Outcome of one device action. Successful actions stay silent because the
/// model has already confirmed them aloud; failures carry a spoken line.
class ActionResult {
  const ActionResult.ok([this.detail = '']) : ok = true, spoken = null;
  const ActionResult.fail(this.spoken, [this.detail = '']) : ok = false;

  final bool ok;
  final String detail;
  final String? spoken;
}

class _Recipient {
  const _Recipient.found(String this.number) : problem = null;
  const _Recipient.problem(String this.problem) : number = null;

  final String? number;
  final String? problem;
}

typedef ScanHandler = Future<void> Function(String prompt, bool autoCapture);

/// Executes the JSON tool calls Claude produces, natively on the device.
class ActionRouter {
  ActionRouter({
    required this.bridge,
    required this.vault,
    required this.settings,
  });

  final DeviceBridge bridge;
  final MemoryVault vault;
  final SecureSettings settings;

  /// Opens the camera scanner. Set by the app once the navigator exists.
  ScanHandler? onScan;

  String get _who => settings.addressAs;

  Future<ActionResult> execute(String name, Map<String, dynamic> input) async {
    try {
      switch (name) {
        case 'open_app':
          return await _openApp(input);
        case 'whatsapp_message':
          return await _whatsapp(input);
        case 'youtube_search':
          return await _youtube(input);
        case 'navigate':
          return await _navigate(input);
        case 'web_search':
          return await _webSearch(input);
        case 'open_link':
          return await _openLink(input);
        case 'flashlight':
          return await _flashlight(input);
        case 'set_brightness':
          return await _brightness(input);
        case 'set_volume':
          return await _volume(input);
        case 'set_alarm':
          return await _alarm(input);
        case 'set_timer':
          return await _timer(input);
        case 'phone_call':
          return await _call(input);
        case 'send_sms':
          return await _sms(input);
        case 'scan_vision':
          return await _scan(input);
        case 'memory_save':
          return _remember(input);
        case 'memory_forget':
          return _forget(input);
        default:
          return ActionResult.fail(
            "I don't have a tool called $name, $_who.",
            'UNKNOWN TOOL: $name',
          );
      }
    } catch (e) {
      return ActionResult.fail('That action failed, $_who.', '${name.toUpperCase()} FAILED: $e');
    }
  }

  // ---------------------------------------------------------------- helpers

  static String _text(Map<String, dynamic> input, String key) {
    final Object? value = input[key];
    return value == null ? '' : value.toString().trim();
  }

  static int? _number(Map<String, dynamic> input, String key) {
    final Object? value = input[key];
    if (value is num) return value.round();
    if (value is String) {
      final String trimmed = value.trim();
      return int.tryParse(trimmed) ?? double.tryParse(trimmed)?.round();
    }
    return null;
  }

  static bool _flag(Map<String, dynamic> input, String key) {
    final Object? value = input[key];
    if (value is bool) return value;
    if (value is String) return value.trim().toLowerCase() == 'true';
    return false;
  }

  Future<bool> _openFirst(String uri, List<String?> packages) async {
    for (final String? package in packages) {
      if (await bridge.openUri(uri, package: package)) return true;
    }
    return false;
  }

  /// Turns a spoken contact name or a raw number into a dialable number.
  Future<_Recipient> _resolve(String contact, String phone) async {
    final String rawPhone = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (rawPhone.replaceAll('+', '').length >= 5) {
      return _Recipient.found(rawPhone);
    }

    if (contact.isEmpty) {
      return _Recipient.problem('Who should I contact, $_who?');
    }

    final bool looksLikeNumber = !RegExp(r'[A-Za-z]').hasMatch(contact) &&
        contact.replaceAll(RegExp(r'[^0-9]'), '').length >= 5;
    if (looksLikeNumber) {
      return _Recipient.found(contact.replaceAll(RegExp(r'[^0-9+]'), ''));
    }

    final List<ContactMatch> matches = await bridge.findContacts(contact);
    if (!bridge.contactsGranted) {
      return _Recipient.problem(
        'I need permission to read your contacts, $_who. You can grant it in the phone settings.',
      );
    }
    if (matches.isEmpty) {
      return _Recipient.problem("I couldn't find $contact in your contacts, $_who.");
    }

    final String wanted = MemoryVault.normalize(contact);
    for (final ContactMatch match in matches) {
      if (MemoryVault.normalize(match.name) == wanted) {
        return _Recipient.found(match.number);
      }
    }

    final List<String> names = matches.map((ContactMatch m) => m.name).toSet().toList();
    if (names.length == 1) return _Recipient.found(matches.first.number);

    final String listed = names.take(3).join(', ');
    return _Recipient.problem('I found several matches: $listed. Which one did you mean, $_who?');
  }

  /// WhatsApp wants digits only, with the country code and no plus sign.
  String _whatsappDigits(String number) {
    final String digits = number.replaceAll(RegExp(r'[^0-9]'), '');
    if (number.trim().startsWith('+')) return digits;
    if (digits.startsWith('00')) return digits.substring(2);

    final String code = settings.countryCode;
    if (code.isEmpty) return digits;

    final String local = digits.replaceFirst(RegExp(r'^0+'), '');
    if (local.startsWith(code) && local.length > 10) return local;
    return '$code$local';
  }

  // ---------------------------------------------------------------- actions

  Future<ActionResult> _openApp(Map<String, dynamic> input) async {
    final String app = _text(input, 'app_name');
    if (app.isEmpty) return ActionResult.fail('Which application, $_who?');

    final String? label = await bridge.launchApp(app);
    if (label == null) {
      return ActionResult.fail(
        "I couldn't find an application called $app, $_who.",
        'APP NOT FOUND: ${app.toUpperCase()}',
      );
    }
    return ActionResult.ok('LAUNCHED ${label.toUpperCase()}');
  }

  Future<ActionResult> _whatsapp(Map<String, dynamic> input) async {
    final String message = _text(input, 'message');
    final String contact = _text(input, 'contact');
    final String phone = _text(input, 'phone');

    String? digits;
    if (contact.isNotEmpty || phone.isNotEmpty) {
      final _Recipient recipient = await _resolve(contact, phone);
      final String? problem = recipient.problem;
      if (problem != null) return ActionResult.fail(problem, 'WHATSAPP: $problem');
      digits = _whatsappDigits(recipient.number ?? '');
    }

    final String text = Uri.encodeComponent(message);
    final String uri =
        digits == null ? 'https://wa.me/?text=$text' : 'https://wa.me/$digits?text=$text';

    final bool opened = await _openFirst(uri, <String?>['com.whatsapp', 'com.whatsapp.w4b']);
    if (!opened) {
      return ActionResult.fail(
        "WhatsApp doesn't seem to be installed, $_who.",
        'WHATSAPP NOT INSTALLED',
      );
    }
    return ActionResult.ok('WHATSAPP DRAFT READY');
  }

  Future<ActionResult> _youtube(Map<String, dynamic> input) async {
    final String query = _text(input, 'query');
    if (query.isEmpty) return ActionResult.fail('What should I search for, $_who?');

    final String uri =
        'https://www.youtube.com/results?search_query=${Uri.encodeQueryComponent(query)}';
    final bool opened = await _openFirst(uri, <String?>['com.google.android.youtube', null]);
    if (!opened) {
      return ActionResult.fail("I couldn't open YouTube, $_who.", 'YOUTUBE UNAVAILABLE');
    }
    return ActionResult.ok('YOUTUBE: ${query.toUpperCase()}');
  }

  Future<ActionResult> _navigate(Map<String, dynamic> input) async {
    final String destination = _text(input, 'destination');
    if (destination.isEmpty) return ActionResult.fail('Where to, $_who?');

    final String encoded = Uri.encodeComponent(destination);
    final String mode = _text(input, 'mode').toLowerCase();
    const String mapsPackage = 'com.google.android.apps.maps';

    bool opened;
    if (mode == 'transit') {
      opened = await _openFirst(
        'https://www.google.com/maps/dir/?api=1&destination=$encoded&travelmode=transit',
        <String?>[mapsPackage, null],
      );
    } else {
      final String code = switch (mode) {
        'walking' => 'w',
        'bicycling' => 'b',
        'two_wheeler' => 'l',
        _ => 'd',
      };
      opened = await _openFirst(
        'google.navigation:q=$encoded&mode=$code',
        <String?>[mapsPackage],
      );
      if (!opened) {
        opened = await _openFirst('geo:0,0?q=$encoded', <String?>[null]);
      }
    }

    if (!opened) {
      return ActionResult.fail("I couldn't open navigation, $_who.", 'MAPS UNAVAILABLE');
    }
    return ActionResult.ok('NAVIGATING: ${destination.toUpperCase()}');
  }

  Future<ActionResult> _webSearch(Map<String, dynamic> input) async {
    final String query = _text(input, 'query');
    if (query.isEmpty) return ActionResult.fail('What should I search for, $_who?');

    final bool opened = await bridge.openUri(
      'https://www.google.com/search?q=${Uri.encodeQueryComponent(query)}',
    );
    if (!opened) {
      return ActionResult.fail("I couldn't open the browser, $_who.", 'BROWSER UNAVAILABLE');
    }
    return ActionResult.ok('WEB SEARCH: ${query.toUpperCase()}');
  }

  Future<ActionResult> _openLink(Map<String, dynamic> input) async {
    final String url = _text(input, 'url');
    final Uri? parsed = Uri.tryParse(url);
    final bool safe = parsed != null &&
        (parsed.scheme == 'https' || parsed.scheme == 'http') &&
        parsed.host.isNotEmpty;
    if (!safe) {
      return ActionResult.fail(
        "I can only open web links, $_who.",
        'LINK REJECTED: $url',
      );
    }

    final bool opened = await bridge.openUri(url);
    if (!opened) {
      return ActionResult.fail("I couldn't open that link, $_who.", 'BROWSER UNAVAILABLE');
    }
    return ActionResult.ok('LINK OPENED');
  }

  Future<ActionResult> _flashlight(Map<String, dynamic> input) async {
    final String state = _text(input, 'state').toLowerCase();
    final bool target = switch (state) {
      'on' => true,
      'off' => false,
      _ => !bridge.torchOn,
    };

    final bool done = await bridge.setTorch(target);
    if (!done) {
      return ActionResult.fail(
        "I couldn't reach the flashlight, $_who.",
        'TORCH FAULT: ${bridge.lastError ?? 'unknown'}',
      );
    }
    return ActionResult.ok(target ? 'TORCH ON' : 'TORCH OFF');
  }

  Future<ActionResult> _brightness(Map<String, dynamic> input) async {
    if (_flag(input, 'auto')) {
      await bridge.setBrightness(null);
      return const ActionResult.ok('BRIGHTNESS: AUTO');
    }

    final int? percent = _number(input, 'percent');
    if (percent == null) return ActionResult.fail('How bright, $_who?');

    final int clamped = percent.clamp(1, 100).toInt();
    final bool done = await bridge.setBrightness(clamped / 100.0);
    if (!done) {
      return ActionResult.fail(
        "I couldn't change the brightness, $_who.",
        'BRIGHTNESS FAULT: ${bridge.lastError ?? 'unknown'}',
      );
    }
    return ActionResult.ok('BRIGHTNESS: $clamped%');
  }

  Future<ActionResult> _volume(Map<String, dynamic> input) async {
    final int? percent = _number(input, 'percent');
    if (percent == null) return ActionResult.fail('What volume, $_who?');

    final int clamped = percent.clamp(0, 100).toInt();
    final bool done = await bridge.setVolume(clamped);
    if (!done) {
      return ActionResult.fail(
        "I couldn't change the volume, $_who.",
        'VOLUME FAULT: ${bridge.lastError ?? 'unknown'}',
      );
    }
    return ActionResult.ok('VOLUME: $clamped%');
  }

  Future<ActionResult> _alarm(Map<String, dynamic> input) async {
    final int? hour = _number(input, 'hour');
    final int? minute = _number(input, 'minute');
    if (hour == null || minute == null || hour < 0 || hour > 23 || minute < 0 || minute > 59) {
      return ActionResult.fail('What time should the alarm be, $_who?', 'ALARM TIME INVALID');
    }

    final bool done = await bridge.setAlarm(hour, minute, _text(input, 'label'));
    if (!done) {
      return ActionResult.fail(
        "I couldn't set the alarm, $_who.",
        'ALARM FAULT: ${bridge.lastError ?? 'no clock app'}',
      );
    }
    final String stamp = '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
    return ActionResult.ok('ALARM SET $stamp');
  }

  Future<ActionResult> _timer(Map<String, dynamic> input) async {
    final int? seconds = _number(input, 'seconds');
    if (seconds == null || seconds < 1 || seconds > 86400) {
      return ActionResult.fail('How long should the timer run, $_who?', 'TIMER LENGTH INVALID');
    }

    final bool done = await bridge.setTimer(seconds, _text(input, 'label'));
    if (!done) {
      return ActionResult.fail(
        "I couldn't start the timer, $_who.",
        'TIMER FAULT: ${bridge.lastError ?? 'no clock app'}',
      );
    }
    return ActionResult.ok('TIMER SET ${seconds}S');
  }

  Future<ActionResult> _call(Map<String, dynamic> input) async {
    final _Recipient recipient = await _resolve(_text(input, 'contact'), _text(input, 'phone'));
    final String? problem = recipient.problem;
    if (problem != null) return ActionResult.fail(problem, 'CALL: $problem');

    final bool done = await bridge.dial(recipient.number ?? '', direct: settings.directDial);
    if (!done) {
      return ActionResult.fail("I couldn't place that call, $_who.", 'DIALER UNAVAILABLE');
    }
    return ActionResult.ok(settings.directDial ? 'CALL PLACED' : 'DIALER READY');
  }

  Future<ActionResult> _sms(Map<String, dynamic> input) async {
    final _Recipient recipient = await _resolve(_text(input, 'contact'), _text(input, 'phone'));
    final String? problem = recipient.problem;
    if (problem != null) return ActionResult.fail(problem, 'SMS: $problem');

    final bool done = await bridge.composeSms(recipient.number ?? '', _text(input, 'message'));
    if (!done) {
      return ActionResult.fail(
        "I couldn't open the messaging app, $_who.",
        'SMS APP UNAVAILABLE',
      );
    }
    return ActionResult.ok('SMS DRAFT READY');
  }

  Future<ActionResult> _scan(Map<String, dynamic> input) async {
    final ScanHandler? handler = onScan;
    if (handler == null) {
      return ActionResult.fail("The scanner isn't available, $_who.", 'SCANNER OFFLINE');
    }

    final String prompt = _text(input, 'prompt');
    await handler(
      prompt.isEmpty ? JarvisProtocol.defaultScanPrompt : prompt,
      _flag(input, 'auto_capture'),
    );
    return const ActionResult.ok('SCANNER OPENED');
  }

  ActionResult _remember(Map<String, dynamic> input) {
    final String kind = _text(input, 'kind').toLowerCase();
    final String title = _text(input, 'title');
    final String content = _text(input, 'content');
    final String trigger = _text(input, 'trigger');

    if (title.isEmpty || content.isEmpty) {
      return ActionResult.fail('What exactly should I remember, $_who?', 'VAULT: EMPTY RECORD');
    }
    if (kind == 'macro' && trigger.isEmpty) {
      return ActionResult.fail(
        'What phrase should trigger that macro, $_who?',
        'VAULT: MACRO WITHOUT TRIGGER',
      );
    }

    final VaultEntry entry = vault.save(
      kind: kind,
      title: title,
      content: content,
      trigger: trigger,
    );
    return ActionResult.ok('VAULT SAVED: ${entry.kind.toUpperCase()} // ${entry.title}');
  }

  ActionResult _forget(Map<String, dynamic> input) {
    final String title = _text(input, 'title');
    final List<String> removed = vault.forget(title);
    if (removed.isEmpty) {
      return ActionResult.fail(
        "I have nothing filed under that, $_who.",
        'VAULT: NO MATCH FOR "$title"',
      );
    }
    return ActionResult.ok('VAULT ERASED: ${removed.join(', ')}');
  }
}
