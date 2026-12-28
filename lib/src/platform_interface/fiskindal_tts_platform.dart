import 'dart:async';

import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import '../models/tts_enums.dart';
import '../models/tts_events.dart';
import '../models/tts_voice.dart';
import 'method_channel_fiskindal_tts.dart';

/// Platform interface for `fiskindal_tts`.
///
/// Platform-specific implementations should extend this class rather than
/// implement it, and register themselves by setting [FiskindalTtsPlatform.instance].
abstract class FiskindalTtsPlatform extends PlatformInterface {
  FiskindalTtsPlatform() : super(token: _token);

  static final Object _token = Object();

  static FiskindalTtsPlatform _instance = MethodChannelFiskindalTts();

  /// The default instance of [FiskindalTtsPlatform] to use.
  ///
  /// Defaults to [MethodChannelFiskindalTts].
  static FiskindalTtsPlatform get instance => _instance;

  /// Platform-specific plugins should set this with their own platform-specific
  /// class that extends [FiskindalTtsPlatform] when they register themselves.
  static set instance(FiskindalTtsPlatform instance) {
    PlatformInterface.verifyToken(instance, _token);
    _instance = instance;
  }

  /// Broadcast stream of speech playback lifecycle state transitions.
  Stream<TtsState> get onStateChanged {
    throw UnimplementedError('onStateChanged has not been implemented.');
  }

  /// Broadcast stream of `synthesizeToFile` lifecycle state transitions.
  Stream<TtsSynthState> get onSynthStateChanged {
    throw UnimplementedError('onSynthStateChanged has not been implemented.');
  }

  /// Broadcast stream of word-level progress events while speaking.
  Stream<TtsProgress> get onProgress {
    throw UnimplementedError('onProgress has not been implemented.');
  }

  /// Broadcast stream of speech and synthesis errors.
  Stream<TtsError> get onError {
    throw UnimplementedError('onError has not been implemented.');
  }

  Future<bool> awaitSpeakCompletion(bool awaitCompletion) {
    throw UnimplementedError('awaitSpeakCompletion() has not been implemented.');
  }

  Future<bool> awaitSynthCompletion(bool awaitCompletion) {
    throw UnimplementedError('awaitSynthCompletion() has not been implemented.');
  }

  Future<bool> speak(String text, {bool focus = false}) {
    throw UnimplementedError('speak() has not been implemented.');
  }

  Future<bool> speakSsml(String ssml, {bool focus = false}) {
    throw UnimplementedError('speakSsml() has not been implemented.');
  }

  Future<bool> pause() {
    throw UnimplementedError('pause() has not been implemented.');
  }

  Future<bool> stop() {
    throw UnimplementedError('stop() has not been implemented.');
  }

  Future<int?> getMaxSpeechInputLength() {
    throw UnimplementedError(
        'getMaxSpeechInputLength() has not been implemented.');
  }

  Future<bool> synthesizeToFile(
    String text,
    String fileName, {
    bool isFullPath = false,
  }) {
    throw UnimplementedError('synthesizeToFile() has not been implemented.');
  }

  Future<bool> setLanguage(String language) {
    throw UnimplementedError('setLanguage() has not been implemented.');
  }

  Future<bool> setSpeechRate(double rate) {
    throw UnimplementedError('setSpeechRate() has not been implemented.');
  }

  Future<bool> setVolume(double volume) {
    throw UnimplementedError('setVolume() has not been implemented.');
  }

  Future<bool> setPitch(double pitch) {
    throw UnimplementedError('setPitch() has not been implemented.');
  }

  Future<bool> setSharedInstance(bool sharedSession) {
    throw UnimplementedError('setSharedInstance() has not been implemented.');
  }

  Future<bool> autoStopSharedSession(bool autoStop) {
    throw UnimplementedError(
        'autoStopSharedSession() has not been implemented.');
  }

  Future<void> setIosAudioCategory(
    IosTextToSpeechAudioCategory category,
    List<IosTextToSpeechAudioCategoryOptions> options, [
    IosTextToSpeechAudioMode mode = IosTextToSpeechAudioMode.defaultMode,
  ]) {
    throw UnimplementedError('setIosAudioCategory() has not been implemented.');
  }

  Future<bool> setEngine(String engine) {
    throw UnimplementedError('setEngine() has not been implemented.');
  }

  Future<bool> setVoice(TtsVoice voice) {
    throw UnimplementedError('setVoice() has not been implemented.');
  }

  Future<bool> clearVoice() {
    throw UnimplementedError('clearVoice() has not been implemented.');
  }

  Future<List<String>> getLanguages() {
    throw UnimplementedError('getLanguages() has not been implemented.');
  }

  Future<List<String>> getEngines() {
    throw UnimplementedError('getEngines() has not been implemented.');
  }

  Future<String?> getDefaultEngine() {
    throw UnimplementedError('getDefaultEngine() has not been implemented.');
  }

  Future<TtsVoice?> getDefaultVoice() {
    throw UnimplementedError('getDefaultVoice() has not been implemented.');
  }

  Future<List<TtsVoice>> getVoices() {
    throw UnimplementedError('getVoices() has not been implemented.');
  }

  Future<bool> isLanguageAvailable(String language) {
    throw UnimplementedError('isLanguageAvailable() has not been implemented.');
  }

  Future<bool> isLanguageInstalled(String language) {
    throw UnimplementedError('isLanguageInstalled() has not been implemented.');
  }

  Future<Map<String, bool>> areLanguagesInstalled(List<String> languages) {
    throw UnimplementedError(
        'areLanguagesInstalled() has not been implemented.');
  }

  Future<SpeechRateValidRange> getSpeechRateValidRange() {
    throw UnimplementedError(
        'getSpeechRateValidRange() has not been implemented.');
  }

  Future<bool> setSilence(int timems) {
    throw UnimplementedError('setSilence() has not been implemented.');
  }

  Future<bool> setQueueMode(int queueMode) {
    throw UnimplementedError('setQueueMode() has not been implemented.');
  }

  Future<void> setAudioAttributesForNavigation() {
    throw UnimplementedError(
        'setAudioAttributesForNavigation() has not been implemented.');
  }
}
