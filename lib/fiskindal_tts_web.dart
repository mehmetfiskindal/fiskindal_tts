import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_web_plugins/flutter_web_plugins.dart';

import 'interop_types.dart';
import 'src/models/tts_enums.dart';
import 'src/models/tts_events.dart';
import 'src/models/tts_voice.dart';
import 'src/platform_interface/fiskindal_tts_platform.dart';
import 'src/utils/ssml_utils.dart';

/// Backward-compatible alias for the Web plugin class.
typedef FlutterTtsPlugin = FiskindalTtsWeb;

/// Web implementation of [FiskindalTtsPlatform] backed by the browser's
/// Web Speech API (`window.speechSynthesis`).
class FiskindalTtsWeb extends FiskindalTtsPlatform {
  FiskindalTtsWeb() {
    try {
      utterance = SpeechSynthesisUtterance();
      _attachVoiceChangeListener();
      _attachUtteranceListeners(utterance, _speechGeneration);
      supported = true;
    } catch (e) {
      debugPrint(
          'Initialization of TTS failed. Functions are disabled. Error: $e');
    }
  }

  static void registerWith(Registrar registrar) {
    FiskindalTtsPlatform.instance = FiskindalTtsWeb();
  }

  final StreamController<TtsState> _stateController =
      StreamController<TtsState>.broadcast();
  final StreamController<TtsSynthState> _synthStateController =
      StreamController<TtsSynthState>.broadcast();
  final StreamController<TtsProgress> _progressController =
      StreamController<TtsProgress>.broadcast();
  final StreamController<TtsError> _errorController =
      StreamController<TtsError>.broadcast();

  bool _awaitSpeakCompletion = false;
  TtsState ttsState = TtsState.stopped;
  Completer<bool>? _speechCompleter;

  late SpeechSynthesisUtterance utterance;
  int _speechGeneration = 0;
  List<SpeechSynthesisVoice> voices = <SpeechSynthesisVoice>[];
  List<String> languages = <String>[];
  Timer? _keepAliveTimer;
  bool supported = false;

  @override
  Stream<TtsState> get onStateChanged => _stateController.stream;

  @override
  Stream<TtsSynthState> get onSynthStateChanged => _synthStateController.stream;

  @override
  Stream<TtsProgress> get onProgress => _progressController.stream;

  @override
  Stream<TtsError> get onError => _errorController.stream;

  bool get isPlaying => ttsState == TtsState.playing;
  bool get isStopped => ttsState == TtsState.stopped;
  bool get isPaused => ttsState == TtsState.paused;
  bool get isContinued => ttsState == TtsState.continued;

