import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../services/secure_settings.dart';
import 'jarvis_protocol.dart';

/// One turn of remembered conversation. Plain text only.
class BrainMessage {
  const BrainMessage(this.role, this.text);

  /// `user` or `assistant`.
  final String role;
  final String text;
}

sealed class BrainEvent {
  const BrainEvent();
}

/// A chunk of spoken text from the model.
final class BrainText extends BrainEvent {
  const BrainText(this.text);

  final String text;
}

/// A completed tool call with its parsed JSON input.
final class BrainToolCall extends BrainEvent {
  const BrainToolCall(this.id, this.name, this.input);

  final String id;
  final String name;
  final Map<String, dynamic> input;
}

/// End of the model turn.
final class BrainDone extends BrainEvent {
  const BrainDone(this.stopReason);

  final String stopReason;
}

class BrainException implements Exception {
  const BrainException(this.message, {this.status, this.spoken});

  final String message;
  final int? status;

  /// Short sentence for text-to-speech. Null means use the generic line.
  final String? spoken;

  @override
  String toString() => message;
}

class _Block {
  _Block(this.type, {this.id = '', this.name = ''});

  final String type;
  final String id;
  final String name;
  final StringBuffer json = StringBuffer();
}

/// Streaming client for the Anthropic Messages API.
class ClaudeBrain {
  ClaudeBrain(this._settings);

  static final Uri _endpoint = Uri.parse('https://api.anthropic.com/v1/messages');
  static const String _version = '2023-06-01';

  final SecureSettings _settings;
  http.Client? _client;
  bool _cancelled = false;

  Map<String, String> _headers(String key, {bool stream = false}) => <String, String>{
        'x-api-key': key,
        'anthropic-version': _version,
        'content-type': 'application/json',
        if (stream) 'accept': 'text/event-stream',
      };

  /// Aborts the request in flight, if any.
  void cancel() {
    _cancelled = true;
    _client?.close();
  }

  /// Streams a reply to [userText] given the earlier [history]. Text arrives
  /// as [BrainText] deltas; each tool call arrives once complete.
  Stream<BrainEvent> chat({
    required List<BrainMessage> history,
    required String userText,
    required String system,
  }) {
    final List<Map<String, dynamic>> messages = <Map<String, dynamic>>[
      for (final BrainMessage m in history)
        <String, dynamic>{'role': m.role, 'content': m.text},
      <String, dynamic>{'role': 'user', 'content': userText},
    ];

    return _stream(<String, dynamic>{
      'model': _settings.model,
      'max_tokens': 700,
      'stream': true,
      'system': system,
      'tools': JarvisProtocol.tools,
      'messages': messages,
    });
  }

  /// Streams a description of a JPEG image.
  Stream<BrainEvent> vision({
    required Uint8List jpeg,
    required String prompt,
    required String system,
  }) {
    return _stream(<String, dynamic>{
      'model': _settings.model,
      'max_tokens': 600,
      'stream': true,
      'system': system,
      'messages': <Map<String, dynamic>>[
        <String, dynamic>{
          'role': 'user',
          'content': <Map<String, dynamic>>[
            <String, dynamic>{
              'type': 'image',
              'source': <String, dynamic>{
                'type': 'base64',
                'media_type': 'image/jpeg',
                'data': base64Encode(jpeg),
              },
            },
            <String, dynamic>{'type': 'text', 'text': prompt},
          ],
        },
      ],
    });
  }

  /// Quick credential check. Returns null when the key and model work,
  /// otherwise a short description of the problem.
  Future<String?> ping() async {
    final String key = _settings.apiKey;
    if (key.isEmpty) return 'NO API KEY ENTERED';

    final http.Client client = http.Client();
    try {
      final http.Response res = await client
          .post(
            _endpoint,
            headers: _headers(key),
            body: jsonEncode(<String, dynamic>{
              'model': _settings.model,
              'max_tokens': 8,
              'messages': <Map<String, dynamic>>[
                <String, dynamic>{'role': 'user', 'content': 'Reply with OK.'},
              ],
            }),
          )
          .timeout(const Duration(seconds: 20));
      if (res.statusCode == 200) return null;
      return _friendly(res.statusCode, res.body);
    } on TimeoutException {
      return 'UPLINK TIMED OUT';
    } catch (_) {
      return 'NO UPLINK: CHECK YOUR CONNECTION';
    } finally {
      client.close();
    }
  }

