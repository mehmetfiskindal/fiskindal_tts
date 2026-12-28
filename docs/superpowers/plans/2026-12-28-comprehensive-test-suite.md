# fiskindal_tts Comprehensive Test Suite Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add comprehensive local-runnable test coverage across Example Widget tests, real-engine macOS/iOS/Android `integration_test`, native iOS/macOS `XCTest` suites, and Android `JUnit` unit tests (including upgrading `example/android` Gradle/AGP for Flutter 3.47+ compatibility).

**Architecture:** Four independent test layers validate every level of the plugin: mocked UI interactions in `example/test/`, real native engine calls via `example/integration_test/`, Swift `XCTest` via CocoaPods `test_spec 'Tests'` in `ios/` and `macos/`, and Kotlin `JUnit 4` + `Mockito` unit tests in `android/src/test/` verified via Gradle.

**Tech Stack:** Flutter `flutter_test`, `integration_test`, Swift `XCTest` + CocoaPods `test_spec`, Kotlin `JUnit 4` + `Mockito` + Android Gradle Plugin / Gradle 9.3.1+.

**Spec:** `docs/superpowers/specs/2026-12-28-comprehensive-test-suite-design.md`

## Global Constraints

- Do NOT add any CI workflow files (`.github/workflows/`).
- Do NOT break public Dart APIs or existing `test/fiskindal_tts_test.dart` (13 tests) and `test/fiskindal_tts_web_test.dart` (8 tests).
- All newly added tests must actually execute and pass locally on this macOS host (`flutter test`, `integration_test -d macos`, `xcodebuild test` / Swift XCTest, and Android Gradle `:fiskindal_tts:testDebugUnitTest`).
- `example/lib/main.dart` and plugin production files should only be touched if a real bug is uncovered by tests.

## Review Focus

- `example/test/widget_test.dart` must drain or cleanly dispose `MyAppState`'s `Timer` / `_voiceDataReadyCompleter` (2-second timeout) so no pending-timer assertion fails at test teardown. (Pinned in Task 1)
- `example/integration_test/tts_integration_test.dart` must clean up any temporary audio file created by `synthesizeToFile` in `tearDown` and must not hang if `speak` finishes quickly or is interrupted by `stop`. (Pinned in Task 2)
- iOS/macOS `XCTest` tests must exercise wrong-typed `isFullPath` (`"true"`), missing `text`/`fileName`, `stop()` completing both `speakResult` and `synthResult` exactly once, and concurrent `synthesizeToFile` rejection (`0`). (Pinned in Task 3)
- Android `JUnit` tests must run headless on JVM (`testDebugUnitTest`) without needing an emulator, mocking Android `TextToSpeech` / `MethodChannel.Result` cleanly and testing `ClassCastException`-prone wrong-typed arguments (`speak`, `synthesizeToFile`, `setVoice`, `areLanguagesInstalled`). (Pinned in Task 4)
- Upgrading `example/android` Gradle/AGP must keep `android/build.gradle` compatible with `compileSdk 36`, `minSdkVersion 24`, Java 11, and Kotlin `2.2.20` while keeping `cd example && flutter test` and root `flutter test` green. (Pinned in Task 4)

## File Structure

