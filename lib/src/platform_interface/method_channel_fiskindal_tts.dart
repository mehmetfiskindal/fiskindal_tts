import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart'
    show debugPrint, kIsWeb, visibleForTesting;
import 'package:flutter/services.dart';

import '../models/tts_enums.dart';
import '../models/tts_events.dart';
import '../models/tts_voice.dart';
import '../utils/ssml_utils.dart';
import 'fiskindal_tts_platform.dart';

/// Default [MethodChannel]-based implementation of [FiskindalTtsPlatform].
class MethodChannelFiskindalTts extends FiskindalTtsPlatform {
  MethodChannelFiskindalTts({MethodChannel? channel})
      : methodChannel = channel ?? const MethodChannel(channelName) {
    methodChannel.setMethodCallHandler(handlePlatformCall);
  }

  static const String channelName = 'com.fiskindal.fiskindal_tts';

  @visibleForTesting
  final MethodChannel methodChannel;

  final StreamController<TtsState> _stateController =
      StreamController<TtsState>.broadcast();
  final StreamController<TtsSynthState> _synthStateController =
      StreamController<TtsSynthState>.broadcast();
  final StreamController<TtsProgress> _progressController =
      StreamController<TtsProgress>.broadcast();
  final StreamController<TtsError> _errorController =
      StreamController<TtsError>.broadcast();

  @override
  Stream<TtsState> get onStateChanged => _stateController.stream;

  @override
  Stream<TtsSynthState> get onSynthStateChanged => _synthStateController.stream;

  @override
  Stream<TtsProgress> get onProgress => _progressController.stream;

  @override
  Stream<TtsError> get onError => _errorController.stream;