  Stream<BrainEvent> _stream(Map<String, dynamic> body) async* {
    final String key = _settings.apiKey;
    if (key.isEmpty) {
      throw const BrainException(
        'NO API KEY: OPEN CONFIG',
        spoken: 'I have no API key yet. Please open the configuration panel.',
      );
    }

    _cancelled = false;
    final http.Client client = http.Client();
    _client = client;

    try {
      final http.Request request = http.Request('POST', _endpoint)
        ..headers.addAll(_headers(key, stream: true))
        ..body = jsonEncode(body);

      final http.StreamedResponse response = await _send(client, request);
      if (response.statusCode != 200) {
        final String errorBody = await response.stream.bytesToString();
        throw _errorFor(response.statusCode, errorBody);
      }

      final Stream<String> lines = response.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .timeout(const Duration(seconds: 40));

      final Map<int, _Block> blocks = <int, _Block>{};
      String stopReason = 'end_turn';

      try {
        await for (final String line in lines) {
          if (!line.startsWith('data:')) continue;
          final String payload = line.substring(5).trim();
          if (payload.isEmpty || payload == '[DONE]') continue;

          final Map<String, dynamic> event;
          try {
            event = jsonDecode(payload) as Map<String, dynamic>;
          } catch (_) {
            continue;
          }

          switch (event['type']) {
            case 'content_block_start':
              {
                final int index = (event['index'] as num?)?.toInt() ?? 0;
                final Map<String, dynamic>? block =
                    event['content_block'] as Map<String, dynamic>?;
                if (block != null) {
                  blocks[index] = _Block(
                    block['type']?.toString() ?? 'text',
                    id: block['id']?.toString() ?? '',
                    name: block['name']?.toString() ?? '',
                  );
                }
              }

            case 'content_block_delta':
              {
                final int index = (event['index'] as num?)?.toInt() ?? 0;
                final Map<String, dynamic>? delta =
                    event['delta'] as Map<String, dynamic>?;
                final String deltaType = delta?['type']?.toString() ?? '';
                if (deltaType == 'text_delta') {
                  final String text = delta?['text']?.toString() ?? '';
                  if (text.isNotEmpty) yield BrainText(text);
                } else if (deltaType == 'input_json_delta') {
                  blocks[index]?.json.write(delta?['partial_json']?.toString() ?? '');
                }
              }

            case 'content_block_stop':
              {
                final int index = (event['index'] as num?)?.toInt() ?? 0;
                final _Block? finished = blocks.remove(index);
                if (finished != null && finished.type == 'tool_use') {
                  yield BrainToolCall(
                    finished.id,
                    finished.name,
                    _parseInput(finished.json.toString()),
                  );
                }
              }

            case 'message_delta':
              {
                final Map<String, dynamic>? delta =
                    event['delta'] as Map<String, dynamic>?;
                final String? reason = delta?['stop_reason']?.toString();
                if (reason != null && reason.isNotEmpty) stopReason = reason;
              }

            case 'error':
              {
                final Map<String, dynamic>? error =
                    event['error'] as Map<String, dynamic>?;
                throw BrainException(
                  error?['message']?.toString() ?? 'The language core reported an error.',
                );
              }

            default:
              break;
          }
        }
      } on TimeoutException {
        throw const BrainException(
          'LANGUAGE CORE STOPPED RESPONDING',
          spoken: 'The language core has stopped responding.',
        );
      } on BrainException {
        rethrow;
      } catch (e) {
        if (_cancelled) return;
        throw BrainException('UPLINK DROPPED: $e');
      }

      if (!_cancelled) yield BrainDone(stopReason);
    } finally {
      client.close();
      if (identical(_client, client)) _client = null;
    }
  }

  Future<http.StreamedResponse> _send(http.Client client, http.Request request) async {
    try {
      return await client.send(request).timeout(const Duration(seconds: 25));
    } on TimeoutException {
      throw const BrainException(
        'UPLINK TIMED OUT',
        spoken: "I couldn't reach the language core in time.",
      );
    } catch (_) {
      if (_cancelled) {
        throw const BrainException('CANCELLED');
      }
      throw const BrainException(
        'NO UPLINK: CHECK YOUR CONNECTION',
        spoken: "I can't reach the network at the moment.",
      );
    }
  }

  static Map<String, dynamic> _parseInput(String raw) {
    final String trimmed = raw.trim();
    if (trimmed.isEmpty) return <String, dynamic>{};
    try {
      final Object? decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {
      // Fall through to an empty input.
    }
    return <String, dynamic>{};
  }

  BrainException _errorFor(int status, String body) {
    final String message = _friendly(status, body);
    String? spoken;
    if (status == 401 || status == 403) {
      spoken = 'The API key was rejected. Please check the configuration panel.';
    } else if (status == 404) {
      spoken = "That model isn't available. Please check the configuration panel.";
    } else if (status == 429) {
      spoken = "I'm being rate limited. Give me a moment.";
    } else if (status >= 500) {
      spoken = 'The language core is overloaded. Please try again shortly.';
    }
    return BrainException(message, status: status, spoken: spoken);
  }

  String _friendly(int status, String body) {
    String detail = '';
    try {
      final Object? decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final Object? error = decoded['error'];
        if (error is Map<String, dynamic>) {
          detail = error['message']?.toString() ?? '';
        }
      }
    } catch (_) {
      detail = '';
    }

    switch (status) {
      case 401:
        return 'API KEY REJECTED (401)';
      case 403:
        return 'ACCESS DENIED (403)';
      case 404:
        return 'MODEL NOT FOUND: ${_settings.model}';
      case 429:
        return 'RATE LIMITED (429)';
      case 529:
        return 'ANTHROPIC OVERLOADED (529)';
      default:
        if (status >= 500) return 'ANTHROPIC SERVER ERROR ($status)';
        return detail.isEmpty ? 'REQUEST FAILED ($status)' : detail;
    }
  }
}