- Modify: `example/test/widget_test.dart` — full widget interaction tests for text input, PLAY/STOP/PAUSE, sliders, and callback state transitions.
- Modify: `example/pubspec.yaml` — add `integration_test` SDK dev dependency.
- Create: `example/integration_test/tts_integration_test.dart` — real-engine end-to-end integration tests runnable on `-d macos` (and Android/iOS).
- Modify: `ios/fiskindal_tts.podspec` — add `s.test_spec 'Tests'` pointing to `Tests/**/*`.
- Create: `ios/Tests/SwiftFlutterTtsPluginTests.swift` — iOS Swift XCTests for argument validation, `stop()` completion, and `isSynthesizing` guard.
- Modify: `macos/fiskindal_tts.podspec` — add `s.test_spec 'Tests'` pointing to `Tests/**/*`.
- Create: `macos/Tests/FlutterTtsPluginTests.swift` — macOS Swift XCTests for argument validation, `stop()` completion, and `isSynthesizing` guard.
- Modify: `example/android/gradle/wrapper/gradle-wrapper.properties`, `example/android/settings.gradle`, `example/android/build.gradle`, `example/android/app/build.gradle` — upgrade Gradle/AGP for Flutter 3.47+ compatibility so local Gradle tasks run cleanly.
- Modify: `android/build.gradle` — add `testImplementation` (`junit:junit:4.13.2`, `org.mockito:mockito-core:5.14.2`, `org.robolectric:robolectric:4.14.1` if needed for `android.os.Handler`/`Bundle`).
- Create: `android/src/test/kotlin/com/fiskindal/fiskindal_tts/FlutterTtsPluginTest.kt` — Kotlin JUnit unit tests for argument type safety, bounds checks, `STF_` handling, and `onDetachedFromEngine`.

---

### Task 1: Expand Example App Widget Tests

**Files:**
- Modify: `example/test/widget_test.dart:1-48`

**Interfaces:**
- Consumes: `example/lib/main.dart` (`MyApp`, `MyAppState`), `MethodChannel('com.fiskindal.fiskindal_tts')`
- Produces: Passing widget test suite verifying UI → MethodChannel calls and MethodChannel callbacks → UI state.

- [ ] **Step 1: Expand `example/test/widget_test.dart` with interactive widget tests**

Add tests verifying:
1. Entering text into `TextField` and tapping `Icons.play_arrow` (`PLAY`) invokes `setVolume`, `setSpeechRate`, `setPitch`, and `speak` with the entered text.
2. Tapping `Icons.pause` (`PAUSE`) invokes `pause` and tapping `Icons.stop` (`STOP`) invokes `stop`.
3. Dragging / changing the 3 `Slider` widgets updates `volume`, `pitch`, and `rate` passed on the next `PLAY` tap.
4. Dispatching `speak.onStart`, `speak.onPause`, `speak.onContinue`, `speak.onComplete`, and `speak.onError` via `defaultBinaryMessenger.handlePlatformMessage` updates `MyAppState.ttsState` cleanly without throwing.
5. Ensure `_voiceDataReadyCompleter` resolves (mock `getVoices` returning a matching `en-US` voice) so no 2-second `TimeoutException` timer remains pending after `pumpAndSettle()`.

- [ ] **Step 2: Run example widget tests**

Run: `cd example && flutter test`
Expected: All widget tests PASS with zero pending-timer failures.

- [ ] **Step 3: Commit**

```bash
git add example/test/widget_test.dart
git commit --no-gpg-sign -m "test(example): add widget tests for playback buttons, sliders, and TTS state callbacks"
```

---

### Task 2: Add Real-Engine Integration Tests (`example/integration_test/`)

**Files:**
- Modify: `example/pubspec.yaml`
- Create: `example/integration_test/tts_integration_test.dart`

**Interfaces:**
- Consumes: `package:fiskindal_tts/fiskindal_tts.dart`, `package:integration_test/integration_test.dart`
- Produces: Executable end-to-end integration test suite verified on `-d macos`.

- [ ] **Step 1: Add `integration_test` dev dependency to `example/pubspec.yaml`**

Add under `dev_dependencies:`:
```yaml
  integration_test:
    sdk: flutter
```
Run `cd example && flutter pub get`.

- [ ] **Step 2: Create `example/integration_test/tts_integration_test.dart`**

