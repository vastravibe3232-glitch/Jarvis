/// Detects the wake word in a speech-recognition transcript.
class WakeWord {
  WakeWord._();

  static final RegExp _pattern = RegExp(
    r'\b(?:(?:hey|ok|okay|hi|hello)\s+)?(?:jarvis|jarviss|jarvas|jar\s?vis)\b',
    caseSensitive: false,
  );

  static final RegExp _edges = RegExp(r'^[\s,.:;!?\-]+|[\s,.:;!?\-]+$');

  /// Returns null when the wake word is absent. Returns the command spoken
  /// around it, or an empty string when only the wake word was said.
  static String? extract(String transcript) {
    final RegExpMatch? match = _pattern.firstMatch(transcript);
    if (match == null) return null;

    final String after = transcript.substring(match.end).replaceAll(_edges, '');
    if (after.isNotEmpty) return after;

    return transcript.substring(0, match.start).replaceAll(_edges, '');
  }
}
