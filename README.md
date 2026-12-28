# fiskindal_tts

[![pub package](https://img.shields.io/pub/v/fiskindal_tts.svg?style=for-the-badge&colorB=green)](https://pub.dev/packages/fiskindal_tts)

A Flutter Text-to-Speech plugin for Android, iOS, macOS, Linux, Web, and Windows.

## Features

- [x] Android, iOS, macOS, Linux, Web & Windows
  - [x] strongly-typed Dart API (`TtsVoice`, `TtsState`, `TtsProgress`, `TtsError`, `Stream`s)
  - [x] `plugin_platform_interface` architecture
  - [x] `speak`, `speakSsml` (native on iOS 16+, macOS 13+, Windows, Linux; plain-text fallback elsewhere)
  - [x] cross-platform FIFO speech queue (`enqueue`, `enqueueAll`, `clearQueue`)
  - [x] `stop`, `pause`, `getLanguages`, `setLanguage`, `setSpeechRate`, `setVolume`, `setPitch`, `getVoices`, `setVoice`, `clearVoice`
- [x] Android, iOS, macOS, Windows
  - [x] `synthesizeToFile` & `awaitSynthCompletion`
- [x] Android, iOS, macOS, Web, Windows
  - [x] word-level `onProgress` stream
- [x] Android
  - [x] set silence
  - [x] is language installed
  - [x] are languages installed
  - [x] get engines
  - [x] set engine
  - [x] get default engine
  - [x] get default voice
  - [x] set queue mode
  - [x] get max speech input length
- [x] iOS
  - [x] set shared instance
  - [x] set audio session category

## Usage

## macOS

```bash
OSX version: 10.15
```

[Example App](https://github.com/dlutton/flutter_tts/tree/macOS_app) from the macOS_app branch

## Web

[Website](https://dlutton.github.io/flutter_tts) from the example directory.

**Progress updates on Web**

Progress updates are only supported for native speech synsthesis. Use the default engine to ensure support for progress updates. [Chromium#41195426](https://issues.chromium.org/issues/41195426#comment8)

## Android

Change the minimum Android sdk version to 21 (or higher) in your `android/app/build.gradle` file.

```groovy
minSdkVersion 21
```

**Update the Kotlin Gradle Plugin Version**

Change the verision of the Kotlin Gradle plugin to `1.9.10`. <br>
If your project was created with a version of Flutter before 3.19, go to the `android/build.gradle` file and update the `ext.kotlin_version`:
```groovy
ext.kotlin_version = '1.9.10'
```

Otherwise go to `android/settings.gradle` and update the verion of the plugin `org.jetbrains.kotlin.android`:
```groovy
id "org.jetbrains.kotlin.android" version "1.9.10" apply false
```


Apps targeting Android 11 that use text-to-speech should
declare [`TextToSpeech.Engine.INTENT_ACTION_TTS_SERVICE`](https://developer.android.com/reference/android/speech/tts/TextToSpeech.Engine#INTENT_ACTION_TTS_SERVICE)
in the `queries` elements of their manifest.

```xml
<queries>
  <intent>
    <action android:name="android.intent.action.TTS_SERVICE" />
  </intent>
</queries>
```

### Pausing on Android

Android TTS does not support the pause function natively, so we have implemented a work around. We utilize the native `onRangeStart()` method to determine the index of start when `pause` is invoked. We use that index to create a new text the next time `speak` is invoked.  Due to using `onRangeStart()`, pause works on SDK versions >= 26.  Also, if using `start` and `end` offsets inside of `setProgressHandler()`, you'll need to keep a track of them if using `pause` since they will update once the new text is created when `speak` is called after being paused.

```dart
await flutterTts.pause()
```

## iOS

There's a known issue with integrating plugins that use Swift into a Flutter project created with the Objective-C template. [Flutter#16049](https://github.com/flutter/flutter/issues/16049)

[Example](https://github.com/dlutton/flutter_tts/blob/master/example/lib/main.dart)

To use this plugin:

- Add the dependency to your `pubspec.yaml` file:

```yaml
dependencies:
  flutter:
    sdk: flutter
  fiskindal_tts: ^5.0.0
```

- Import and instantiate `FlutterTts`:

```dart
import 'package:fiskindal_tts/fiskindal_tts.dart';

final FlutterTts flutterTts = FlutterTts();
```

- Call `dispose()` when the owning widget or controller is disposed so platform callbacks are unregistered cleanly:

```dart
@override
void dispose() {
  flutterTts.dispose();
  super.dispose();
}
```

To set shared audio [instance](https://developer.apple.com/documentation/avfoundation/avaudiosession/1616504-sharedinstance) (iOS only):

```dart
await flutterTts.setSharedInstance(true);
```

To set audio [category and options](https://developer.apple.com/documentation/avfoundation/avaudiosession) with optional [mode](https://developer.apple.com/documentation/avfaudio/avaudiosession/mode) (iOS only). The following setup allows background music and in-app audio session to continue simultaneously:

```dart
await flutterTts.setIosAudioCategory(IosTextToSpeechAudioCategory.ambient,
     [
          IosTextToSpeechAudioCategoryOptions.allowBluetooth,
          IosTextToSpeechAudioCategoryOptions.allowBluetoothA2DP,
          IosTextToSpeechAudioCategoryOptions.mixWithOthers
     ],
     IosTextToSpeechAudioMode.voicePrompt
);
```

To await speak completion.

```dart
await flutterTts.awaitSpeakCompletion(true);
```

To await synthesize to file completion.

```dart
await flutterTts.awaitSynthCompletion(true);
```

### speak, stop, getLanguages, setLanguage, setSpeechRate, getVoices, setVoice, setVolume, setPitch, isLanguageAvailable, setSharedInstance

```dart
Future _speak() async{
    var result = await flutterTts.speak("Hello World");
    if (result == 1) setState(() => ttsState = TtsState.playing);
}

Future _stop() async{
    var result = await flutterTts.stop();
    if (result == 1) setState(() => ttsState = TtsState.stopped);
}

List<dynamic> languages = await flutterTts.getLanguages;

await flutterTts.setLanguage("en-US");

await flutterTts.setSpeechRate(1.0);

await flutterTts.setVolume(1.0);

await flutterTts.setPitch(1.0);

await flutterTts.isLanguageAvailable("en-US");

// iOS, Android and Web only
//see the "Pausing on Android" section for more info
await flutterTts.pause();

// iOS, macOS, and Android only
// The last parameter is an optional boolean value for isFullPath (defaults to false)
await flutterTts.synthesizeToFile("Hello World", Platform.isAndroid ? "tts.wav" : "tts.caf", false);

// Each voice is a Map containing at least these keys: name, locale
// - Windows (UWP voices) only: gender, identifier
// - iOS, macOS only: quality, gender, identifier
// - Android only: quality, latency, network_required, features 
List<Map> voices = await flutterTts.getVoices;

await flutterTts.setVoice({"name": "Karen", "locale": "en-AU"});
// iOS, macOS only
await flutterTts.setVoice({"identifier": "com.apple.voice.compact.en-AU.Karen"});

// iOS only
await flutterTts.setSharedInstance(true);

// Android only
await flutterTts.speak("Hello World", focus: true);

await flutterTts.setSilence(2);

await flutterTts.getEngines;

await flutterTts.getDefaultVoice;

await flutterTts.isLanguageInstalled("en-AU");

await flutterTts.areLanguagesInstalled(["en-AU", "en-US"]);

await flutterTts.setQueueMode(1);

await flutterTts.getMaxSpeechInputLength;

await flutterTts.setAudioAttributesForNavigation();
```

### Streams, Voices, Queue & SSML (v5.0.0+)

```dart
final FlutterTts flutterTts = FlutterTts();

// Listen to strongly-typed broadcast streams
final stateSub = flutterTts.onStateChanged.listen((TtsState state) {
  debugPrint('State: $state');
});
final progressSub = flutterTts.onProgress.listen((TtsProgress p) {
  debugPrint('Word: ${p.word} (${p.start}-${p.end})');
});
final errorSub = flutterTts.onError.listen((TtsError err) {
  debugPrint('Error: ${err.message}');
});

// Strongly-typed voices and languages
final List<String> languages = await flutterTts.getLanguages;
final List<TtsVoice> voices = await flutterTts.getVoices;
if (voices.isNotEmpty) {
  await flutterTts.setVoice(voices.first);
}

// SSML (native on iOS 16+, macOS 13+, Windows, Linux; tag-stripped fallback elsewhere)
await flutterTts.speakSsml('<speak>Hello <break time="250ms"/> world!</speak>');

// Cross-platform FIFO queue
await flutterTts.enqueueAll(['First sentence.', 'Second sentence.']);
```

### Linux Setup

Install `speech-dispatcher` development headers before building on Linux:

```bash
sudo apt install libspeechd-dev speech-dispatcher
```

### Listening for platform calls (Legacy `@Deprecated` Callbacks)

```dart
flutterTts.setStartHandler(() {
  setState(() {
    ttsState = TtsState.playing;
  });
});

flutterTts.setCompletionHandler(() {
  setState(() {
    ttsState = TtsState.stopped;
  });
});

flutterTts.setProgressHandler((String text, int startOffset, int endOffset, String word) {
  setState(() {
    _currentWord = word;
  });
});

flutterTts.setErrorHandler((msg) {
  setState(() {
    ttsState = TtsState.stopped;
  });
});

flutterTts.setCancelHandler((msg) {
  setState(() {
    ttsState = TtsState.stopped;
  });
});

// Android, iOS and Web
flutterTts.setPauseHandler((msg) {
  setState(() {
    ttsState = TtsState.paused;
  });
});

flutterTts.setContinueHandler((msg) {
  setState(() {
    ttsState = TtsState.continued;
  });
});

```

## Running Tests

```bash
# Static analysis
flutter analyze

# Dart VM unit tests
flutter test

# Web (Chrome) unit tests
flutter test --platform chrome test/fiskindal_tts_web_test.dart

# Example widget tests
cd example && flutter test

# Real-engine macOS integration tests
cd example && flutter test integration_test/tts_integration_test.dart -d macos

# Android native JUnit / Robolectric tests
cd example/android && ./gradlew :fiskindal_tts:testDebugUnitTest --console=plain
```

## Getting Started

For help getting started with Flutter, view our online
[documentation](https://flutter.dev/).

For help on editing plugin code, view the [documentation](https://flutter.dev/platform-plugins/#edit-code).
