import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fiskindal_tts/fiskindal_tts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel('com.fiskindal.fiskindal_tts');
  final List<MethodCall> log = <MethodCall>[];
  late FlutterTts flutterTts;

  setUp(() {
    log.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
      log.add(methodCall);
      switch (methodCall.method) {
        case 'getLanguages':
          return <String>['en-US', 'tr-TR'];
        case 'getEngines':
          return <String>['com.google.android.tts'];
        case 'getDefaultEngine':
          return 'com.google.android.tts';
        case 'getDefaultVoice':
          return <String, String>{'name': 'en-us-x-sfg', 'locale': 'en-US'};
        case 'getVoices':
          return <Map<String, String>>[
            {'name': 'en-us-x-sfg', 'locale': 'en-US'},
          ];
        case 'isLanguageAvailable':
        case 'isLanguageInstalled':
          return true;
        case 'areLanguagesInstalled':
          return <String, bool>{'en-US': true, 'tr-TR': false};
        case 'getMaxSpeechInputLength':
          return 4000;
        case 'getSpeechRateValidRange':
          return <String, String>{
            'min': '0.0',
            'normal': '0.5',
            'max': '1.0',
            'platform': 'ios',
          };
        default:
          return 1;
      }
    });
    flutterTts = FlutterTts();
  });

  tearDown(() {
    flutterTts.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  group('MethodChannel invocations', () {
    test('speak, pause, stop invoke expected methods', () async {
      expect(await flutterTts.speak('Hello'), 1);
      expect(await flutterTts.pause(), 1);
      expect(await flutterTts.stop(), 1);

      expect(log.map((c) => c.method), <String>['speak', 'pause', 'stop']);
    });

    test('setEngine returns platform result', () async {
      final dynamic result =
          await flutterTts.setEngine('com.google.android.tts');
      expect(result, 1);
      expect(log.single.method, 'setEngine');
      expect(log.single.arguments, 'com.google.android.tts');
    });

    test('voice, language, rate, volume, pitch, silence, queueMode', () async {
      expect(await flutterTts.setLanguage('tr-TR'), 1);
      expect(await flutterTts.setSpeechRate(0.5), 1);
      expect(await flutterTts.setVolume(0.8), 1);
      expect(await flutterTts.setPitch(1.2), 1);
      expect(
        await flutterTts.setVoice(<String, String>{
          'name': 'en-us-x-sfg',
          'locale': 'en-US',
        }),
        1,
      );
      expect(await flutterTts.clearVoice(), 1);
      expect(await flutterTts.setSilence(500), 1);
      expect(await flutterTts.setQueueMode(1), 1);
      expect(await flutterTts.awaitSpeakCompletion(true), 1);
      expect(await flutterTts.awaitSynthCompletion(true), 1);
      expect(await flutterTts.setSharedInstance(true), 1);
      expect(await flutterTts.autoStopSharedSession(false), 1);
      expect(await flutterTts.synthesizeToFile('Hello', 'out.wav', true), 1);
      await flutterTts.setAudioAttributesForNavigation();

      expect(log.map((c) => c.method), <String>[
        'setLanguage',
        'setSpeechRate',
        'setVolume',
        'setPitch',
        'setVoice',
        'clearVoice',
        'setSilence',
        'setQueueMode',
        'awaitSpeakCompletion',
        'awaitSynthCompletion',
        'setSharedInstance',
        'autoStopSharedSession',
        'synthesizeToFile',
        'setAudioAttributesForNavigation',
      ]);
    });

    test('setIosAudioCategory is a no-op on non-iOS platforms', () async {
      await flutterTts.setIosAudioCategory(
        IosTextToSpeechAudioCategory.playback,
        <IosTextToSpeechAudioCategoryOptions>[
          IosTextToSpeechAudioCategoryOptions.mixWithOthers,
        ],
        IosTextToSpeechAudioMode.voicePrompt,
      );
      expect(log, isEmpty);
    });

    test('propagates PlatformException from native INVALID_ARGUMENTS', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
        throw PlatformException(
          code: 'INVALID_ARGUMENTS',
          message: 'bad args',
        );
      });

      await expectLater(
        flutterTts.speak('Hello'),
        throwsA(
          isA<PlatformException>()
              .having((PlatformException e) => e.code, 'code', 'INVALID_ARGUMENTS'),
        ),
      );
    });

    test('getters return expected values', () async {
      expect(await flutterTts.getLanguages, <String>['en-US', 'tr-TR']);
      expect(await flutterTts.getEngines, <String>['com.google.android.tts']);
      expect(await flutterTts.getDefaultEngine, 'com.google.android.tts');
      expect(await flutterTts.getDefaultVoice, <String, String>{
        'name': 'en-us-x-sfg',
        'locale': 'en-US',
      });
      expect(await flutterTts.getVoices, hasLength(1));
      expect(await flutterTts.isLanguageAvailable('en-US'), isTrue);
      expect(await flutterTts.isLanguageInstalled('en-US'), isTrue);
      expect(
        await flutterTts.areLanguagesInstalled(<String>['en-US', 'tr-TR']),
        <String, bool>{'en-US': true, 'tr-TR': false},
      );
      expect(await flutterTts.getMaxSpeechInputLength, 4000);

      final range = await flutterTts.getSpeechRateValidRange;
      expect(range.min, 0.0);
      expect(range.normal, 0.5);
      expect(range.max, 1.0);
      expect(range.platform, TextToSpeechPlatform.ios);
    });

    test('getSpeechRateValidRange parses all supported platforms', () async {
      for (final platform in TextToSpeechPlatform.values) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
          return <String, String>{
            'min': '0.1',
            'normal': '1.0',
            'max': '2.0',
            'platform': platform.name,
          };
        });
        final range = await flutterTts.getSpeechRateValidRange;
        expect(range.platform, platform);
      }
    });
  });

  group('Platform callbacks', () {
    test('dispatches lifecycle, progress, and error handlers', () async {
      final List<String> events = <String>[];
      String? progressWord;
      int? progressStart;
      int? progressEnd;
      dynamic lastError;

      flutterTts.setStartHandler(() => events.add('start'));
      flutterTts.setCompletionHandler(() => events.add('complete'));
      flutterTts.setPauseHandler(() => events.add('pause'));
      flutterTts.setContinueHandler(() => events.add('continue'));
      flutterTts.setCancelHandler(() => events.add('cancel'));
      flutterTts.setProgressHandler((text, start, end, word) {
        progressStart = start;
        progressEnd = end;
        progressWord = word;
      });
      flutterTts.setErrorHandler((msg) => lastError = msg);

      await flutterTts.platformCallHandler(const MethodCall('speak.onStart'));
      await flutterTts.platformCallHandler(const MethodCall('speak.onPause'));
      await flutterTts
          .platformCallHandler(const MethodCall('speak.onContinue'));
      await flutterTts.platformCallHandler(const MethodCall('speak.onProgress',
          <String, dynamic>{
            'text': 'Hello world',
            'start': 6,
            'end': 11,
            'word': 'world',
          }));
      await flutterTts
          .platformCallHandler(const MethodCall('speak.onComplete'));
      await flutterTts.platformCallHandler(const MethodCall('speak.onCancel'));
      await flutterTts
          .platformCallHandler(const MethodCall('speak.onError', 'tts_failed'));

      expect(events, <String>[
        'start',
        'pause',
        'continue',
        'complete',
        'cancel',
      ]);
      expect(progressStart, 6);
      expect(progressEnd, 11);
      expect(progressWord, 'world');
      expect(lastError, 'tts_failed');
    });

    test('dispatches synth lifecycle and error handlers and ignores unknown methods',
        () async {
      final List<String> events = <String>[];
      flutterTts.setStartHandler(() => events.add('start'));
      flutterTts.setCompletionHandler(() => events.add('complete'));
      flutterTts.setErrorHandler((dynamic msg) => events.add('error:$msg'));

      await flutterTts.platformCallHandler(const MethodCall('synth.onStart'));
      await flutterTts
          .platformCallHandler(const MethodCall('synth.onComplete'));
      await flutterTts
          .platformCallHandler(const MethodCall('synth.onError', 'disk_full'));
      await flutterTts
          .platformCallHandler(const MethodCall('speak.unknownEvent'));

      expect(events, <String>['start', 'complete', 'error:disk_full']);
    });
  });

  group('Multi-instance & lifecycle', () {
    Future<void> dispatchFromPlatform(String method, [dynamic arguments]) async {
      final ByteData message = const StandardMethodCodec()
          .encodeMethodCall(MethodCall(method, arguments));
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
        channel.name,
        message,
        (ByteData? data) {},
      );
    }

    test('dispatches platform events to multiple live instances', () async {
      final FlutterTts second = FlutterTts();
      addTearDown(second.dispose);

      final List<String> firstEvents = <String>[];
      final List<String> secondEvents = <String>[];

      flutterTts.setStartHandler(() => firstEvents.add('start'));
      flutterTts.setProgressHandler(
          (text, start, end, word) => firstEvents.add('progress:$word'));
      flutterTts.setCompletionHandler(() => firstEvents.add('complete'));
      flutterTts.setErrorHandler((msg) => firstEvents.add('error:$msg'));

      second.setStartHandler(() => secondEvents.add('start'));
      second.setProgressHandler(
          (text, start, end, word) => secondEvents.add('progress:$word'));
      second.setCompletionHandler(() => secondEvents.add('complete'));
      second.setErrorHandler((msg) => secondEvents.add('error:$msg'));

      await dispatchFromPlatform('speak.onStart');
      await dispatchFromPlatform('speak.onProgress', <String, dynamic>{
        'text': 'Hello world',
        'start': 0,
        'end': 5,
        'word': 'Hello',
      });
      await dispatchFromPlatform('speak.onComplete');
      await dispatchFromPlatform('speak.onError', 'boom');

      const List<String> expected = <String>[
        'start',
        'progress:Hello',
        'complete',
        'error:boom',
      ];
      expect(firstEvents, expected);
      expect(secondEvents, expected);
    });

    test('dispose stops events for disposed instance and is idempotent',
        () async {
      final FlutterTts second = FlutterTts();
      addTearDown(second.dispose);

      int firstCount = 0;
      int secondCount = 0;

      flutterTts.setStartHandler(() => firstCount++);
      second.setStartHandler(() => secondCount++);

      await dispatchFromPlatform('speak.onStart');
      expect(firstCount, 1);
      expect(secondCount, 1);

      flutterTts.dispose();
      flutterTts.dispose(); // idempotent second call

      await dispatchFromPlatform('speak.onStart');
      expect(firstCount, 1);
      expect(secondCount, 2);

      second.dispose();
      await dispatchFromPlatform('speak.onStart');
      expect(secondCount, 2);

      // Creating a new instance after all prior instances were disposed
      // re-registers the platform MethodChannel handler cleanly.
      final FlutterTts third = FlutterTts();
      addTearDown(third.dispose);
      int thirdCount = 0;
      third.setStartHandler(() => thirdCount++);

      await dispatchFromPlatform('speak.onStart');
      expect(thirdCount, 1);
    });

    test('dispose inside callback does not break sibling dispatch', () async {
      final FlutterTts second = FlutterTts();
      addTearDown(second.dispose);

      bool firstCompleted = false;
      bool secondCompleted = false;

      flutterTts.setCompletionHandler(() {
        firstCompleted = true;
        flutterTts.dispose();
      });
      second.setCompletionHandler(() {
        secondCompleted = true;
      });

      await dispatchFromPlatform('speak.onComplete');

      expect(firstCompleted, isTrue);
      expect(secondCompleted, isTrue);
    });

    test('exception in one instance callback does not abort sibling dispatch',
        () async {
      final FlutterTts second = FlutterTts();
      addTearDown(second.dispose);

      bool secondStarted = false;
      flutterTts.setStartHandler(() {
        throw StateError('unmounted widget');
      });
      second.setStartHandler(() {
        secondStarted = true;
      });

      await dispatchFromPlatform('speak.onStart');
      expect(secondStarted, isTrue);
    });

    test('ignores malformed speak.onProgress payloads without throwing',
        () async {
      int progressCalls = 0;
      flutterTts.setProgressHandler((text, start, end, word) {
        progressCalls++;
      });

      await flutterTts
          .platformCallHandler(const MethodCall('speak.onProgress', null));
      await flutterTts
          .platformCallHandler(const MethodCall('speak.onProgress', 'bad'));
      await flutterTts.platformCallHandler(
        const MethodCall('speak.onProgress', <String, dynamic>{'text': 'hi'}),
      );
      await flutterTts.platformCallHandler(
        const MethodCall('speak.onProgress', <String, dynamic>{
          'text': 'hi',
          'start': 'bad',
          'end': '2',
          'word': 'h',
        }),
      );
      await flutterTts.platformCallHandler(
        const MethodCall('speak.onProgress', <String, dynamic>{
          'text': 'hi',
          'start': '0',
          'end': 'bad',
          'word': 'h',
        }),
      );
      await dispatchFromPlatform('speak.onProgress', <String, dynamic>{
        'text': 'hi',
        'start': 0,
        'end': 2,
      });

      expect(progressCalls, 0);
    });
  });
}