  void _completeSpeechCompleter(bool value) {
    final Completer<bool>? completer = _speechCompleter;
    _speechCompleter = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete(value);
    }
  }

  void _attachVoiceChangeListener() {
    synth.onVoicesChanged = (JSAny e) {
      _refreshVoices();
      _refreshLanguages();
    }.toJS;
  }

  SpeechSynthesisUtterance _createNextUtterance(String text) {
    final SpeechSynthesisUtterance next = SpeechSynthesisUtterance()
      ..lang = utterance.lang
      ..rate = utterance.rate
      ..volume = utterance.volume
      ..pitch = utterance.pitch
      ..voice = utterance.voice
      ..text = text;
    _speechGeneration++;
    _attachUtteranceListeners(next, _speechGeneration);
    utterance = next;
    return next;
  }

  void _attachUtteranceListeners(
      SpeechSynthesisUtterance target, int generation) {
    target.onStart = (JSAny e) {
      if (generation != _speechGeneration) return;
      ttsState = TtsState.playing;
      _stateController.add(TtsState.playing);
      final bool isLocal = target.voice?.isLocalService ?? false;
      _keepAliveTimer?.cancel();
      if (!isLocal) {
        _keepAliveTimer =
            Timer.periodic(const Duration(seconds: 14), (Timer timer) {
          if (generation == _speechGeneration && ttsState == TtsState.playing) {
            synth.pause();
            synth.resume();
          } else {
            timer.cancel();
          }
        });
      }
    }.toJS;

    target.onEnd = (JSAny e) {
      if (generation != _speechGeneration) return;
      ttsState = TtsState.stopped;
      _completeSpeechCompleter(true);
      _keepAliveTimer?.cancel();
      _stateController.add(TtsState.stopped);
    }.toJS;

    target.onPause = (JSAny e) {
      if (generation != _speechGeneration) return;
      ttsState = TtsState.paused;
      _stateController.add(TtsState.paused);
    }.toJS;

    target.onResume = (JSAny e) {
      if (generation != _speechGeneration) return;
      ttsState = TtsState.continued;
      _stateController.add(TtsState.continued);
    }.toJS;

    target.onError = (JSObject event) {
      if (generation != _speechGeneration) return;
      ttsState = TtsState.stopped;
      _completeSpeechCompleter(false);
      _keepAliveTimer?.cancel();
      _errorController.add(TtsError(
        message: event['error']?.dartify()?.toString() ?? 'speech_error',
      ));
    }.toJS;

    target.onBoundary = (JSObject event) {
      if (generation != _speechGeneration) return;
      final JSAny? charIndexJs = event['charIndex'];
      final JSAny? nameJs = event['name'];
      if (charIndexJs == null || nameJs == null) return;
      final int charIndex = (charIndexJs as JSNumber).toDartInt;
      final String name = (nameJs as JSString).toDart;
      if (name == 'sentence') return;
      final String text = target.text;
      int endIndex = charIndex;
      while (endIndex < text.length &&
          !RegExp(r'[\s,.!?]').hasMatch(text[endIndex])) {
        endIndex++;
      }
      final String word = text.substring(charIndex, endIndex);
      _progressController.add(TtsProgress(
        text: text,
        start: charIndex,
        end: endIndex,
        word: word,
      ));
    }.toJS;
  }

  @override
  Future<bool> awaitSpeakCompletion(bool awaitCompletion) async {
    if (!supported) return false;
    _awaitSpeakCompletion = awaitCompletion;
    return true;
  }

  @override
  Future<bool> awaitSynthCompletion(bool awaitCompletion) async => false;

  @override
  Future<bool> speak(String text, {bool focus = false}) async {
    if (!supported || text.isEmpty) return false;
    if (isPlaying || isContinued) return false;
    if (isPaused) {
      if (utterance.text == text) {
        final Completer<bool>? resumeCompleter = _awaitSpeakCompletion
            ? (_speechCompleter ??= Completer<bool>())
            : null;
        synth.resume();
        if (resumeCompleter != null) {
          return resumeCompleter.future;
        }
        return true;
      }
      _completeSpeechCompleter(false);
      _keepAliveTimer?.cancel();
      synth.cancel();
      ttsState = TtsState.stopped;
    }
    final Completer<bool>? completer =
        _awaitSpeakCompletion ? Completer<bool>() : null;
    _speechCompleter = completer;
    final SpeechSynthesisUtterance nextUtterance = _createNextUtterance(text);
    synth.speak(nextUtterance);
    if (completer != null) {
      return completer.future;
    }
    return true;
  }

  @override
  Future<bool> speakSsml(String ssml, {bool focus = false}) async {
    final String plainText = SsmlUtils.stripTags(ssml);
    return speak(plainText, focus: focus);
  }

  @override
  Future<bool> stop() async {
    if (!supported) return false;
    _speechGeneration++;
    if (ttsState != TtsState.stopped) {
      synth.cancel();
      ttsState = TtsState.stopped;
      _stateController.add(TtsState.cancelled);
    }
    _completeSpeechCompleter(false);
    _keepAliveTimer?.cancel();
    return true;
  }

  @override
  Future<bool> pause() async {
    if (!supported) return false;
    if (ttsState == TtsState.playing || ttsState == TtsState.continued) {
      synth.pause();
    }
    return true;
  }

  @override
  Future<bool> setLanguage(String language) async {
    if (!supported) return false;
    final Iterable<SpeechSynthesisVoice> targetList =
        synth.getVoices().toDart.where((SpeechSynthesisVoice e) {
      return e.lang.toLowerCase().startsWith(language.toLowerCase());
    });
    if (targetList.isNotEmpty) {
      utterance.voice = targetList.first;
      utterance.lang = targetList.first.lang;
    }
    return true;
  }

  @override
  Future<bool> setSpeechRate(double rate) async {
    if (!supported) return false;
    utterance.rate = rate;
    return true;
  }

  @override
  Future<bool> setVolume(double volume) async {
    if (!supported) return false;
    utterance.volume = volume;
    return true;
  }

  @override
  Future<bool> setPitch(double pitch) async {
    if (!supported) return false;
    utterance.pitch = pitch;
    return true;
  }

  @override
  Future<bool> setVoice(TtsVoice voice) async {
    if (!supported) return false;
    final List<SpeechSynthesisVoice> tmpVoices = synth.getVoices().toDart;
    final Iterable<SpeechSynthesisVoice> targetList =
        tmpVoices.where((SpeechSynthesisVoice e) {
      return voice.name == e.name && voice.locale == e.lang;
    });
    if (targetList.isNotEmpty) {
      utterance.voice = targetList.first;
      utterance.lang = targetList.first.lang;
      return true;
    }
    return false;
  }

  @override
  Future<bool> clearVoice() async {
    if (!supported) return false;
    utterance.voice = null;
    return true;
  }

  @override
  Future<List<String>> getLanguages() async {
    if (!supported) return const <String>[];
    if (voices.isEmpty) _refreshVoices();
    if (languages.isEmpty) _refreshLanguages();
    return List<String>.unmodifiable(languages);
  }

  @override
  Future<List<TtsVoice>> getVoices() async {
    if (!supported) return const <TtsVoice>[];
    _refreshVoices();
    return voices
        .map((SpeechSynthesisVoice e) =>
            TtsVoice(name: e.name, locale: e.lang))
        .toList(growable: false);
  }

  @override
  Future<bool> isLanguageAvailable(String language) async {
    if (!supported || language.isEmpty) return false;
    if (voices.isEmpty) _refreshVoices();
    if (languages.isEmpty) _refreshLanguages();
    for (String lang in languages) {
      if (!language.contains('-')) {
        lang = lang.split('-').first;
      }
      if (lang.toLowerCase() == language.toLowerCase()) return true;
    }
    return false;
  }

  @override
  Future<SpeechRateValidRange> getSpeechRateValidRange() async =>
      const SpeechRateValidRange(0.1, 1.0, 10.0, TextToSpeechPlatform.web);

  @override
  Future<int?> getMaxSpeechInputLength() async => null;

  @override
  Future<bool> synthesizeToFile(
    String text,
    String fileName, {
    bool isFullPath = false,
  }) async =>
      false;

  @override
  Future<bool> setSharedInstance(bool sharedSession) async => false;

  @override
  Future<bool> autoStopSharedSession(bool autoStop) async => false;

  @override
  Future<void> setIosAudioCategory(
    IosTextToSpeechAudioCategory category,
    List<IosTextToSpeechAudioCategoryOptions> options, [
    IosTextToSpeechAudioMode mode = IosTextToSpeechAudioMode.defaultMode,
  ]) async {}

  @override
  Future<bool> setEngine(String engine) async => false;

  @override
  Future<List<String>> getEngines() async => const <String>[];

  @override
  Future<String?> getDefaultEngine() async => null;

  @override
  Future<TtsVoice?> getDefaultVoice() async => null;

  @override
  Future<bool> isLanguageInstalled(String language) async => false;

  @override
  Future<Map<String, bool>> areLanguagesInstalled(
          List<String> languages) async =>
      const <String, bool>{};

  @override
  Future<bool> setSilence(int timems) async => false;

  @override
  Future<bool> setQueueMode(int queueMode) async => false;

  @override
  Future<void> setAudioAttributesForNavigation() async {}

  void _refreshVoices() {
    voices = synth.getVoices().toDart;
  }

  void _refreshLanguages() {
    final Set<String> langs = <String>{};
    for (final SpeechSynthesisVoice v in voices) {
      langs.add(v.lang);
    }
    languages = langs.toList();
  }
}
