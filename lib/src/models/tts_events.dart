/// Lifecycle state of speech playback.
enum TtsState {
  playing,
  stopped,
  paused,
  continued,
  cancelled,
}

/// Lifecycle state of `synthesizeToFile` operations.
enum TtsSynthState {
  started,
  completed,
}

/// Word-level progress event emitted while speaking.
class TtsProgress {
  const TtsProgress({
    required this.text,
    required this.start,
    required this.end,
    required this.word,
  });

  final String text;
  final int start;
  final int end;
  final String word;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TtsProgress &&
          text == other.text &&
          start == other.start &&
          end == other.end &&
          word == other.word;

  @override
  int get hashCode => Object.hash(text, start, end, word);

  @override
  String toString() =>
      'TtsProgress(word: "$word", start: $start, end: $end, textLength: ${text.length})';
}

/// Error event emitted by speech playback or file synthesis.
class TtsError {
  const TtsError({
    required this.message,
    this.isSynth = false,
  });

  final String message;
  final bool isSynth;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TtsError && message == other.message && isSynth == other.isSynth;

  @override
  int get hashCode => Object.hash(message, isSynth);

  @override
  String toString() => 'TtsError(message: $message, isSynth: $isSynth)';
}