  static bool _toBool(Object? value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      final String lower = value.toLowerCase();
      return lower == 'true' || lower == '1';
    }
    return false;
  }

  static List<String> _toStringList(Object? value) {
    if (value is List<Object?>) {
      return value
          .where((Object? e) => e != null)
          .map((Object? e) => e.toString())
          .toList(growable: false);
    }
    return const <String>[];
  }

  static List<TtsVoice> _toVoiceList(Object? value) {
    if (value is List<Object?>) {
      final List<TtsVoice> voices = <TtsVoice>[];
      for (final Object? entry in value) {
        if (entry is Map<Object?, Object?>) {
          voices.add(TtsVoice.fromMap(entry));
        }
      }
      return List<TtsVoice>.unmodifiable(voices);
    }
    return const <TtsVoice>[];
  }

  @visibleForTesting
  Future<void> handlePlatformCall(MethodCall call) async {
    switch (call.method) {
      case 'speak.onStart':
        _stateController.add(TtsState.playing);
        break;
      case 'speak.onComplete':
        _stateController.add(TtsState.stopped);
        break;
      case 'speak.onPause':
        _stateController.add(TtsState.paused);
        break;
      case 'speak.onContinue':
        _stateController.add(TtsState.continued);
        break;
      case 'speak.onCancel':
        _stateController.add(TtsState.cancelled);
        break;
      case 'speak.onError':
        _errorController.add(TtsError(
          message: call.arguments?.toString() ?? 'Unknown error',
          isSynth: false,
        ));
        break;
      case 'speak.onProgress':
        if (call.arguments is Map<Object?, Object?>) {
          final Map<Object?, Object?> args =
              call.arguments as Map<Object?, Object?>;
          final Object? textVal = args['text'];
          final Object? wordVal = args['word'];
          final int? start = int.tryParse(args['start']?.toString() ?? '');
          final int? end = int.tryParse(args['end']?.toString() ?? '');
          if (textVal != null &&
              wordVal != null &&
              start != null &&
              end != null) {
            _progressController.add(TtsProgress(
              text: textVal.toString(),
              start: start,
              end: end,
              word: wordVal.toString(),
            ));
          }
        }
        break;
      case 'synth.onStart':
        _synthStateController.add(TtsSynthState.started);
        break;
      case 'synth.onComplete':
        _synthStateController.add(TtsSynthState.completed);
        break;
      case 'synth.onError':
        _errorController.add(TtsError(
          message: call.arguments?.toString() ?? 'Unknown synthesis error',
          isSynth: true,
        ));
        break;
      default:
        debugPrint('Unknown method ${call.method}');
    }
  }

  @override
  Future<bool> awaitSpeakCompletion(bool awaitCompletion) async =>
      _toBool(await methodChannel.invokeMethod<Object?>(
          'awaitSpeakCompletion', awaitCompletion));

  @override
  Future<bool> awaitSynthCompletion(bool awaitCompletion) async =>
      _toBool(await methodChannel.invokeMethod<Object?>(
          'awaitSynthCompletion', awaitCompletion));

  @override
  Future<bool> speak(String text, {bool focus = false}) async {
    if (!kIsWeb && Platform.isAndroid) {
      return _toBool(await methodChannel.invokeMethod<Object?>(
        'speak',
        <String, Object>{
          'text': text,
          'focus': focus,
        },
      ));
    }
    return _toBool(await methodChannel.invokeMethod<Object?>('speak', text));
  }

  @override
  Future<bool> speakSsml(String ssml, {bool focus = false}) async {
    if (!kIsWeb && Platform.isAndroid) {
      final String plainText = SsmlUtils.stripTags(ssml);
      return _toBool(await methodChannel.invokeMethod<Object?>(
        'speakSsml',
        <String, Object>{
          'text': plainText,
          'focus': focus,
        },
      ));
    }
    return _toBool(
        await methodChannel.invokeMethod<Object?>('speakSsml', ssml));
  }

  @override
  Future<bool> pause() async =>
      _toBool(await methodChannel.invokeMethod<Object?>('pause'));

  @override
  Future<bool> stop() async =>
      _toBool(await methodChannel.invokeMethod<Object?>('stop'));

  @override
  Future<int?> getMaxSpeechInputLength() async =>
      await methodChannel.invokeMethod<int?>('getMaxSpeechInputLength');

  @override
  Future<bool> synthesizeToFile(
    String text,
    String fileName, {
    bool isFullPath = false,
  }) async =>
      _toBool(await methodChannel.invokeMethod<Object?>(
        'synthesizeToFile',
        <String, Object>{
          'text': text,
          'fileName': fileName,
          'isFullPath': isFullPath,
        },
      ));

  @override
  Future<bool> setLanguage(String language) async => _toBool(
      await methodChannel.invokeMethod<Object?>('setLanguage', language));

  @override
  Future<bool> setSpeechRate(double rate) async =>
      _toBool(await methodChannel.invokeMethod<Object?>('setSpeechRate', rate));

  @override
  Future<bool> setVolume(double volume) async =>
      _toBool(await methodChannel.invokeMethod<Object?>('setVolume', volume));

  @override
  Future<bool> setPitch(double pitch) async =>
      _toBool(await methodChannel.invokeMethod<Object?>('setPitch', pitch));

  @override
  Future<bool> setSharedInstance(bool sharedSession) async => _toBool(
      await methodChannel.invokeMethod<Object?>(
          'setSharedInstance', sharedSession));

  @override
  Future<bool> autoStopSharedSession(bool autoStop) async => _toBool(
      await methodChannel.invokeMethod<Object?>(
          'autoStopSharedSession', autoStop));

  @override
  Future<void> setIosAudioCategory(
    IosTextToSpeechAudioCategory category,
    List<IosTextToSpeechAudioCategoryOptions> options, [
    IosTextToSpeechAudioMode mode = IosTextToSpeechAudioMode.defaultMode,
  ]) async {
    const Map<IosTextToSpeechAudioCategory, String> categoryToString =
        <IosTextToSpeechAudioCategory, String>{
      IosTextToSpeechAudioCategory.ambientSolo: iosAudioCategoryAmbientSolo,
      IosTextToSpeechAudioCategory.ambient: iosAudioCategoryAmbient,
      IosTextToSpeechAudioCategory.playback: iosAudioCategoryPlayback,
      IosTextToSpeechAudioCategory.playAndRecord:
          iosAudioCategoryPlaybackAndRecord,
    };
    const Map<IosTextToSpeechAudioCategoryOptions, String> optionsToString =
        <IosTextToSpeechAudioCategoryOptions, String>{
      IosTextToSpeechAudioCategoryOptions.mixWithOthers:
          iosAudioCategoryOptionsMixWithOthers,
      IosTextToSpeechAudioCategoryOptions.duckOthers:
          iosAudioCategoryOptionsDuckOthers,
      IosTextToSpeechAudioCategoryOptions.interruptSpokenAudioAndMixWithOthers:
          iosAudioCategoryOptionsInterruptSpokenAudioAndMixWithOthers,
      IosTextToSpeechAudioCategoryOptions.allowBluetooth:
          iosAudioCategoryOptionsAllowBluetooth,
      IosTextToSpeechAudioCategoryOptions.allowBluetoothA2DP:
          iosAudioCategoryOptionsAllowBluetoothA2DP,
      IosTextToSpeechAudioCategoryOptions.allowAirPlay:
          iosAudioCategoryOptionsAllowAirPlay,
      IosTextToSpeechAudioCategoryOptions.defaultToSpeaker:
          iosAudioCategoryOptionsDefaultToSpeaker,
    };
    const Map<IosTextToSpeechAudioMode, String> modeToString =
        <IosTextToSpeechAudioMode, String>{
      IosTextToSpeechAudioMode.defaultMode: iosAudioModeDefault,
      IosTextToSpeechAudioMode.gameChat: iosAudioModeGameChat,
      IosTextToSpeechAudioMode.measurement: iosAudioModeMeasurement,
      IosTextToSpeechAudioMode.moviePlayback: iosAudioModeMoviePlayback,
      IosTextToSpeechAudioMode.spokenAudio: iosAudioModeSpokenAudio,
      IosTextToSpeechAudioMode.videoChat: iosAudioModeVideoChat,
      IosTextToSpeechAudioMode.videoRecording: iosAudioModeVideoRecording,
      IosTextToSpeechAudioMode.voiceChat: iosAudioModeVoiceChat,
      IosTextToSpeechAudioMode.voicePrompt: iosAudioModeVoicePrompt,
    };
    if (kIsWeb || !Platform.isIOS) return;
    try {
      await methodChannel.invokeMethod<Object?>(
        'setIosAudioCategory',
        <String, Object?>{
          iosAudioCategoryKey: categoryToString[category],
          iosAudioCategoryOptionsKey:
              options.map((IosTextToSpeechAudioCategoryOptions o) => optionsToString[o]).toList(),
          iosAudioModeKey: modeToString[mode],
        },
      );
    } on PlatformException catch (e) {
      debugPrint(
          'setIosAudioCategory error, category: $category, mode: $mode, error: ${e.message}');
    }
  }

  @override
  Future<bool> setEngine(String engine) async =>
      _toBool(await methodChannel.invokeMethod<Object?>('setEngine', engine));

  @override
  Future<bool> setVoice(TtsVoice voice) async => _toBool(
      await methodChannel.invokeMethod<Object?>(
          'setVoice', voice.toPlatformMap()));

  @override
  Future<bool> clearVoice() async =>
      _toBool(await methodChannel.invokeMethod<Object?>('clearVoice'));

  @override
  Future<List<String>> getLanguages() async =>
      _toStringList(await methodChannel.invokeMethod<Object?>('getLanguages'));

  @override
  Future<List<String>> getEngines() async =>
      _toStringList(await methodChannel.invokeMethod<Object?>('getEngines'));

  @override
  Future<String?> getDefaultEngine() async {
    final Object? result =
        await methodChannel.invokeMethod<Object?>('getDefaultEngine');
    return result?.toString();
  }

  @override
  Future<TtsVoice?> getDefaultVoice() async {
    final Object? result =
        await methodChannel.invokeMethod<Object?>('getDefaultVoice');
    if (result is Map<Object?, Object?>) {
      return TtsVoice.fromMap(result);
    }
    return null;
  }

  @override
  Future<List<TtsVoice>> getVoices() async =>
      _toVoiceList(await methodChannel.invokeMethod<Object?>('getVoices'));

  @override
  Future<bool> isLanguageAvailable(String language) async => _toBool(
      await methodChannel.invokeMethod<Object?>(
          'isLanguageAvailable', language));

  @override
  Future<bool> isLanguageInstalled(String language) async => _toBool(
      await methodChannel.invokeMethod<Object?>(
          'isLanguageInstalled', language));

  @override
  Future<Map<String, bool>> areLanguagesInstalled(
      List<String> languages) async {
    final Object? result = await methodChannel.invokeMethod<Object?>(
        'areLanguagesInstalled', languages);
    if (result is Map<Object?, Object?>) {
      final Map<String, bool> map = <String, bool>{};
      result.forEach((Object? key, Object? value) {
        if (key != null) {
          map[key.toString()] = _toBool(value);
        }
      });
      return map;
    }
    return const <String, bool>{};
  }

  @override
  Future<SpeechRateValidRange> getSpeechRateValidRange() async {
    final Object? raw =
        await methodChannel.invokeMethod<Object?>('getSpeechRateValidRange');
    final Map<Object?, Object?> validRange = raw as Map<Object?, Object?>;
    final double min = double.parse(validRange['min'].toString());
    final double normal = double.parse(validRange['normal'].toString());
    final double max = double.parse(validRange['max'].toString());
    final String platformStr = validRange['platform'].toString();
    final TextToSpeechPlatform platform = TextToSpeechPlatform.values
        .firstWhere((TextToSpeechPlatform e) => e.name == platformStr);

    return SpeechRateValidRange(min, normal, max, platform);
  }

  @override
  Future<bool> setSilence(int timems) async =>
      _toBool(await methodChannel.invokeMethod<Object?>('setSilence', timems));

  @override
  Future<bool> setQueueMode(int queueMode) async => _toBool(
      await methodChannel.invokeMethod<Object?>('setQueueMode', queueMode));

  @override
  Future<void> setAudioAttributesForNavigation() async {
    await methodChannel.invokeMethod<Object?>(
        'setAudioAttributesForNavigation');
  }
}
