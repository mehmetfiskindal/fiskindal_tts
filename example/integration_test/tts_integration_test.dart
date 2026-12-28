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

  testWidgets('getLanguages, getVoices, and getSpeechRateValidRange return valid data',
      (WidgetTester tester) async {
    final dynamic languages = await flutterTts.getLanguages;
    expect(languages, isA<List<dynamic>>());
    expect((languages as List<dynamic>), isNotEmpty);

    final dynamic voices = await flutterTts.getVoices;
    expect(voices, isA<List<dynamic>>());
    expect((voices as List<dynamic>), isNotEmpty);

    final SpeechRateValidRange range = await flutterTts.getSpeechRateValidRange;
    expect(range.min, lessThanOrEqualTo(range.normal));
    expect(range.normal, lessThanOrEqualTo(range.max));
  });

  testWidgets('configuration methods accept valid values and reject out-of-range values',
      (WidgetTester tester) async {
    final List<dynamic> languages =
        (await flutterTts.getLanguages) as List<dynamic>;
    final String firstLang = languages.first.toString();

    expect(await flutterTts.isLanguageAvailable(firstLang), isTrue);
    expect(await flutterTts.setLanguage(firstLang), 1);
    expect(await flutterTts.setSpeechRate(0.5), 1);
    expect(await flutterTts.setVolume(0.8), 1);
    expect(await flutterTts.setPitch(1.0), 1);
    expect(await flutterTts.clearVoice(), 1);

    expect(await flutterTts.setVolume(2.0), 0);
    expect(await flutterTts.setPitch(5.0), 0);
  });

  testWidgets('speak with awaitSpeakCompletion completes cleanly when stopped',
      (WidgetTester tester) async {
    expect(await flutterTts.awaitSpeakCompletion(true), 1);

    final Future<dynamic> speakFuture = flutterTts.speak(
      'This is an integration test sentence that will be stopped immediately.',
    );

    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(await flutterTts.stop(), 1);

    final dynamic speakResult = await speakFuture.timeout(
      const Duration(seconds: 5),
    );
    expect(speakResult, anyOf(0, 1));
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

    expect(await flutterTts.awaitSynthCompletion(true), 1);
    final dynamic synthResult = await flutterTts
        .synthesizeToFile('Hello integration test', filePath, true)
        .timeout(const Duration(seconds: 15));

    expect(synthResult, 1);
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
