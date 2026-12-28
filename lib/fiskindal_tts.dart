import 'dart:async';

import 'package:flutter/foundation.dart' show VoidCallback, debugPrint;

import 'src/models/tts_enums.dart';
import 'src/models/tts_events.dart';
import 'src/models/tts_voice.dart';
import 'src/platform_interface/fiskindal_tts_platform.dart';
import 'src/queue/tts_queue_controller.dart';

export 'src/models/tts_enums.dart';
export 'src/models/tts_events.dart';
export 'src/models/tts_voice.dart';
export 'src/platform_interface/fiskindal_tts_platform.dart';
export 'src/platform_interface/method_channel_fiskindal_tts.dart';
export 'src/queue/tts_queue_controller.dart' show TtsQueueItem;
export 'src/utils/ssml_utils.dart';

@Deprecated('Use FlutterTts.onError stream instead.')
typedef ErrorHandler = void Function(dynamic message);

@Deprecated('Use FlutterTts.onProgress stream instead.')
typedef ProgressHandler = void Function(
    String text, int start, int end, String word);

/// Strongly-typed Flutter Text-to-Speech facade across Android, iOS, macOS,
/// Windows, Linux, and Web.
class FlutterTts {
  FlutterTts({FiskindalTtsPlatform? platform})
      : _platform = platform ?? FiskindalTtsPlatform.instance {
    _queueController = TtsQueueController(_platform);
    _attachLegacySubscriptions();
  }

  final FiskindalTtsPlatform _platform;
  late final TtsQueueController _queueController;

  bool _disposed = false;

  StreamSubscription<TtsState>? _stateSub;
  StreamSubscription<TtsSynthState>? _synthStateSub;
  StreamSubscription<TtsProgress>? _progressSub;
  StreamSubscription<TtsError>? _errorSub;

  VoidCallback? startHandler;
  VoidCallback? completionHandler;
  VoidCallback? pauseHandler;
  VoidCallback? continueHandler;
  VoidCallback? cancelHandler;
  // ignore: deprecated_member_use_from_same_package
  ProgressHandler? progressHandler;
  // ignore: deprecated_member_use_from_same_package
  ErrorHandler? errorHandler;

  void _attachLegacySubscriptions() {
    _stateSub = _platform.onStateChanged.listen((TtsState state) {
      if (_disposed) return;
      _runSafely('onStateChanged($state)', () {
        switch (state) {
          case TtsState.playing:
            startHandler?.call();
            break;
          case TtsState.stopped:
            completionHandler?.call();
            break;
          case TtsState.paused:
            pauseHandler?.call();
            break;
          case TtsState.continued:
            continueHandler?.call();
            break;
          case TtsState.cancelled:
            cancelHandler?.call();
            break;
        }
      });
    });

    _synthStateSub =
        _platform.onSynthStateChanged.listen((TtsSynthState state) {
      if (_disposed) return;
      _runSafely('onSynthStateChanged($state)', () {
        switch (state) {
          case TtsSynthState.started:
            startHandler?.call();
            break;
          case TtsSynthState.completed:
            completionHandler?.call();
            break;
        }
      });
    });

    _progressSub = _platform.onProgress.listen((TtsProgress progress) {
      if (_disposed) return;
      _runSafely('onProgress', () {
        progressHandler?.call(
          progress.text,
          progress.start,
          progress.end,
          progress.word,
        );
      });
    });

    _errorSub = _platform.onError.listen((TtsError error) {
      if (_disposed) return;
      _runSafely('onError', () {
        errorHandler?.call(error.message);
      });
    });
  }

  void _runSafely(String eventName, VoidCallback fn) {
    try {
      fn();
    } catch (e, stack) {
      debugPrint('FlutterTts handler error for $eventName: $e\n$stack');
    }
  }

  // ---------------------------------------------------------------------------
  // Primary Stream API
  // ---------------------------------------------------------------------------

  /// Broadcast stream of speech playback lifecycle state transitions.
  Stream<TtsState> get onStateChanged => _platform.onStateChanged;

  /// Broadcast stream of `synthesizeToFile` lifecycle state transitions.
  Stream<TtsSynthState> get onSynthStateChanged =>
      _platform.onSynthStateChanged;

  /// Broadcast stream of word-level progress events while speaking.
  Stream<TtsProgress> get onProgress => _platform.onProgress;

  /// Broadcast stream of speech and synthesis errors.
  Stream<TtsError> get onError => _platform.onError;