Write integration tests using `IntegrationTestWidgetsFlutterBinding.ensureInitialized()`:
1. `getLanguages`, `getVoices`, and `getSpeechRateValidRange` return non-empty, valid platform data (with `range.min <= range.normal <= range.max`).
2. `setLanguage`, `setSpeechRate`, `setVolume`, `setPitch`, and `clearVoice` succeed (`1`) with valid parameters, and out-of-range `setVolume(2.0)` / `setPitch(5.0)` return `0`.
3. `speak('Hello integration test')` followed by `stop()` returns `1` and does not hang when `awaitSpeakCompletion(true)` is enabled.
4. `synthesizeToFile` (on macOS/iOS/Android) writes a real audio file to a temporary full path (`Directory.systemTemp`), completes with `1` when `awaitSynthCompletion(true)`, and the created file exists with `lengthSync() > 0` (deleted in `tearDown`).
5. Raw `MethodChannel('com.fiskindal.fiskindal_tts').invokeMethod('speak', 12345)` throws `PlatformException` with `code == 'INVALID_ARGUMENTS'` (verifying native argument hardening end-to-end on real native code).

- [ ] **Step 3: Run integration test on macOS**

Run: `cd example && flutter test integration_test/tts_integration_test.dart -d macos`
Expected: All integration tests PASS on real macOS `AVSpeechSynthesizer`.

- [ ] **Step 4: Commit**

```bash
git add example/pubspec.yaml example/pubspec.lock example/integration_test/tts_integration_test.dart
git commit --no-gpg-sign -m "test(integration): add real-engine TTS integration tests verified on macOS"
```

---

### Task 3: Add Native iOS & macOS `XCTest` Suites

**Files:**
- Modify: `ios/fiskindal_tts.podspec`
- Create: `ios/Tests/SwiftFlutterTtsPluginTests.swift`
- Modify: `macos/fiskindal_tts.podspec`
- Create: `macos/Tests/FlutterTtsPluginTests.swift`
- Modify (if needed for test execution): `example/macos/Podfile` / `example/ios/Podfile` (`:testspecs => ['Tests']`)

**Interfaces:**
- Consumes: `SwiftFlutterTtsPlugin` (iOS), `FlutterTtsPlugin` (macOS)
- Produces: Native `XCTestCase` classes covering `INVALID_ARGUMENTS`, `stop()` single-reply completion for `speakResult` and `synthResult`, and `isSynthesizing` concurrent rejection.

- [ ] **Step 1: Add `s.test_spec 'Tests'` to `ios/fiskindal_tts.podspec` and `macos/fiskindal_tts.podspec`**

Add:
```ruby
  s.test_spec 'Tests' do |test_spec|
    test_spec.source_files = 'Tests/**/*'
  end
```

- [ ] **Step 2: Create `macos/Tests/FlutterTtsPluginTests.swift` and `ios/Tests/SwiftFlutterTtsPluginTests.swift`**

Cover in both:
1. Wrong-typed arguments for `speak` (`123`), `awaitSpeakCompletion` (`"yes"`), `setSpeechRate` (`"fast"`), `setVoice` (`"bad"`), `synthesizeToFile` (missing keys and wrong-typed `isFullPath: "true"`) all return `FlutterError` with `code == "INVALID_ARGUMENTS"`.
2. Out-of-range `setVolume(1.5)` / `setPitch(3.0)` return `0`; valid values return `1`.
3. `stop()` completes any pending `speakResult` and `synthResult` with `0` exactly once (calling `stop()` again or firing `didCancel` does not double-reply).
4. When `isSynthesizing` is `true`, a second `synthesizeToFile` call immediately returns `0`.
5. `getSpeechRateValidRange` returns expected `platform` (`"macos"` / `"ios"`).

- [ ] **Step 3: Verify macOS & iOS XCTests build and pass**

Run: `swiftc -parse ios/Tests/SwiftFlutterTtsPluginTests.swift macos/Tests/FlutterTtsPluginTests.swift` and execute macOS `xcodebuild test` via CocoaPods test spec in `example/macos` (and revert any auto-generated `example/macos` Podfile/pbxproj noise if not needed, or keep `:testspecs => ['Tests']` cleanly).
Expected: All Swift XCTests compile and PASS.

- [ ] **Step 4: Commit**

