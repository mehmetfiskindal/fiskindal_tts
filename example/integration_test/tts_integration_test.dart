import 'dart:io';

import 'package:fiskindal_tts/fiskindal_tts.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late FlutterTts flutterTts;
  File? tempSynthFile;

  setUp(() {
    flutterTts = FlutterTts();
    tempSynthFile = null;
  });

  tearDown(() async {
    try {
      await flutterTts.awaitSpeakCompletion(false);
      await flutterTts.awaitSynthCompletion(false);
      await flutterTts.stop();
    } finally {
      flutterTts.dispose();
      if (tempSynthFile != null && tempSynthFile!.existsSync()) {
        tempSynthFile!.deleteSync();
      }
    }
  });

  testWidgets('getLanguages, getVoices, and getSpeechRateValidRange return typed data',
      (WidgetTester tester) async {
    final List<String> languages = await flutterTts.getLanguages;
    expect(languages, isNotEmpty);

    final List<TtsVoice> voices = await flutterTts.getVoices;
    expect(voices, isNotEmpty);
    expect(voices.first.name, isNotEmpty);
    expect(voices.first.locale, isNotEmpty);

    final SpeechRateValidRange range = await flutterTts.getSpeechRateValidRange;
    expect(range.min, lessThanOrEqualTo(range.normal));
    expect(range.normal, lessThanOrEqualTo(range.max));
  });

  testWidgets('configuration methods accept valid values and reject out-of-range values',
      (WidgetTester tester) async {
    final List<String> languages = await flutterTts.getLanguages;
    final String firstLang = languages.first;

    expect(await flutterTts.isLanguageAvailable(firstLang), isTrue);
    expect(await flutterTts.setLanguage(firstLang), isTrue);
    expect(await flutterTts.setSpeechRate(0.5), isTrue);
    expect(await flutterTts.setVolume(0.8), isTrue);
    expect(await flutterTts.setPitch(1.0), isTrue);
    expect(await flutterTts.clearVoice(), isTrue);

    expect(await flutterTts.setVolume(2.0), isFalse);
    expect(await flutterTts.setPitch(5.0), isFalse);
  });

  testWidgets('speak with awaitSpeakCompletion completes cleanly when stopped',
      (WidgetTester tester) async {
    expect(await flutterTts.awaitSpeakCompletion(true), isTrue);

    final Future<bool> speakFuture = flutterTts.speak(
      'This is an integration test sentence that will be stopped immediately.',
    );

    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(await flutterTts.stop(), isTrue);

    final bool speakResult = await speakFuture.timeout(
      const Duration(seconds: 5),
    );
    expect(speakResult, isA<bool>());
  });

  testWidgets('speakSsml and cross-platform enqueue run cleanly on real engine',
      (WidgetTester tester) async {
    expect(
      await flutterTts.speakSsml(
        '<speak>Hello <break time="100ms"/> SSML test.</speak>',
      ),
      isTrue,
    );
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(await flutterTts.stop(), isTrue);

    await flutterTts.enqueueAll(<String>['Queue one', 'Queue two']);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(await flutterTts.stop(), isTrue);
    expect(flutterTts.queueLength, 0);
  });

  testWidgets('synthesizeToFile creates a non-empty audio file on supported platforms',
      (WidgetTester tester) async {
    if (kIsWeb || !(Platform.isMacOS || Platform.isIOS || Platform.isAndroid)) {
      return;
    }

    final String ext = Platform.isAndroid ? 'wav' : 'caf';
    final String filePath =
        '${Directory.systemTemp.path}/fiskindal_tts_int_test_${DateTime.now().millisecondsSinceEpoch}.$ext';
    tempSynthFile = File(filePath);

    expect(await flutterTts.awaitSynthCompletion(true), isTrue);
    final bool synthResult = await flutterTts
        .synthesizeToFile('Hello integration test', filePath, true)
        .timeout(const Duration(seconds: 15));

    expect(synthResult, isTrue);
    expect(tempSynthFile!.existsSync(), isTrue);
    expect(tempSynthFile!.lengthSync(), greaterThan(0));
  });

  testWidgets('native channel rejects wrong-typed speak arguments with INVALID_ARGUMENTS',
      (WidgetTester tester) async {
    const MethodChannel rawChannel =
        MethodChannel('com.fiskindal.fiskindal_tts');

    await expectLater(
      rawChannel.invokeMethod<dynamic>('speak', 12345),
      throwsA(
        isA<PlatformException>().having(
          (PlatformException e) => e.code,
          'code',
          'INVALID_ARGUMENTS',
        ),
      ),
    );
  });
}
