# fiskindal_tts Example

A cross-platform Flutter example application demonstrating the v5.0.0 API of [`fiskindal_tts`](../README.md).

## What It Demonstrates

- Stream-based playback state (`onStateChanged`) and error handling (`onError`)
- Strongly-typed voice selection (`getVoices`, `getDefaultVoice`, `setVoice`)
- Android TTS engine selection (`getEngines`, `getDefaultEngine`, `setEngine`)
- Language listing and Android installation status checks
- Live volume, pitch, and speech rate sliders
- `speak`, `pause`, `stop`, and `awaitSpeakCompletion(true)`
- Clean teardown with stream subscription cancellation and `flutterTts.dispose()`

## Running the Example

From the `example/` directory:

```bash
flutter pub get
flutter run
```

Target a specific platform with `-d`:

```bash
flutter run -d chrome   # Web
flutter run -d macos    # macOS
flutter run -d linux    # Linux
flutter run -d windows  # Windows
```

### Platform Prerequisites

- **Android:** API 24+ (pause requires API 26+).
- **iOS / macOS:** Xcode with CocoaPods (iOS 12.0+, macOS 10.15+).
- **Linux:** Install `libspeechd-dev` and `speech-dispatcher` (`sudo apt install libspeechd-dev speech-dispatcher`).
- **Windows:** Ensure `nuget.exe` is on your `PATH`.

For full platform setup details, see the root [README.md](../README.md).

## Running Example Tests

```bash
# Widget tests
flutter test

# Real-engine macOS integration tests
flutter test integration_test/tts_integration_test.dart -d macos
```
