import 'dart:async';

import 'package:fiskindal_tts/fiskindal_tts.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeFiskindalTtsPlatform extends FiskindalTtsPlatform {
  final StreamController<TtsState> stateController =
      StreamController<TtsState>.broadcast();
  final StreamController<TtsSynthState> synthStateController =
      StreamController<TtsSynthState>.broadcast();
  final StreamController<TtsProgress> progressController =
      StreamController<TtsProgress>.broadcast();
  final StreamController<TtsError> errorController =
      StreamController<TtsError>.broadcast();

  final List<String> spokenItems = <String>[];
  final List<String> spokenSsmlItems = <String>[];
  int stopCalls = 0;
  bool speakReturnValue = true;
  bool autoCompleteOnSpeak = false;
  bool emitErrorOnSpeak = false;

  @override
  Stream<TtsState> get onStateChanged => stateController.stream;

  @override
  Stream<TtsSynthState> get onSynthStateChanged => synthStateController.stream;

  @override
  Stream<TtsProgress> get onProgress => progressController.stream;

  @override
  Stream<TtsError> get onError => errorController.stream;

  @override
  Future<bool> speak(String text, {bool focus = false}) async {
    spokenItems.add(text);
    if (!speakReturnValue) return false;
    if (emitErrorOnSpeak) {
      scheduleMicrotask(() => errorController.add(const TtsError(message: 'boom')));
    } else if (autoCompleteOnSpeak) {
      scheduleMicrotask(() {
        stateController.add(TtsState.playing);
        stateController.add(TtsState.stopped);
      });
    }
    return true;
  }

  @override
  Future<bool> speakSsml(String ssml, {bool focus = false}) async {
    spokenSsmlItems.add(ssml);
    if (!speakReturnValue) return false;
    if (autoCompleteOnSpeak) {
      scheduleMicrotask(() {
        stateController.add(TtsState.playing);
        stateController.add(TtsState.stopped);
      });
    }
    return true;
  }

  @override
  Future<bool> stop() async {
    stopCalls++;
    stateController.add(TtsState.cancelled);
    return true;
  }

  void close() {
    stateController.close();
    synthStateController.close();
    progressController.close();
    errorController.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel =
      MethodChannel(MethodChannelFiskindalTts.channelName);

  group('Models & SSML utilities', () {
    test('TtsVoice.fromMap parses rich metadata and serializes back', () {
      final TtsVoice voice = TtsVoice.fromMap(<Object?, Object?>{
        'name': 'Samantha',
        'locale': 'en-US',
        'identifier': 'com.apple.voice.compact.en-US.Samantha',
        'gender': 'female',
        'quality': 'enhanced',
        'latency': 'normal',
        'network_required': '0',
        'features': '[embeddedTts, networkTimeoutMs]',
      });

      expect(voice.name, 'Samantha');
      expect(voice.locale, 'en-US');
      expect(voice.identifier, 'com.apple.voice.compact.en-US.Samantha');
      expect(voice.gender, 'female');
      expect(voice.quality, 'enhanced');
      expect(voice.latency, 'normal');
      expect(voice.networkRequired, isFalse);
      expect(voice.features, <String>['embeddedTts', 'networkTimeoutMs']);

      expect(
        voice.toPlatformMap(),
        <String, String>{
          'name': 'Samantha',
          'locale': 'en-US',
          'identifier': 'com.apple.voice.compact.en-US.Samantha',
        },
      );
    });

    test('SsmlUtils.stripTags removes tags, comments, and unescapes entities',
        () {
      const String ssml =
          '<?xml version="1.0"?><!-- note --><speak>Hello <break time="200ms"/> &amp; &lt;world&gt;!</speak>';
      expect(SsmlUtils.stripTags(ssml), 'Hello & <world>!');
      expect(SsmlUtils.stripTags(''), '');
    });
  });

  group('MethodChannelFiskindalTts strongly-typed invocations', () {
    late List<MethodCall> log;
    late MethodChannelFiskindalTts platform;
    late FlutterTts tts;

    setUp(() {
      log = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        log.add(call);
        switch (call.method) {
          case 'speak':
          case 'speakSsml':
          case 'pause':
          case 'stop':
          case 'setLanguage':
          case 'setSpeechRate':
          case 'setVolume':
          case 'setPitch':
          case 'setVoice':
          case 'clearVoice':
          case 'setEngine':
          case 'setSilence':
          case 'setQueueMode':
          case 'awaitSpeakCompletion':
          case 'awaitSynthCompletion':
          case 'synthesizeToFile':
          case 'setSharedInstance':
          case 'autoStopSharedSession':
            return 1;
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
              <String, String>{
                'name': 'Karen',
                'locale': 'en-AU',
                'identifier': 'com.apple.voice.compact.en-AU.Karen',
              },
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
              'platform': 'linux',
            };
          case 'setAudioAttributesForNavigation':
            return null;
          default:
            return null;
        }
      });

      platform = MethodChannelFiskindalTts();
      tts = FlutterTts(platform: platform);
    });

    tearDown(() {
      tts.dispose();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('speak, speakSsml, pause, stop return strongly-typed booleans',
        () async {
      expect(await tts.speak('Hello'), isTrue);
      expect(await tts.speakSsml('<speak>Hello</speak>'), isTrue);
      expect(await tts.pause(), isTrue);
      expect(await tts.stop(), isTrue);

      expect(
        log.map((MethodCall c) => c.method),
        <String>['speak', 'speakSsml', 'pause', 'stop'],
      );
    });

    test('getters return strongly-typed models and collections', () async {
      expect(await tts.getLanguages, <String>['en-US', 'tr-TR']);
      expect(await tts.getEngines, <String>['com.google.android.tts']);
      expect(await tts.getDefaultEngine, 'com.google.android.tts');

      final TtsVoice? defaultVoice = await tts.getDefaultVoice;
      expect(defaultVoice, const TtsVoice(name: 'en-us-x-sfg', locale: 'en-US'));

      final List<TtsVoice> voices = await tts.getVoices;
      expect(voices.length, 1);
      expect(voices.first.name, 'Karen');
      expect(voices.first.identifier, 'com.apple.voice.compact.en-AU.Karen');

      expect(await tts.setVoice(voices.first), isTrue);
      expect(await tts.isLanguageAvailable('en-US'), isTrue);
      expect(await tts.isLanguageInstalled('en-US'), isTrue);
      expect(
        await tts.areLanguagesInstalled(<String>['en-US', 'tr-TR']),
        <String, bool>{'en-US': true, 'tr-TR': false},
      );
      expect(await tts.getMaxSpeechInputLength, 4000);

      final SpeechRateValidRange range = await tts.getSpeechRateValidRange;
      expect(range.platform, TextToSpeechPlatform.linux);
      expect(range.min, 0.0);
      expect(range.normal, 0.5);
      expect(range.max, 1.0);
    });

    test('propagates PlatformException from native INVALID_ARGUMENTS',
        () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        throw PlatformException(
          code: 'INVALID_ARGUMENTS',
          message: 'bad argument',
        );
      });

      await expectLater(
        tts.speak('Hello'),
        throwsA(
          isA<PlatformException>().having(
            (PlatformException e) => e.code,
            'code',
            'INVALID_ARGUMENTS',
          ),
        ),
      );
    });
  });

  group('Streams & deprecated legacy callback bridge', () {
    late MethodChannelFiskindalTts platform;
    late FlutterTts tts;

    Future<void> dispatchFromPlatform(String method, [Object? arguments]) async {
      final ByteData data = const StandardMethodCodec()
          .encodeMethodCall(MethodCall(method, arguments));
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(channel.name, data, (_) {});
    }

    setUp(() {
      platform = MethodChannelFiskindalTts();
      tts = FlutterTts(platform: platform);
    });

    tearDown(() {
      tts.dispose();
    });

    test('emits typed Stream events for state, synth, progress, and errors',
        () async {
      final List<TtsState> states = <TtsState>[];
      final List<TtsSynthState> synthStates = <TtsSynthState>[];
      final List<TtsProgress> progress = <TtsProgress>[];
      final List<TtsError> errors = <TtsError>[];

      final StreamSubscription<TtsState> s1 =
          tts.onStateChanged.listen(states.add);
      final StreamSubscription<TtsSynthState> s2 =
          tts.onSynthStateChanged.listen(synthStates.add);
      final StreamSubscription<TtsProgress> s3 =
          tts.onProgress.listen(progress.add);
      final StreamSubscription<TtsError> s4 = tts.onError.listen(errors.add);

      await dispatchFromPlatform('speak.onStart');
      await dispatchFromPlatform('speak.onProgress', <String, Object>{
        'text': 'Hello world',
        'start': 6,
        'end': 11,
        'word': 'world',
      });
      await dispatchFromPlatform('speak.onPause');
      await dispatchFromPlatform('speak.onContinue');
      await dispatchFromPlatform('speak.onComplete');
      await dispatchFromPlatform('speak.onCancel');
      await dispatchFromPlatform('speak.onError', 'audio_error');
      await dispatchFromPlatform('synth.onStart');
      await dispatchFromPlatform('synth.onComplete');
      await dispatchFromPlatform('synth.onError', 'disk_full');
      await dispatchFromPlatform('speak.onProgress', <String, Object>{
        'text': 'bad',
        'start': 'not-an-int',
      });

      await Future<void>.delayed(Duration.zero);

      expect(states, <TtsState>[
        TtsState.playing,
        TtsState.paused,
        TtsState.continued,
        TtsState.stopped,
        TtsState.cancelled,
      ]);
      expect(synthStates, <TtsSynthState>[
        TtsSynthState.started,
        TtsSynthState.completed,
      ]);
      expect(progress, <TtsProgress>[
        const TtsProgress(text: 'Hello world', start: 6, end: 11, word: 'world'),
      ]);
      expect(errors, <TtsError>[
        const TtsError(message: 'audio_error', isSynth: false),
        const TtsError(message: 'disk_full', isSynth: true),
      ]);

      await s1.cancel();
      await s2.cancel();
      await s3.cancel();
      await s4.cancel();
    });

    test('deprecated legacy callbacks still work and isolate exceptions',
        () async {
      final FlutterTts throwingTts = FlutterTts(platform: platform);
      final FlutterTts healthyTts = FlutterTts(platform: platform);
      int healthyStarts = 0;

      // ignore: deprecated_member_use_from_same_package
      throwingTts.setStartHandler(() => throw StateError('unmounted widget'));
      // ignore: deprecated_member_use_from_same_package
      healthyTts.setStartHandler(() => healthyStarts++);

      await dispatchFromPlatform('speak.onStart');
      await Future<void>.delayed(Duration.zero);

      expect(healthyStarts, 1);

      healthyTts.dispose();
      await dispatchFromPlatform('speak.onStart');
      await Future<void>.delayed(Duration.zero);

      expect(healthyStarts, 1);
      throwingTts.dispose();
    });
  });

  group('Cross-platform queue (TtsQueueController)', () {
    late _FakeFiskindalTtsPlatform fakePlatform;
    late FlutterTts tts;

    setUp(() {
      fakePlatform = _FakeFiskindalTtsPlatform();
      tts = FlutterTts(platform: fakePlatform);
    });

    tearDown(() {
      tts.dispose();
      fakePlatform.close();
    });

    test('enqueueAll speaks items sequentially in FIFO order', () async {
      fakePlatform.autoCompleteOnSpeak = true;
      final List<int> lengths = <int>[];
      final StreamSubscription<int> sub =
          tts.onQueueLengthChanged.listen(lengths.add);

      await tts.enqueueAll(<String>['First', 'Second', 'Third']);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(fakePlatform.spokenItems, <String>['First', 'Second', 'Third']);
      expect(tts.queueLength, 0);
      expect(tts.isQueueProcessing, isFalse);
      expect(lengths, isNotEmpty);

      await sub.cancel();
    });

    test('enqueue with isSsml routes to speakSsml', () async {
      fakePlatform.autoCompleteOnSpeak = true;

      await tts.enqueue('<speak>Hi</speak>', isSsml: true);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(fakePlatform.spokenSsmlItems, <String>['<speak>Hi</speak>']);
      expect(fakePlatform.spokenItems, isEmpty);
    });

    test('stop() clears pending queue and aborts loop', () async {
      await tts.enqueueAll(<String>['One', 'Two', 'Three']);
      await Future<void>.delayed(Duration.zero);

      expect(fakePlatform.spokenItems, <String>['One']);
      expect(tts.queueLength, 2);

      await tts.stop();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(tts.queueLength, 0);
      expect(tts.isQueueProcessing, isFalse);
      expect(fakePlatform.spokenItems, <String>['One']);
      expect(fakePlatform.stopCalls, 1);
    });

    test('continues to next item if current item emits speech error', () async {
      fakePlatform.emitErrorOnSpeak = true;

      await tts.enqueueAll(<String>['FailItem', 'NextItem']);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(fakePlatform.spokenItems, <String>['FailItem', 'NextItem']);
      expect(tts.queueLength, 0);
    });
  });
}
