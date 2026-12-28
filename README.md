# fiskindal_tts

[![pub package](https://img.shields.io/pub/v/fiskindal_tts.svg?style=for-the-badge&colorB=green)](https://pub.dev/packages/fiskindal_tts)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg?style=for-the-badge)](LICENSE)

A strongly-typed Flutter Text-to-Speech plugin for **Android**, **iOS**, **macOS**, **Windows**, **Linux**, and **Web**, built on `plugin_platform_interface`.

## Platform Support Matrix

| Feature | Android | iOS | macOS | Windows (UWP & Win32) | Linux (`speech-dispatcher`) | Web (WASM-ready) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **Min OS / Requirements** | API 24 (`compileSdk 36`) | iOS 12.0+ | macOS 10.15+ | C++20 / `nuget.exe` | `libspeechd-dev` | Web Speech API (`dart:js_interop`) |
| `speak`, `stop` | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| `pause` | ✅ (API 26+) | ✅ | ✅ | ✅ | ✅ | ✅ |
| `speakSsml` | Plain-text fallback | ✅ (iOS 16+)* | ✅ (macOS 13+)* | ✅ | ✅ | Plain-text fallback |
| Cross-platform FIFO queue (`enqueue`, `enqueueAll`, `clearQueue`) | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| `getLanguages`, `setLanguage`, `isLanguageAvailable` | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| `getVoices`, `setVoice`, `clearVoice` | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| `setSpeechRate`, `getSpeechRateValidRange`, `setVolume`, `setPitch` | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| `awaitSpeakCompletion` | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| `synthesizeToFile` & `awaitSynthCompletion` | ✅ | ✅ | ✅ | ✅ | ❌ | ❌ |
| Word-level `onProgress` stream | ✅ | ✅ | ✅ | ✅ | ❌ | ✅ (native voices) |
| `onStateChanged`, `onError`, `onQueueLengthChanged` streams | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| `onSynthStateChanged` stream | ✅ | ✅ | ✅ | ✅ | ❌ | ❌ |
| `focus` param on `speak` / `speakSsml` | ✅ | Ignored | Ignored | Ignored | Ignored | Ignored |
| `setSilence`, `setQueueMode`, `getMaxSpeechInputLength` | ✅ | ❌ | ❌ | ❌ | ❌ | ❌ |
| `getEngines`, `setEngine`, `getDefaultEngine`, `getDefaultVoice` | ✅ | ❌ | ❌ | ❌ | ❌ | ❌ |
| `isLanguageInstalled`, `areLanguagesInstalled` | ✅ | ❌ | ❌ | ❌ | ❌ | ❌ |
| `setAudioAttributesForNavigation` | ✅ | ❌ | ❌ | ❌ | ❌ | ❌ |
| `autoStopSharedSession` | ❌ | ✅ | ✅ | ❌ | ❌ | ❌ |
| `setSharedInstance`, `setIosAudioCategory` | ❌ | ✅ | ❌ | ❌ | ❌ | ❌ |

\* On Apple OS versions older than iOS 16 / macOS 13 (or if SSML parsing fails), `speakSsml` automatically falls back to tag-stripped plain text. Android and Web strip SSML tags via `SsmlUtils.stripTags`.

## Installation

**Requirements:** Dart SDK `>=3.4.0 <4.0.0`.

Add `fiskindal_tts` to your `pubspec.yaml`:

```yaml
dependencies:
  flutter:
    sdk: flutter
  fiskindal_tts: ^5.0.0
```

Or install it from the command line:

```bash
flutter pub add fiskindal_tts
```

## Quick Start

```dart
import 'dart:async';

import 'package:fiskindal_tts/fiskindal_tts.dart';
import 'package:flutter/foundation.dart';

class TtsExampleController {
  TtsExampleController() {
    _stateSub = _tts.onStateChanged.listen((TtsState state) {
      debugPrint('TTS state: $state');
    });
    _progressSub = _tts.onProgress.listen((TtsProgress progress) {
      debugPrint('Word: "${progress.word}" (${progress.start}-${progress.end})');
    });
    _errorSub = _tts.onError.listen((TtsError error) {
      debugPrint('TTS error (synth=${error.isSynth}): ${error.message}');
    });
  }

  final FlutterTts _tts = FlutterTts();
  StreamSubscription<TtsState>? _stateSub;
  StreamSubscription<TtsProgress>? _progressSub;
  StreamSubscription<TtsError>? _errorSub;

  Future<void> playSample() async {
    await _tts.setLanguage('en-US');
    await _tts.setSpeechRate(0.5);
    await _tts.setVolume(1.0);
    await _tts.setPitch(1.0);

    final bool started = await _tts.speak('Hello World');
    debugPrint('Speak started: $started');
  }

  Future<void> pause() => _tts.pause();

  Future<void> stop() => _tts.stop();

  void dispose() {
    _stateSub?.cancel();
    _progressSub?.cancel();
    _errorSub?.cancel();
    _tts.dispose();
  }
}
```

Always cancel your stream subscriptions and call `flutterTts.dispose()` when the owning widget or controller is disposed so resources and queue state are released cleanly.

## API Guide

### Broadcast Streams

`FlutterTts` exposes strongly-typed broadcast streams:

- `onStateChanged` (`Stream<TtsState>`): Emits `playing`, `stopped`, `paused`, `continued`, and `cancelled`.
- `onSynthStateChanged` (`Stream<TtsSynthState>`): Emits `started` and `completed` for `synthesizeToFile` operations.
- `onProgress` (`Stream<TtsProgress>`): Emits word-level progress with `text`, `start`, `end`, and `word`.
- `onError` (`Stream<TtsError>`): Emits `message` and `isSynth` (`true` for synthesis errors, `false` for playback errors).
- `onQueueLengthChanged` (`Stream<int>`): Emits pending item count updates for the cross-platform speech queue.

### Languages & Strongly-Typed Voices

```dart
final List<String> languages = await flutterTts.getLanguages;
final bool available = await flutterTts.isLanguageAvailable('en-US');

final List<TtsVoice> voices = await flutterTts.getVoices;
if (voices.isNotEmpty) {
  await flutterTts.setVoice(voices.first);
}

// Or construct a TtsVoice manually:
await flutterTts.setVoice(
  const TtsVoice(
    name: 'Karen',
    locale: 'en-AU',
    identifier: 'com.apple.voice.compact.en-AU.Karen',
  ),
);

// Reset to the system default voice:
await flutterTts.clearVoice();
```

`TtsVoice` includes:

- Required: `name`, `locale`
- Optional metadata (availability varies by platform): `identifier`, `gender`, `quality`, `latency`, `networkRequired`, `features`
  - **Windows (UWP voices):** `gender`, `identifier`
  - **iOS & macOS:** `quality`, `gender`, `identifier`
  - **Android:** `quality`, `latency`, `networkRequired`, `features`

### Speech Rate, Volume, Pitch & Awaiting Completion

```dart
final SpeechRateValidRange range = await flutterTts.getSpeechRateValidRange;
debugPrint(
  'Rate range for ${range.platform.name}: '
  'min=${range.min}, normal=${range.normal}, max=${range.max}',
);

await flutterTts.setSpeechRate(range.normal);
await flutterTts.setVolume(1.0);
await flutterTts.setPitch(1.0);

// Wait for utterance playback to finish before speak() resolves:
await flutterTts.awaitSpeakCompletion(true);

// Wait for file synthesis to finish before synthesizeToFile() resolves:
await flutterTts.awaitSynthCompletion(true);
```

### SSML (`speakSsml`)

```dart
await flutterTts.speakSsml(
  '<speak>Hello <break time="250ms"/> world!</speak>',
);
```

Native SSML is used on iOS 16+, macOS 13+, Windows, and Linux (`libspeechd`). On Android, Web, and older Apple OS versions, markup tags are automatically stripped via `SsmlUtils.stripTags` and spoken as plain text.

### Cross-Platform Speech Queue

`FlutterTts` includes a built-in FIFO speech queue across all six platforms:

```dart
flutterTts.onQueueLengthChanged.listen((int pending) {
  debugPrint('Pending queued items: $pending');
});

await flutterTts.enqueue('First sentence.');
await flutterTts.enqueue(
  '<speak>Second <break time="200ms"/> sentence.</speak>',
  isSsml: true,
);
await flutterTts.enqueueAll(['Third sentence.', 'Fourth sentence.']);

debugPrint('Queue length: ${flutterTts.queueLength}');
debugPrint('Processing: ${flutterTts.isQueueProcessing}');
final List<TtsQueueItem> pending = flutterTts.pendingQueueItems;
debugPrint('First pending item: ${pending.firstOrNull}');

// Clear pending items (optionally stop the currently speaking utterance):
await flutterTts.clearQueue(stopCurrent: true);
```

Calling `flutterTts.stop()` also clears pending queued items so subsequent utterances do not fire after an explicit stop.

### Synthesize to File

Supported on **Android**, **iOS**, **macOS**, and **Windows**. The third positional argument (`isFullPath`) defaults to `false`:

```dart
import 'dart:io' show Platform;

final String fileName =
    Platform.isAndroid || Platform.isWindows ? 'tts.wav' : 'tts.caf';
await flutterTts.synthesizeToFile('Hello World', fileName, false);
```

### Platform Interface & Testing

`fiskindal_tts` follows Flutter's `plugin_platform_interface` pattern:

- `FiskindalTtsPlatform`: abstract platform interface base class.
- `MethodChannelFiskindalTts`: default `MethodChannel` implementation (`com.fiskindal.fiskindal_tts`).
- `FiskindalTtsWeb`: web implementation registered on Web builds.

For unit tests, inject a fake/mock implementation directly into `FlutterTts` or replace the global instance:

```dart
final FlutterTts tts = FlutterTts(platform: fakePlatform);
// Or globally:
FiskindalTtsPlatform.instance = fakePlatform;
```

## Platform Setup & Specifics

### Android

The plugin targets `compileSdk 36`, `minSdkVersion 24`, Kotlin `2.2.20`, AGP `8.13.0`, and Java `11`.

Set your app's `minSdkVersion` to at least `24` in `android/app/build.gradle`:

```groovy
minSdkVersion 24
```

Apps targeting Android 11+ (API 30+) must declare `TTS_SERVICE` intent visibility inside `<queries>` in `AndroidManifest.xml`:

```xml
<queries>
  <intent>
    <action android:name="android.intent.action.TTS_SERVICE" />
  </intent>
</queries>
```

#### Pausing on Android

Android's `TextToSpeech` API does not provide native pause support. This plugin implements a workaround using `onRangeStart()` to record the spoken index and re-speak the remaining text on resume. Because `onRangeStart()` requires API 26+, `pause()` works on Android 8.0 (API 26) and higher. If you use `start` and `end` offsets from `onProgress`, note that they reset relative to the remaining substring after resuming.

#### Android-Only APIs

```dart
// Request audio focus while speaking (Android only)
await flutterTts.speak('Hello World', focus: true);

// Silence duration (ms) before speaking
await flutterTts.setSilence(200);

// Engine inspection & selection
final List<String> engines = await flutterTts.getEngines;
final String? defaultEngine = await flutterTts.getDefaultEngine;
if (defaultEngine != null) {
  await flutterTts.setEngine(defaultEngine);
}

// Default voice
final TtsVoice? defaultVoice = await flutterTts.getDefaultVoice;

// Language installation checks
final bool installed = await flutterTts.isLanguageInstalled('en-AU');
final Map<String, bool> statuses =
    await flutterTts.areLanguagesInstalled(['en-AU', 'en-US']);

// Native Android queue mode (0 = QUEUE_FLUSH, 1 = QUEUE_ADD)
await flutterTts.setQueueMode(1);

// Maximum speech input length supported by the engine
final int? maxLength = await flutterTts.getMaxSpeechInputLength;

// Configure audio attributes for turn-by-turn navigation guidance
await flutterTts.setAudioAttributesForNavigation();
```

### iOS

- Minimum deployment target: **iOS 12.0+** (Swift `5.0`).
- Includes a bundled `PrivacyInfo.xcprivacy` manifest declaring no tracking and no collected data types.
- For Objective-C template Flutter projects using Swift plugins, see [Flutter#16049](https://github.com/flutter/flutter/issues/16049).

Configure shared audio session behavior and categories on iOS:

```dart
// Set shared AVAudioSession instance (iOS only)
await flutterTts.setSharedInstance(true);

// Control whether the shared audio session auto-stops (iOS and macOS)
await flutterTts.autoStopSharedSession(true);

// Configure AVAudioSession category, options, and optional mode (iOS only)
await flutterTts.setIosAudioCategory(
  IosTextToSpeechAudioCategory.ambient,
  [
    IosTextToSpeechAudioCategoryOptions.allowBluetooth,
    IosTextToSpeechAudioCategoryOptions.allowBluetoothA2DP,
    IosTextToSpeechAudioCategoryOptions.mixWithOthers,
  ],
  IosTextToSpeechAudioMode.voicePrompt,
);
```

Valid enum values:

- `IosTextToSpeechAudioCategory`: `ambientSolo`, `ambient`, `playback`, `playAndRecord`
- `IosTextToSpeechAudioCategoryOptions`: `mixWithOthers`, `duckOthers`, `interruptSpokenAudioAndMixWithOthers`, `allowBluetooth`, `allowBluetoothA2DP`, `allowAirPlay`, `defaultToSpeaker`
- `IosTextToSpeechAudioMode`: `defaultMode`, `gameChat`, `measurement`, `moviePlayback`, `spokenAudio`, `videoChat`, `videoRecording`, `voiceChat`, `voicePrompt`

### macOS

- Minimum deployment target: **macOS 10.15+** (Swift `5.0`).
- Includes a bundled `PrivacyInfo.xcprivacy` manifest declaring no tracking and no collected data types.
- Supports `autoStopSharedSession(bool)` and native SSML on **macOS 13+**.

### Windows

- Supports both **UWP** and **Win32** variants with C++20.
- **Build prerequisite:** `nuget.exe` must be available on your `PATH` so CMake can fetch `Microsoft.Windows.CppWinRT`.
- Supports `speakSsml`, `synthesizeToFile`, `awaitSynthCompletion`, and word-level `onProgress`.

### Linux

Install `speech-dispatcher` development headers before building on Linux:

```bash
sudo apt install libspeechd-dev speech-dispatcher
```

If `libspeechd-dev` is not installed at build time, the Linux plugin compiles in stub mode and method calls return a `SPEECHD_UNAVAILABLE` error.

### Web

- Built with `dart:js_interop` for full **WASM** compatibility.
- **Progress updates on Web:** Word-level `onProgress` (`onboundary`) events are only supported for native browser speech synthesis engines. Use the default browser engine when progress updates are required ([Chromium#41195426](https://issues.chromium.org/issues/41195426#comment8)).

## Migrating from v4.x to v5.0.0

| Area | v4.x | v5.0.0 |
| :--- | :--- | :--- |
| Return types | `Future<dynamic>` (often `0`/`1`) | Strongly-typed (`Future<bool>`, `Future<List<String>>`, `Future<String?>`, `Future<Map<String, bool>>`, `Future<void>`) |
| Voices | `List<Map>` / `Map<String, String>` | `List<TtsVoice>`, `TtsVoice?`, `setVoice(TtsVoice)` |
| Events | `set*Handler` callbacks | Broadcast streams (`onStateChanged`, `onSynthStateChanged`, `onProgress`, `onError`, `onQueueLengthChanged`) |
| Platform layer | Single `FlutterTts` class | `plugin_platform_interface` (`FiskindalTtsPlatform`, `MethodChannelFiskindalTts`, `FiskindalTtsWeb`) |
| Lifecycle | Manual handler clearing | Call `flutterTts.dispose()` when done |

### Legacy `@Deprecated` Callbacks

Legacy handler setters remain available (marked `@Deprecated`) during v5.x to ease migration. Note that `setStartHandler`, `setCompletionHandler`, `setPauseHandler`, `setContinueHandler`, and `setCancelHandler` all take a zero-argument `VoidCallback`:

```dart
flutterTts.setStartHandler(() {
  // Playing
});

flutterTts.setCompletionHandler(() {
  // Completed
});

flutterTts.setPauseHandler(() {
  // Paused
});

flutterTts.setContinueHandler(() {
  // Continued
});

flutterTts.setCancelHandler(() {
  // Cancelled
});

flutterTts.setProgressHandler(
  (String text, int startOffset, int endOffset, String word) {
    // Word progress
  },
);

flutterTts.setErrorHandler((dynamic message) {
  // Error
});
```

## Example App

See [example/lib/main.dart](example/lib/main.dart) for a full cross-platform demo app and [example/README.md](example/README.md) for run instructions.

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

Both `ios/fiskindal_tts.podspec` and `macos/fiskindal_tts.podspec` also define a CocoaPods `Tests` `test_spec` for native `XCTest` suites (`ios/Tests/SwiftFlutterTtsPluginTests.swift` and `macos/Tests/FlutterTtsPluginTests.swift`).

## Contributing & License

- [CONTRIBUTING.md](CONTRIBUTING.md) — development setup, code style, and pull request guidelines
- [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md) — community guidelines
- [CHANGELOG.md](CHANGELOG.md) — release history
- [LICENSE](LICENSE) — MIT License
