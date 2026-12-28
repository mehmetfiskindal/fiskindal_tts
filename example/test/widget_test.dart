// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fiskindal_tts_example/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel('com.fiskindal.fiskindal_tts');
  final List<MethodCall> log = <MethodCall>[];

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
          return <String, String>{'name': 'en-us', 'locale': 'en-US'};
        case 'getVoices':
          return <Map<String, String>>[
            {'name': 'en-us', 'locale': 'en-US'},
          ];
        case 'isLanguageInstalled':
          return true;
        case 'getMaxSpeechInputLength':
          return 4000;
        default:
          return 1;
      }
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets('Flutter TTS example app renders', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    expect(find.text('Flutter TTS'), findsOneWidget);
    expect(find.text('PLAY'), findsOneWidget);
    expect(find.text('STOP'), findsOneWidget);
    expect(find.text('PAUSE'), findsOneWidget);
  });

  testWidgets('entering text and tapping PLAY, PAUSE, STOP invokes TTS methods',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();
    log.clear();

    await tester.enterText(find.byType(TextField), 'Merhaba TTS');
    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pumpAndSettle();

    expect(
      log.map((MethodCall c) => c.method),
      containsAllInOrder(<String>[
        'setVolume',
        'setSpeechRate',
        'setPitch',
        'speak',
      ]),
    );
    final MethodCall speakCall =
        log.firstWhere((MethodCall c) => c.method == 'speak');
    expect(speakCall.arguments, 'Merhaba TTS');

    log.clear();
    await tester.tap(find.byIcon(Icons.pause));
    await tester.pumpAndSettle();
    expect(log.map((MethodCall c) => c.method), contains('pause'));

    log.clear();
    await tester.tap(find.byIcon(Icons.stop));
    await tester.pumpAndSettle();
    expect(log.map((MethodCall c) => c.method), contains('stop'));
  });

  testWidgets('slider changes update volume, pitch, and rate passed to PLAY',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    final Finder sliders = find.byType(Slider);
    expect(sliders, findsNWidgets(3));

    final MyAppState state = tester.state<MyAppState>(find.byType(MyApp));
    final double initialVolume = state.volume;
    final double initialPitch = state.pitch;
    final double initialRate = state.rate;

    // Drag each slider through real pointer gestures to verify hit-testing and wiring.
    await tester.ensureVisible(sliders.at(0));
    await tester.drag(sliders.at(0), const Offset(-120, 0));
    await tester.ensureVisible(sliders.at(1));
    await tester.drag(sliders.at(1), const Offset(120, 0));
    await tester.ensureVisible(sliders.at(2));
    await tester.drag(sliders.at(2), const Offset(120, 0));
    await tester.pumpAndSettle();

    expect(state.volume, lessThan(initialVolume));
    expect(state.pitch, greaterThan(initialPitch));
    expect(state.rate, greaterThan(initialRate));

    log.clear();
    await tester.ensureVisible(find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'Slider test');
    await tester.ensureVisible(find.byIcon(Icons.play_arrow));
    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pumpAndSettle();

    expect(
      log.firstWhere((MethodCall c) => c.method == 'setVolume').arguments,
      closeTo(state.volume, 0.001),
    );
    expect(
      log.firstWhere((MethodCall c) => c.method == 'setPitch').arguments,
      closeTo(state.pitch, 0.001),
    );
    expect(
      log.firstWhere((MethodCall c) => c.method == 'setSpeechRate').arguments,
      closeTo(state.rate, 0.001),
    );
  });

  testWidgets('platform callbacks update MyAppState.ttsState cleanly',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    final MyAppState state = tester.state<MyAppState>(find.byType(MyApp));
    expect(state.isStopped, isTrue);

    await dispatchFromPlatform('speak.onStart');
    await tester.pump();
    expect(state.isPlaying, isTrue);

    await dispatchFromPlatform('speak.onPause');
    await tester.pump();
    expect(state.isPaused, isTrue);

    await dispatchFromPlatform('speak.onContinue');
    await tester.pump();
    expect(state.isContinued, isTrue);

    await dispatchFromPlatform('speak.onComplete');
    await tester.pump();
    expect(state.isStopped, isTrue);

    await dispatchFromPlatform('speak.onStart');
    await tester.pump();
    expect(state.isPlaying, isTrue);

    await dispatchFromPlatform('speak.onError', 'err');
    await tester.pump();
    expect(state.isStopped, isTrue);
  });
}
