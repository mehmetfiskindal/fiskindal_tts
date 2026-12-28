@TestOn('browser')
library;

import 'package:fiskindal_tts/fiskindal_tts_web.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel(FlutterTtsPlugin.platformChannel);
  late FlutterTtsPlugin plugin;

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async => null);
    FlutterTtsPlugin.channel = channel;
    plugin = FlutterTtsPlugin();
  });

  tearDown(() async {
    await plugin.handleMethodCall(const MethodCall('stop'));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  group('Web FlutterTtsPlugin', () {
    test('speak returns 0 for null or empty text', () async {
      expect(await plugin.handleMethodCall(const MethodCall('speak', null)), 0);
      expect(await plugin.handleMethodCall(const MethodCall('speak', '')), 0);
    });

    test('speak returns 1 when accepted and 0 when already playing/continued',
        () async {
      expect(
        await plugin.handleMethodCall(const MethodCall('speak', 'Hello web')),
        1,
      );

      plugin.ttsState = TtsState.playing;
      expect(
        await plugin.handleMethodCall(const MethodCall('speak', 'Overlap')),
        0,
      );

      plugin.ttsState = TtsState.continued;
      expect(
        await plugin.handleMethodCall(const MethodCall('speak', 'Overlap 2')),
        0,
      );
    });

    test('stop completes pending awaitSpeakCompletion future with 0', () async {
      expect(
        await plugin.handleMethodCall(
          const MethodCall('awaitSpeakCompletion', true),
        ),
        1,
      );

      final Future<dynamic> speakFuture =
          plugin.handleMethodCall(const MethodCall('speak', 'Awaited text'));

      expect(await plugin.handleMethodCall(const MethodCall('stop')), 1);
      expect(await speakFuture, 0);
      expect(plugin.isStopped, isTrue);
    });

    test('paused state with different text cancels prior completer and speaks new text',
        () async {
      expect(
        await plugin.handleMethodCall(
          const MethodCall('awaitSpeakCompletion', true),
        ),
        1,
      );

      final Future<dynamic> firstFuture =
          plugin.handleMethodCall(const MethodCall('speak', 'First sentence'));
      plugin.ttsState = TtsState.paused;

      expect(
        await plugin.handleMethodCall(
          const MethodCall('awaitSpeakCompletion', false),
        ),
        1,
      );

      final dynamic secondResult = await plugin
          .handleMethodCall(const MethodCall('speak', 'Second sentence'));
      expect(secondResult, 1);
      expect(await firstFuture, 0);
      expect(plugin.utterance.text, 'Second sentence');
    });

    test('paused state with same text resumes without replacing utterance text',
        () async {
      await plugin.handleMethodCall(const MethodCall('speak', 'Same text'));
      plugin.ttsState = TtsState.paused;

      final dynamic result =
          await plugin.handleMethodCall(const MethodCall('speak', 'Same text'));
      expect(result, 1);
      expect(plugin.utterance.text, 'Same text');
    });

    test('isLanguageAvailable returns false for empty string', () async {
      expect(
        await plugin
            .handleMethodCall(const MethodCall('isLanguageAvailable', '')),
        isFalse,
      );
    });

    test('configuration methods and getSpeechRateValidRange return expected values',
        () async {
      expect(
        await plugin.handleMethodCall(const MethodCall('setSpeechRate', 1.2)),
        1,
      );
      expect(
        await plugin.handleMethodCall(const MethodCall('setVolume', 0.7)),
        1,
      );
      expect(
        await plugin.handleMethodCall(const MethodCall('setPitch', 1.1)),
        1,
      );
      expect(
        await plugin.handleMethodCall(const MethodCall('clearVoice')),
        1,
      );

      final dynamic range = await plugin
          .handleMethodCall(const MethodCall('getSpeechRateValidRange'));
      expect(range, <String, String>{
        'min': '0.1',
        'normal': '1.0',
        'max': '10.0',
        'platform': 'web',
      });
    });

    test('unimplemented method throws PlatformException', () async {
      await expectLater(
        plugin.handleMethodCall(const MethodCall('nonExistentMethod')),
        throwsA(
          isA<PlatformException>()
              .having((PlatformException e) => e.code, 'code', 'Unimplemented'),
        ),
      );
    });
  });
}