  /// Broadcast stream of pending queue length updates.
  Stream<int> get onQueueLengthChanged => _queueController.onQueueLengthChanged;

  // ---------------------------------------------------------------------------
  // Cross-Platform Queue API
  // ---------------------------------------------------------------------------

  /// Number of pending items waiting in the cross-platform queue.
  int get queueLength => _queueController.length;

  /// Whether the cross-platform queue is actively speaking or draining items.
  bool get isQueueProcessing => _queueController.isProcessing;

  /// Unmodifiable snapshot of pending items in the cross-platform queue.
  List<TtsQueueItem> get pendingQueueItems => _queueController.pendingItems;

  /// Enqueues [text] (or SSML when [isSsml] is `true`) for sequential playback
  /// across all platforms.
  Future<void> enqueue(
    String text, {
    bool isSsml = false,
    bool focus = false,
  }) =>
      _queueController.enqueue(text, isSsml: isSsml, focus: focus);

  /// Enqueues multiple [texts] in FIFO order for sequential playback.
  Future<void> enqueueAll(
    Iterable<String> texts, {
    bool isSsml = false,
    bool focus = false,
  }) =>
      _queueController.enqueueAll(texts, isSsml: isSsml, focus: focus);

  /// Clears all pending queued items. Pass [stopCurrent] as `true` to also
  /// stop the currently playing utterance.
  Future<void> clearQueue({bool stopCurrent = false}) =>
      _queueController.clear(stopCurrent: stopCurrent);

  // ---------------------------------------------------------------------------
  // Core TTS Methods
  // ---------------------------------------------------------------------------

  /// Releases subscriptions, legacy handlers, and queue state for this instance.
  ///
  /// Safe to call multiple times.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    startHandler = null;
    completionHandler = null;
    pauseHandler = null;
    continueHandler = null;
    cancelHandler = null;
    progressHandler = null;
    errorHandler = null;

