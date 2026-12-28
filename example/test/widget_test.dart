import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fiskindal_tts_example/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel('com.fiskindal.fiskindal_tts');

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
      switch (methodCall.method) {
        case 'getLanguages':
          return <String>['en-US'];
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
  });
}
