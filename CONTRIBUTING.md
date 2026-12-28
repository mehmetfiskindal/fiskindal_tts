# Contributing to fiskindal_tts

Thank you for your interest in contributing to `fiskindal_tts`! All contributors are expected to follow our [Code of Conduct](CODE_OF_CONDUCT.md).

## Development Prerequisites

- **Dart SDK:** `>=3.4.0 <4.0.0` (with Flutter installed)
- **Android:** Android SDK 36, `minSdkVersion 24`, JDK 11 (Kotlin `2.2.20`, AGP `8.13.0`)
- **iOS / macOS:** Xcode and CocoaPods (iOS 12.0+, macOS 10.15+)
- **Windows:** Visual Studio with C++20 toolchain and `nuget.exe` on `PATH`
- **Linux:** `libspeechd-dev` and `speech-dispatcher`:
  ```bash
  sudo apt install libspeechd-dev speech-dispatcher
  ```
- **Web:** Chrome (for running Web unit tests)

## Repository Structure

```text
lib/
  fiskindal_tts.dart                         # Public strongly-typed FlutterTts facade
  fiskindal_tts_web.dart                     # Web implementation (dart:js_interop)
  interop_types.dart                         # Web JS interop bindings
  src/
    models/                                  # TtsVoice, TtsState, TtsProgress, TtsError, enums
    platform_interface/                      # FiskindalTtsPlatform & MethodChannelFiskindalTts
    queue/                                   # Cross-platform FIFO TtsQueueController
    utils/                                   # SsmlUtils
android/                                     # Kotlin Android plugin & JUnit/Robolectric tests
ios/                                         # Swift iOS plugin, PrivacyInfo & XCTest suite
macos/                                       # Swift macOS plugin, PrivacyInfo & XCTest suite
windows/                                     # C++20 Windows (UWP & Win32) plugin
linux/                                       # C++ Linux speech-dispatcher plugin
test/                                        # Dart VM & Web unit tests
example/                                     # Cross-platform demo app, widget & integration tests
```

## Code Style & Static Analysis

Root analysis is strictly configured in [analysis_options.yaml](analysis_options.yaml):

- `package:lints/recommended.yaml`
- `strict-casts: true`
- `strict-inference: true`
- `strict-raw-types: true`
- Errors on `unused_import`, `unused_local_variable`, and `dead_code`

Always keep `flutter analyze` clean before submitting a pull request.

## Testing Before Opening a PR

Run the checks relevant to the platforms you modified:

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

Native Apple unit tests are wired via the `Tests` `test_spec` in [ios/fiskindal_tts.podspec](ios/fiskindal_tts.podspec) and [macos/fiskindal_tts.podspec](macos/fiskindal_tts.podspec).

## Submitting Issues & Pull Requests

- **Issues:** Use the bug report or feature request forms in `.github/ISSUE_TEMPLATE/` and include your `fiskindal_tts` version, `flutter --version`, and affected platform(s).
- **Pull requests:**
  - Keep changes focused and include tests for new behavior or bug fixes.
  - Update [README.md](README.md) and [CHANGELOG.md](CHANGELOG.md) when changing public APIs or platform behavior.
  - Follow the checklist in [.github/PULL_REQUEST_TEMPLATE.md](.github/PULL_REQUEST_TEMPLATE.md).
  - Do not commit generated/ephemeral build files.
