/// Turns a stream of text deltas into speakable sentences so text-to-speech
/// can start talking before the model has finished writing.
class SentenceSplitter {
  static final RegExp _boundary = RegExp(r'[.!?]+["\)\]]?(?=\s)|\n+');
  static const int _minPiece = 14;

  final StringBuffer _pending = StringBuffer();

  /// Adds a delta and returns any complete sentences that are now ready.
  List<String> add(String delta) {
    _pending.write(delta);
    final String text = _pending.toString();
    final List<String> ready = <String>[];

    int start = 0;
    for (final RegExpMatch match in _boundary.allMatches(text)) {
      final String piece = text.substring(start, match.end).trim();
      if (piece.length < _minPiece) continue;
      ready.add(piece);
      start = match.end;
    }

    _pending
      ..clear()
      ..write(text.substring(start));
    return ready;
  }

  /// Returns whatever is left (a final sentence with no trailing space).
  String flush() {
    final String rest = _pending.toString().trim();
    _pending.clear();
    return rest;
  }

  void reset() => _pending.clear();
}
