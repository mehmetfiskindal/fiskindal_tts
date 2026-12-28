import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart' show debugPrint;

import '../models/tts_events.dart';
import '../platform_interface/fiskindal_tts_platform.dart';

/// An entry queued for sequential cross-platform speech playback.
class TtsQueueItem {
  const TtsQueueItem({
    required this.text,
    this.isSsml = false,
    this.focus = false,
  });

  final String text;
  final bool isSsml;
  final bool focus;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TtsQueueItem &&
          text == other.text &&
          isSsml == other.isSsml &&
          focus == other.focus;

  @override
  int get hashCode => Object.hash(text, isSsml, focus);

  @override
  String toString() =>
      'TtsQueueItem(textLength: ${text.length}, isSsml: $isSsml, focus: $focus)';
}

/// Cross-platform FIFO speech queue backed by [FiskindalTtsPlatform].
class TtsQueueController {
  TtsQueueController(this._platform);

  final FiskindalTtsPlatform _platform;
  final Queue<TtsQueueItem> _queue = Queue<TtsQueueItem>();
  final StreamController<int> _queueLengthController =
      StreamController<int>.broadcast();

  bool _isProcessing = false;
  bool _disposed = false;
  int _generation = 0;
  Completer<void>? _activeItemCompleter;
  StreamSubscription<TtsState>? _stateSub;
  StreamSubscription<TtsError>? _errorSub;

  /// Number of items waiting in the queue (excluding any currently speaking item).
  int get length => _queue.length;

  /// Whether the queue loop is actively speaking or draining items.
  bool get isProcessing => _isProcessing;

  /// Unmodifiable snapshot of pending items.
  List<TtsQueueItem> get pendingItems =>
      List<TtsQueueItem>.unmodifiable(_queue);

  /// Emits the updated pending queue length whenever items are added, popped,
  /// or cleared.
  Stream<int> get onQueueLengthChanged => _queueLengthController.stream;

  void _emitLength() {
    if (!_disposed && !_queueLengthController.isClosed) {
      _queueLengthController.add(_queue.length);
    }
  }

  /// Adds a single item to the FIFO queue and starts processing if idle.
  Future<void> enqueue(
    String text, {
    bool isSsml = false,
    bool focus = false,
  }) async {
    if (_disposed || text.isEmpty) return;
    _queue.add(TtsQueueItem(text: text, isSsml: isSsml, focus: focus));
    _emitLength();
    if (!_isProcessing) {
      unawaited(_processLoop());
    }
  }

  /// Adds multiple texts to the FIFO queue in order and starts processing if idle.
  Future<void> enqueueAll(
    Iterable<String> texts, {
    bool isSsml = false,
    bool focus = false,
  }) async {
    if (_disposed) return;
    bool added = false;
    for (final String text in texts) {
      if (text.isNotEmpty) {
        _queue.add(TtsQueueItem(text: text, isSsml: isSsml, focus: focus));
        added = true;
      }
    }
    if (!added) return;
    _emitLength();
    if (!_isProcessing) {
      unawaited(_processLoop());
    }
  }

  /// Clears all pending items. If [stopCurrent] is `true`, also stops the
  /// currently speaking utterance and aborts the active queue loop.
  Future<void> clear({bool stopCurrent = false}) async {
    _queue.clear();
    _emitLength();
    if (stopCurrent) {
      _abortActiveLoop();
      if (!_disposed) {
        await _platform.stop();
      }
    }
  }

  /// Called when `FlutterTts.stop()` is invoked directly so queued items do not
  /// keep firing after an explicit stop.
  void cancelForExternalStop() {
    if (_queue.isNotEmpty || _isProcessing) {
      _queue.clear();
      _emitLength();
      _abortActiveLoop();
    }
  }

  void _abortActiveLoop() {
    _generation++;
    _isProcessing = false;
    _cleanupItemSubscriptions();
    final Completer<void>? completer = _activeItemCompleter;
    _activeItemCompleter = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  void _cleanupItemSubscriptions() {
    _stateSub?.cancel();
    _stateSub = null;
    _errorSub?.cancel();
    _errorSub = null;
  }

  Future<void> _processLoop() async {
    if (_isProcessing || _disposed) return;
    _isProcessing = true;
    final int loopGen = ++_generation;

    try {
      while (!_disposed && loopGen == _generation && _queue.isNotEmpty) {
        final TtsQueueItem item = _queue.removeFirst();
        _emitLength();

        final Completer<void> itemDone = Completer<void>();
        _activeItemCompleter = itemDone;

        void finishItem() {
          if (!itemDone.isCompleted) {
            itemDone.complete();
          }
        }

        _stateSub = _platform.onStateChanged.listen((TtsState state) {
          if (state == TtsState.stopped || state == TtsState.cancelled) {
            finishItem();
          }
        });
        _errorSub = _platform.onError.listen((TtsError error) {
          if (!error.isSynth) {
            finishItem();
          }
        });

        bool started = false;
        try {
          started = item.isSsml
              ? await _platform.speakSsml(item.text, focus: item.focus)
              : await _platform.speak(item.text, focus: item.focus);
        } catch (e, stack) {
          debugPrint('TtsQueueController item failed: $e\n$stack');
          started = false;
        }

        if (started && !_disposed && loopGen == _generation) {
          await itemDone.future;
        }

        _cleanupItemSubscriptions();
        if (identical(_activeItemCompleter, itemDone)) {
          _activeItemCompleter = null;
        }
      }
    } finally {
      _cleanupItemSubscriptions();
      if (loopGen == _generation) {
        _isProcessing = false;
      }
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _queue.clear();
    _abortActiveLoop();
    _queueLengthController.close();
  }
}
