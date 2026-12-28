import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';
import 'package:flutter_web_plugins/flutter_web_plugins.dart';

import 'interop_types.dart';

enum TtsState { playing, stopped, paused, continued }

class FlutterTtsPlugin {
  static const String platformChannel = "com.fiskindal.fiskindal_tts";
  static late MethodChannel channel;
  bool awaitSpeakCompletion = false;

  TtsState ttsState = TtsState.stopped;

  Completer<int>? _speechCompleter;

  void _completeSpeechCompleter(int value) {
    final Completer<int>? completer = _speechCompleter;
    _speechCompleter = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete(value);
    }
  }

  bool get isPlaying => ttsState == TtsState.playing;

  bool get isStopped => ttsState == TtsState.stopped;

  bool get isPaused => ttsState == TtsState.paused;

  bool get isContinued => ttsState == TtsState.continued;

  static void registerWith(Registrar registrar) {
    channel =
        MethodChannel(platformChannel, const StandardMethodCodec(), registrar);
    final instance = FlutterTtsPlugin();
    channel.setMethodCallHandler(instance.handleMethodCall);
  }

  late SpeechSynthesisUtterance utterance;
  int _speechGeneration = 0;
  List<SpeechSynthesisVoice> voices = [];
  List<String> languages = [];
  Timer? t;
  bool supported = false;

  FlutterTtsPlugin() {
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

  void _attachVoiceChangeListener() {
    synth.onVoicesChanged = (JSAny e) {
      _setVoices();
      _setLanguages();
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
      channel.invokeMethod("speak.onStart", null);
      var bLocal = (target.voice?.isLocalService ?? false);
      t?.cancel();
      if (!bLocal) {
        t = Timer.periodic(Duration(seconds: 14), (timer) {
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
      _completeSpeechCompleter(1);
      t?.cancel();
      channel.invokeMethod("speak.onComplete", null);
    }.toJS;

    target.onPause = (JSAny e) {
      if (generation != _speechGeneration) return;
      ttsState = TtsState.paused;
      channel.invokeMethod("speak.onPause", null);
    }.toJS;

    target.onResume = (JSAny e) {
      if (generation != _speechGeneration) return;
      ttsState = TtsState.continued;
      channel.invokeMethod("speak.onContinue", null);
    }.toJS;

    target.onError = (JSObject event) {
      if (generation != _speechGeneration) return;
      ttsState = TtsState.stopped;
      _completeSpeechCompleter(0);
      t?.cancel();
      channel.invokeMethod("speak.onError", event["error"]?.dartify());
    }.toJS;

    target.onBoundary = (JSObject event) {
      if (generation != _speechGeneration) return;
      final charIndexJs = event['charIndex'];
      final nameJs = event['name'];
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
      final Map<String, dynamic> progressArgs = {
        'text': text,
        'start': charIndex,
        'end': endIndex,
        'word': word
      };
      channel.invokeMethod("speak.onProgress", progressArgs);
    }.toJS;
  }

  Future<dynamic> handleMethodCall(MethodCall call) async {
    if (!supported) return;
    switch (call.method) {
      case 'speak':
        final String? text = call.arguments as String?;
        if (text == null || text.isEmpty) {
          return 0;
        }
        if (isPlaying || isContinued) {
          return 0;
        }
        if (isPaused) {
          if (utterance.text == text) {
            final Completer<int>? resumeCompleter = awaitSpeakCompletion
                ? (_speechCompleter ??= Completer<int>())
                : null;
            synth.resume();
            if (resumeCompleter != null) {
              return resumeCompleter.future;
            }
            return 1;
          }
          _completeSpeechCompleter(0);
          t?.cancel();
          synth.cancel();
          ttsState = TtsState.stopped;
        }
        final Completer<int>? completer =
            awaitSpeakCompletion ? Completer<int>() : null;
        _speechCompleter = completer;
        final SpeechSynthesisUtterance nextUtterance = _createNextUtterance(text);
        synth.speak(nextUtterance);
        if (completer != null) {
          return completer.future;
        }
        return 1;
      case 'awaitSpeakCompletion':
        awaitSpeakCompletion = (call.arguments as bool?) ?? false;
        return 1;
      case 'stop':
        _stop();
        return 1;
      case 'pause':
        _pause();
        return 1;
      case 'setLanguage':
        final language = call.arguments as String;
        _setLanguage(language);
        return 1;
      case 'getLanguages':
        return _getLanguages();
      case 'getVoices':
        return getVoices();
      case 'setVoice':
        final tmpVoiceMap =
            Map<String, String>.from(call.arguments as Map<dynamic, dynamic>);
        return _setVoice(tmpVoiceMap);
      case 'clearVoice':
        utterance.voice = null;
        return 1;
      case 'setSpeechRate':
        final rate = call.arguments as double;
        _setRate(rate);
        return 1;
      case 'setVolume':
        final volume = call.arguments as double;
        _setVolume(volume);
        return 1;
      case 'setPitch':
        final pitch = call.arguments as double;
        _setPitch(pitch);
        return 1;
      case 'isLanguageAvailable':
        final lang = call.arguments as String;
        return _isLanguageAvailable(lang);
      case 'getSpeechRateValidRange':
        return <String, String>{
          'min': '0.1',
          'normal': '1.0',
          'max': '10.0',
          'platform': 'web',
        };
      default:
        throw PlatformException(
            code: 'Unimplemented',
            details: "The fiskindal_tts plugin for web doesn't implement "
                "the method '${call.method}'");
    }
  }

  void _stop() {
    _speechGeneration++;
    if (ttsState != TtsState.stopped) {
      synth.cancel();
      ttsState = TtsState.stopped;
    }
    _completeSpeechCompleter(0);
    t?.cancel();
  }

  void _pause() {
    if (ttsState == TtsState.playing || ttsState == TtsState.continued) {
      synth.pause();
    }
  }

  void _setRate(double rate) => utterance.rate = rate;
  void _setVolume(double volume) => utterance.volume = volume;
  void _setPitch(double pitch) => utterance.pitch = pitch;
  void _setLanguage(String language) {
    var targetList = synth.getVoices().toDart.where((e) {
      return e.lang.toLowerCase().startsWith(language.toLowerCase());
    });
    if (targetList.isNotEmpty) {
      utterance.voice = targetList.first;
      utterance.lang = targetList.first.lang;
    }
  }

  int _setVoice(Map<String?, String?> voice) {
    var tmpVoices = synth.getVoices().toDart;
    var targetList = tmpVoices.where((e) {
      return voice["name"] == e.name && voice["locale"] == e.lang;
    });
    if (targetList.isNotEmpty) {
      utterance.voice = targetList.first;
      utterance.lang = targetList.first.lang;
      return 1;
    }
    return 0;
  }

  bool _isLanguageAvailable(String? language) {
    if (language == null || language.isEmpty) return false;
    if (voices.isEmpty) _setVoices();
    if (languages.isEmpty) _setLanguages();
    for (var lang in languages) {
      if (!language.contains('-')) {
        lang = lang.split('-').first;
      }
      if (lang.toLowerCase() == language.toLowerCase()) return true;
    }
    return false;
  }

  List<String?>? _getLanguages() {
    if (voices.isEmpty) _setVoices();
    if (languages.isEmpty) _setLanguages();
    return languages;
  }

  void _setVoices() {
    voices = synth.getVoices().toDart;
  }

  Future<List<Map<String, String>>> getVoices() async {
    var tmpVoices = synth.getVoices().toDart;
    return tmpVoices
        .map((voice) => {"name": voice.name, "locale": voice.lang})
        .toList();
  }

  void _setLanguages() {
    var langs = <String>{};
    for (var v in voices) {
      langs.add(v.lang);
    }

    languages = langs.toList();
  }
}