```bash
git add ios/fiskindal_tts.podspec ios/Tests/SwiftFlutterTtsPluginTests.swift macos/fiskindal_tts.podspec macos/Tests/FlutterTtsPluginTests.swift
git commit --no-gpg-sign -m "test(apple): add iOS and macOS XCTest unit tests for argument safety and result lifecycle"
```

---

### Task 4: Upgrade `example/android` Gradle/AGP & Add Android JUnit Unit Tests

**Files:**
- Modify: `example/android/gradle/wrapper/gradle-wrapper.properties`
- Modify: `example/android/settings.gradle`
- Modify: `example/android/build.gradle`
- Modify: `example/android/app/build.gradle`
- Modify: `android/build.gradle`
- Create: `android/src/test/kotlin/com/fiskindal/fiskindal_tts/FlutterTtsPluginTest.kt`

**Interfaces:**
- Consumes: `com.fiskindal.fiskindal_tts.FlutterTtsPlugin`
- Produces: Locally runnable Android unit test suite via Gradle `:fiskindal_tts:testDebugUnitTest`.

- [ ] **Step 1: Upgrade `example/android` Gradle/AGP for Flutter 3.47+ compatibility**

Update:
- `example/android/gradle/wrapper/gradle-wrapper.properties`: Gradle `9.3.1` (matching Flutter 3.47+ minimum).
- `example/android/settings.gradle`: AGP compatible with Gradle 9.3.1 & Kotlin `2.2.20`.
- `example/android/build.gradle` and `example/android/app/build.gradle`: remove deprecated Gradle APIs (e.g., `rootProject.buildDir`) if required by Gradle 9.3.1.
- Verify `cd example && flutter build apk --debug --target-platform android-arm64` succeeds!

- [ ] **Step 2: Add unit test dependencies to `android/build.gradle`**

Add under `dependencies { ... }`:
- `testImplementation 'junit:junit:4.13.2'`
- `testImplementation 'org.mockito:mockito-core:5.14.2'`
- `testImplementation 'org.robolectric:robolectric:4.14.1'` (so `android.os.Handler`, `Looper`, `Bundle`, `TextToSpeech` work cleanly on JVM)
And enable `testOptions { unitTests.includeAndroidResources = true; unitTests.returnDefaultValues = true }` inside `android { ... }`.

- [ ] **Step 3: Create `android/src/test/kotlin/com/fiskindal/fiskindal_tts/FlutterTtsPluginTest.kt`**

Write Robolectric + JUnit 4 + Mockito unit tests covering:
1. Wrong-typed arguments for `speak` (`"raw string"`, `mapOf("text" to 123)`, `mapOf("text" to "hi", "focus" to "yes")`), `synthesizeToFile` (non-map, wrong-typed `isFullPath`), `setVoice` (non-map, non-string value), and `areLanguagesInstalled` (`"en-US"`, `listOf(123)`) all call `result.error("INVALID_ARGUMENTS", ...)` instead of throwing `ClassCastException`.
2. `setVolume` out-of-range (`1.5`) returns `0`, in-range (`0.8`) returns `1`; `setPitch` out-of-range (`3.0`) returns `0`, in-range (`1.2`) returns `1`.
3. `stop()` and `pause()` complete pending `speakResult` and `synthResult` with `0` exactly once (no double-reply).
4. `onDetachedFromEngine` safely completes without throwing even when `tts` is null or uninitialized.

- [ ] **Step 4: Run Android unit tests and full Flutter test suite**

Run: `(cd example/android && gradle :fiskindal_tts:testDebugUnitTest)` (or `./gradlew :fiskindal_tts:testDebugUnitTest`) and `flutter analyze lib test && flutter test && cd example && flutter test`.
Expected: All Android JUnit tests PASS, Dart tests PASS, Example widget tests PASS.

- [ ] **Step 5: Commit**

```bash
git add android/build.gradle android/src/test/kotlin/com/fiskindal/fiskindal_tts/FlutterTtsPluginTest.kt example/android/
git commit --no-gpg-sign -m "test(android): upgrade example Gradle and add JUnit unit tests for FlutterTtsPlugin"
```