    _stateSub?.cancel();
    _stateSub = null;
    _synthStateSub?.cancel();
    _synthStateSub = null;
    _progressSub?.cancel();
    _progressSub = null;
    _errorSub?.cancel();
    _errorSub = null;
    _queueController.dispose();
  }

  /// Sets whether [speak] completes when the utterance finishes.
  Future<bool> awaitSpeakCompletion(bool awaitCompletion) =>
      _platform.awaitSpeakCompletion(awaitCompletion);

  /// Sets whether [synthesizeToFile] completes when file synthesis finishes.
  /// ***Android, iOS, macOS, and Windows supported***
  Future<bool> awaitSynthCompletion(bool awaitCompletion) =>
      _platform.awaitSynthCompletion(awaitCompletion);

  /// Speaks plain [text].
  Future<bool> speak(String text, {bool focus = false}) =>
      _platform.speak(text, focus: focus);

  /// Speaks [ssml] markup natively on iOS 16+, macOS 13+, Windows, and Linux,
  /// falling back to tag-stripped plain text on Android, Web, and older Apple OS versions.
  Future<bool> speakSsml(String ssml, {bool focus = false}) =>
      _platform.speakSsml(ssml, focus: focus);

  /// Pauses current speech playback.
  Future<bool> pause() => _platform.pause();

  /// Stops current speech playback and clears any active cross-platform queue.
  Future<bool> stop() {
    _queueController.cancelForExternalStop();
    return _platform.stop();
  }

  /// Returns the maximum speech input length on Android, or `null` if unsupported.
  Future<int?> get getMaxSpeechInputLength =>
      _platform.getMaxSpeechInputLength();

  /// Synthesizes [text] to an audio file at [fileName].
  /// ***Android, iOS, macOS, and Windows supported***
  Future<bool> synthesizeToFile(
    String text,
    String fileName, [
    bool isFullPath = false,
  ]) =>
      _platform.synthesizeToFile(text, fileName, isFullPath: isFullPath);

  /// Sets the speaking language (BCP-47 tag, e.g. `en-US`, `tr-TR`).
  Future<bool> setLanguage(String language) => _platform.setLanguage(language);

  /// Sets speech rate (typically `0.0` slowest to `1.0` fastest; see [getSpeechRateValidRange]).
  Future<bool> setSpeechRate(double rate) => _platform.setSpeechRate(rate);

  /// Sets playback volume (`0.0` silent to `1.0` loudest).
  Future<bool> setVolume(double volume) => _platform.setVolume(volume);

  /// Sets playback pitch (`1.0` default, typically `0.5` to `2.0`).
  Future<bool> setPitch(double pitch) => _platform.setPitch(pitch);

  /// Sets shared audio session instance (iOS only).
  Future<bool> setSharedInstance(bool sharedSession) =>
      _platform.setSharedInstance(sharedSession);

  /// Controls whether the shared audio session auto-stops (iOS and macOS).
  Future<bool> autoStopSharedSession(bool autoStop) =>
      _platform.autoStopSharedSession(autoStop);

  /// Sets iOS AVAudioSession category, options, and mode (iOS only).
  Future<void> setIosAudioCategory(
    IosTextToSpeechAudioCategory category,
    List<IosTextToSpeechAudioCategoryOptions> options, [
    IosTextToSpeechAudioMode mode = IosTextToSpeechAudioMode.defaultMode,
  ]) =>
      _platform.setIosAudioCategory(category, options, mode);

  /// Sets the TTS engine package name (Android only).
  Future<bool> setEngine(String engine) => _platform.setEngine(engine);

  /// Sets the active TTS voice.
  Future<bool> setVoice(TtsVoice voice) => _platform.setVoice(voice);

  /// Resets the platform voice to the system default.
  Future<bool> clearVoice() => _platform.clearVoice();

  /// Returns available language tags.
  Future<List<String>> get getLanguages => _platform.getLanguages();

  /// Returns installed TTS engine package names (Android only).
  Future<List<String>> get getEngines => _platform.getEngines();

  /// Returns the default TTS engine package name (Android only).
  Future<String?> get getDefaultEngine => _platform.getDefaultEngine();

  /// Returns the default voice if available (Android only).
  Future<TtsVoice?> get getDefaultVoice => _platform.getDefaultVoice();

  /// Returns available voices as strongly-typed [TtsVoice] models.
  Future<List<TtsVoice>> get getVoices => _platform.getVoices();

  /// Returns whether [language] is available on the device.
  Future<bool> isLanguageAvailable(String language) =>
      _platform.isLanguageAvailable(language);

  /// Returns whether [language] is installed locally (Android only).
  Future<bool> isLanguageInstalled(String language) =>
      _platform.isLanguageInstalled(language);

  /// Returns installation status for each language in [languages] (Android only).
  Future<Map<String, bool>> areLanguagesInstalled(List<String> languages) =>
      _platform.areLanguagesInstalled(languages);

  /// Returns valid min/normal/max speech rate values for the current platform.
  Future<SpeechRateValidRange> get getSpeechRateValidRange =>
      _platform.getSpeechRateValidRange();

  /// Sets silence duration in milliseconds before speaking (Android only).
  Future<bool> setSilence(int timems) => _platform.setSilence(timems);

  /// Sets native Android queue mode (`0` = QUEUE_FLUSH, `1` = QUEUE_ADD).
  Future<bool> setQueueMode(int queueMode) => _platform.setQueueMode(queueMode);

  /// Configures Android audio attributes for navigation guidance.
  Future<void> setAudioAttributesForNavigation() =>
      _platform.setAudioAttributesForNavigation();

  // ---------------------------------------------------------------------------
  // Deprecated Legacy Callback Bridge (kept for v5.x migration)
  // ---------------------------------------------------------------------------

  @Deprecated('Listen to onStateChanged (TtsState.playing) instead.')
  void setStartHandler(VoidCallback callback) {
    startHandler = callback;
  }

  @Deprecated('Listen to onStateChanged (TtsState.stopped) instead.')
  void setCompletionHandler(VoidCallback callback) {
    completionHandler = callback;
  }

  @Deprecated('Listen to onStateChanged (TtsState.continued) instead.')
  void setContinueHandler(VoidCallback callback) {
    continueHandler = callback;
  }

  @Deprecated('Listen to onStateChanged (TtsState.paused) instead.')
  void setPauseHandler(VoidCallback callback) {
    pauseHandler = callback;
  }

  @Deprecated('Listen to onStateChanged (TtsState.cancelled) instead.')
  void setCancelHandler(VoidCallback callback) {
    cancelHandler = callback;
  }

  @Deprecated('Listen to onProgress stream instead.')
  // ignore: deprecated_member_use_from_same_package
  void setProgressHandler(ProgressHandler callback) {
    progressHandler = callback;
  }

  @Deprecated('Listen to onError stream instead.')
  // ignore: deprecated_member_use_from_same_package
  void setErrorHandler(ErrorHandler handler) {
    errorHandler = handler;
  }
}
