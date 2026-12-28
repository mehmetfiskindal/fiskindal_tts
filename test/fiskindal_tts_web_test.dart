@TestOn('browser')
library;

import 'package:fiskindal_tts/fiskindal_tts.dart';
import 'package:fiskindal_tts/fiskindal_tts_web.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late FiskindalTtsWeb plugin;

  setUp(() {
    plugin = FiskindalTtsWeb();
  });

  tearDown(() async {
    await plugin.stop();
  });

  test('initializes web SpeechSynthesis support', () {
    expect(plugin.supported, isTrue);
    expect(plugin.isStopped, isTrue);
  });

  test('getSpeechRateValidRange returns web range', () async {
    final SpeechRateValidRange range = await plugin.getSpeechRateValidRange();
    expect(range.min, 0.1);
    expect(range.normal, 1.0);
    expect(range.max, 10.0);
    expect(range.platform, TextToSpeechPlatform.web);
  });

  test('setSpeechRate, setVolume, setPitch, clearVoice update utterance',
      () async {
    expect(await plugin.setSpeechRate(1.5), isTrue);
    expect(plugin.utterance.rate, closeTo(1.5, 0.001));

    expect(await plugin.setVolume(0.7), isTrue);
    expect(plugin.utterance.volume, closeTo(0.7, 0.001));

    expect(await plugin.setPitch(1.2), isTrue);
    expect(plugin.utterance.pitch, closeTo(1.2, 0.001));

    expect(await plugin.clearVoice(), isTrue);
    expect(plugin.utterance.voice, isNull);
  });

  test('speak returns false for empty text and true for non-empty text',
      () async {
    expect(await plugin.speak(''), isFalse);
    expect(await plugin.speak('Hello web TTS'), isTrue);
  });

  test('speakSsml strips tags and delegates to plain-text speak', () async {
    expect(await plugin.speakSsml('<speak>Hello <break/> web</speak>'), isTrue);
    expect(plugin.utterance.text, 'Hello web');
  });

  test('stop resets state and completes pending awaitSpeakCompletion', () async {
    expect(await plugin.awaitSpeakCompletion(true), isTrue);
    final Future<bool> speakFuture = plugin.speak('Hello long text');
    expect(await plugin.stop(), isTrue);
    final bool speakResult = await speakFuture;
    expect(speakResult, isFalse);
    expect(plugin.isStopped, isTrue);
  });

  test('getLanguages and getVoices return strongly-typed lists', () async {
    final List<String> languages = await plugin.getLanguages();
    final List<TtsVoice> voices = await plugin.getVoices();
    expect(languages, isA<List<String>>());
    expect(voices, isA<List<TtsVoice>>());
  });

  test('setVoice returns false for unknown voice and works via FlutterTts facade',
      () async {
    final FlutterTts tts = FlutterTts(platform: plugin);
    expect(
      await tts.setVoice(
          const TtsVoice(name: '__nonexistent_voice__', locale: 'zz-ZZ')),
      isFalse,
    );
    tts.dispose();
  });
}
