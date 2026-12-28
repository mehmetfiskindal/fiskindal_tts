# fiskindal_tts Stability & Reliability Fixes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Eliminate preventable native crashes, hung `Future`s, resource leaks, multi-instance callback collisions, and Web return-value inconsistencies across Dart and all 5 supported platforms (Android, iOS, macOS, Windows, Web) without breaking the existing public Dart API.

**Architecture:** Each platform layer is hardened independently around the shared `com.fiskindal.fiskindal_tts` MethodChannel contract. Dart introduces a `WeakReference<FlutterTts>` instance registry with optional `dispose()` and safe progress parsing; Android, iOS, macOS, Windows, and Web each enforce single-reply `Result` completion helpers, safe argument validation, concurrency guards, and deterministic resource teardown.

**Tech Stack:** Dart (`>=3.4.0 <4.0.0`, `flutter_test`), Kotlin (`2.2.20`, Android SDK 24–36), Swift (`5.0`, iOS 12+, macOS 10.15+), C++17 (Windows WinRT UWP & Win32 SAPI), Dart JS Interop (`dart:js_interop`).

**Spec:** `docs/superpowers/specs/2026-12-28-stability-reliability-fixes-design.md`

## Global Constraints

- Public Dart API signatures, `MethodChannel('com.fiskindal.fiskindal_tts')`, and method names must remain 100% backward-compatible (no breaking changes).
- `analysis_options.yaml` enforces `strict-casts: true`, `strict-inference: true`, `strict-raw-types: true`; `flutter analyze lib test` and `flutter test` must pass with zero issues.
- Android: `minSdkVersion 24`, `compileSdk 36`, Kotlin `2.2.20`, Java 11; `onRangeStart` is API 26+ only.
- iOS: deployment target `12.0`, Swift `5.0`; `AVSpeechSynthesizer.write` is iOS 13+, `AVAudioFormat` float32 fix is iOS 17+.
- macOS: deployment target `10.15`, Swift `5.0`; `AVSpeechSynthesizer.write` is macOS 10.15+, premium voice quality is macOS 13.0+, `AVAudioFormat` float32 fix is macOS 14.0+.
- Windows: both `#if defined(WINAPI_FAMILY) && (WINAPI_FAMILY == WINAPI_FAMILY_DESKTOP_APP)` (UWP) and `#else` (Win32 SAPI) branches must remain syntactically and semantically valid; macOS host cannot compile Windows C++ locally, so static verification is required.
- Web: use `dart:js_interop` and `dart:js_interop_unsafe` only (never `dart:html` or `dart:js`).
- Never reply twice to a `MethodChannel.Result` / `FlutterResult` / `Completer` (exactly-once completion).

## Review Focus

- Calling `dispose()` on a `FlutterTts` instance **from inside** one of its own callbacks (e.g. `completionHandler`) must not throw `ConcurrentModificationError` and must still deliver the event to other active instances. (Pinned in Task 1)
- Calling `dispose()` twice on the same `FlutterTts` instance must be an idempotent no-op and must not remove other active instances or crash. (Pinned in Task 1)
- Receiving malformed `speak.onProgress` payloads (non-Map, missing keys, or non-integer `start`/`end` strings like `'abc'`) must not throw `TypeError` or `FormatException`. (Pinned in Task 1)
- Calling `setVoice` / `synthesizeToFile` / `speak` with missing or wrong-typed arguments on Android, iOS, macOS, or Windows must return a structured error or `0` instead of crashing via `!!`, `as!`, or `std::get` bad_variant_access. (Pinned in Tasks 3, 4, 5, 6)
- On iOS/macOS, calling `stop()` while `awaitSpeakCompletion(true)` is active must complete `speakResult(0)` even if `AVSpeechSynthesizerDelegate.didCancel` is delayed or not invoked, without causing a double-reply when `didCancel` later fires. (Pinned in Tasks 4 & 5)

## File Structure

- Modify: `lib/fiskindal_tts.dart` — `WeakReference<FlutterTts>` multi-instance dispatcher, `dispose()`, safe `speak.onProgress` parsing, `debugPrint`.
- Modify: `test/fiskindal_tts_test.dart` — regression tests for multi-instance dispatch, `dispose()` (including re-entrant & double `dispose()`), and malformed `speak.onProgress`.
- Modify: `lib/fiskindal_tts_web.dart` — consistent `speak` return values (`1`/`0`), paused different-text handling, `setVoice` lang sync, null-safe `_isLanguageAvailable`, `debugPrint`.
- Modify: `android/src/main/kotlin/com/fiskindal/fiskindal_tts/FlutterTtsPlugin.kt` — safe argument extraction, bounds-checked `onProgress`/`pause`, single-reply `completeSpeakResult`/`completeSynthResult`, retry cap, `synthesizeToFile` error & PFD cleanup, safe `onDetachedFromEngine`.
- Modify: `ios/Classes/SwiftFlutterTtsPlugin.swift` — `guard let` argument parsing, single-reply result helpers, `isSynthesizing` guard + async `synthesizeToFile` completion on `frameLength == 0` / error, log cleanup.
- Modify: `macos/Classes/FlutterTtsPlugin.swift` — parity with iOS fixes + macOS 14.0+ `AVAudioFormat` fix + dead code removal.
- Modify: `windows/flutter_tts_plugin.cpp` — Win32 mutex-protected `speakResult` completion, `stop()` wait-handle cleanup, `CComPtr<ISpObjectToken>` & `GetStringValue` null guards, UWP `MediaEnded` token revocation, `asyncSpeak` exception handling, `arguments()` null checks.

---

### Task 1: Dart Multi-Instance `WeakReference` Registry, `dispose()`, and Safe Progress Parsing

**Files:**
- Modify: `lib/fiskindal_tts.dart:1-667`
- Test: `test/fiskindal_tts_test.dart:1-200`

**Interfaces:**
- Consumes: `MethodChannel('com.fiskindal.fiskindal_tts')`
- Produces:
  - `FlutterTts.dispose() -> void`
  - `FlutterTts.platformCallHandler(MethodCall call) -> Future<dynamic>` (preserved public signature)
  - `FlutterTts._handlePlatformCall(MethodCall call) -> Future<void>` (internal static dispatcher)

- [ ] **Step 1: Write failing tests in `test/fiskindal_tts_test.dart`**

Add a new `group('Multi-instance & lifecycle', ...)` covering:
1. Two live `FlutterTts` instances both receive `speak.onStart`, `speak.onProgress`, `speak.onComplete`, and `speak.onError` dispatched over the `MethodChannel` (`TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(...)` using `StandardMethodCodec().encodeMethodCall(...)`).
2. Calling `first.dispose()` stops `first` from receiving further events while `second` continues receiving them; calling `first.dispose()` a second time is a safe no-op; calling `second.dispose()` leaves no active handler.
3. Calling `first.dispose()` from inside `first.completionHandler` does not throw `ConcurrentModificationError` and `second.completionHandler` still runs for the same event.
4. Sending malformed `speak.onProgress` arguments (`'not_a_map'`, `<String, dynamic>{'text': 'hi'}`, `<String, dynamic>{'text': 'hi', 'start': 'bad', 'end': '2', 'word': 'h'}`) does not throw and does not invoke `progressHandler`.
5. Update `tearDown()` in `test/fiskindal_tts_test.dart` to call `flutterTts.dispose()` so test instances do not leak across test cases.

- [ ] **Step 2: Run tests to verify they fail**

Run: `flutter test test/fiskindal_tts_test.dart`
Expected: FAIL (missing `dispose`, second instance clobbers first instance's channel handler, malformed `onProgress` throws).

- [ ] **Step 3: Implement multi-instance `WeakReference` registry, `dispose()`, safe `onProgress`, and `debugPrint` in `lib/fiskindal_tts.dart`**

In `lib/fiskindal_tts.dart`:
- Import `debugPrint` from `package:flutter/foundation.dart` (alongside `kIsWeb`).
- Add static fields on `FlutterTts`:
  - `static final List<WeakReference<FlutterTts>> _instances = <WeakReference<FlutterTts>>[];`
  - `static bool _isChannelHandlerRegistered = false;`
- In `FlutterTts()` constructor: prune dead refs (`_instances.removeWhere((ref) => ref.target == null)`), add `WeakReference<FlutterTts>(this)`, and if `!_isChannelHandlerRegistered`, register `_channel.setMethodCallHandler(_handlePlatformCall)` and set `_isChannelHandlerRegistered = true`.
- Implement `static Future<void> _handlePlatformCall(MethodCall call) async`:
  - Collect live targets into a snapshot `List<FlutterTts>` while removing dead `WeakReference` entries.
  - If snapshot is empty, unregister `_channel.setMethodCallHandler(null)` and set `_isChannelHandlerRegistered = false`.
  - Otherwise iterate the snapshot and `await instance.platformCallHandler(call)` for each live instance (skipping any instance already disposed during an earlier callback in the same loop by tracking `bool _disposed = false`).
- Implement `void dispose()`:
  - If `_disposed` is true, return immediately.
  - Set `_disposed = true`, null out all 7 handler callbacks, remove any `WeakReference` whose `target == null || identical(target, this)`.
  - If `_instances.isEmpty` and `_isChannelHandlerRegistered`, call `_channel.setMethodCallHandler(null)` and set `_isChannelHandlerRegistered = false`.
- In `platformCallHandler`:
  - Guard `case 'speak.onProgress':` so `call.arguments` must be `Map<dynamic, dynamic>`, `text` and `word` non-null, and `int.tryParse(args['start']?.toString() ?? '')` / `int.tryParse(args['end']?.toString() ?? '')` both non-null before invoking `progressHandler!`.
- Replace both `print(...)` calls (`setIosAudioCategory` catch block and `platformCallHandler` default branch) with `debugPrint(...)`.

- [ ] **Step 4: Run analyzer and tests**

Run: `flutter analyze lib test && flutter test`
Expected: `No issues found!` and all tests PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/fiskindal_tts.dart test/fiskindal_tts_test.dart
git commit -m "fix(dart): support multi-instance WeakReference dispatch, dispose(), and safe progress parsing"
```

---

### Task 2: Web Implementation Consistency & Edge-Case Hardening

**Files:**
- Modify: `lib/fiskindal_tts_web.dart:1-290`

**Interfaces:**
- Consumes: `lib/interop_types.dart` (`synth`, `SpeechSynthesisUtterance`, `SpeechSynthesisVoice`)
- Produces: `FlutterTtsPlugin.handleMethodCall(MethodCall call) -> Future<dynamic>` returning `1` on accepted `speak` (when not awaiting completion) and `0` when rejected (empty text or already speaking).

- [ ] **Step 1: Audit `lib/fiskindal_tts_web.dart` against Spec Section 5.6**

Verify every branch of `handleMethodCall`, `_speak`, `_stop`, `_setVoice`, `_isLanguageAvailable`, and constructor logging.

- [ ] **Step 2: Implement Web fixes in `lib/fiskindal_tts_web.dart`**

- Import `debugPrint` from `package:flutter/foundation.dart` and replace `print(...)` in constructor with `debugPrint(...)`.
- Add helper `void _completeSpeechCompleter(int value)` that completes `_speechCompleter` if non-null and `!isCompleted`, then sets `_speechCompleter = null`. Use it in `onEnd` (`1`), `onError` (`0`), `_stop` (`0`), and paused-text-change (`0`).
- In `handleMethodCall` `case 'speak':`:
  - Extract `final text = call.arguments as String?;`.
  - If `text == null || text.isEmpty`, return `0`.
  - If `isPlaying || isContinued`, return `0` (do not touch active `_speechCompleter`).
  - If `isPaused`:
    - If `utterance.text == text`: call `synth.resume()`. If `awaitSpeakCompletion`, reuse active `_speechCompleter` (or create one if null) and return its `future`; else return `1`.
    - If `utterance.text != text`: call `_completeSpeechCompleter(0)`, `t?.cancel()`, `synth.cancel()`, `ttsState = TtsState.stopped`, then fall through to start speaking the new `text`.
  - If `isStopped`:
    - If `awaitSpeakCompletion`, create `_speechCompleter = Completer<int>()`.
    - Set `utterance.text = text;` and call `synth.speak(utterance);`.
    - Return `awaitSpeakCompletion ? _speechCompleter!.future : 1`.
- In `_setVoice(Map<String?, String?> voice)`: when a matching voice is found, set both `utterance.voice = targetList.first;` and `utterance.lang = targetList.first.lang;`.
- In `_isLanguageAvailable(String? language)`: if `language == null || language.isEmpty`, return `false` before using `language.contains('-')` / `language.toLowerCase()`.

- [ ] **Step 3: Run static analysis and web compilation check**

Run: `flutter analyze lib test`
Expected: `No issues found!`
Run: `flutter test`
Expected: All tests PASS.

- [ ] **Step 4: Commit**

```bash
git add lib/fiskindal_tts_web.dart
git commit -m "fix(web): align speak return values, handle paused text changes, and sync voice lang"
```

---

### Task 3: Android Null/Bounds Safety, Single-Reply `Result` Helpers, and Teardown Cleanup

**Files:**
- Modify: `android/src/main/kotlin/com/fiskindal/fiskindal_tts/FlutterTtsPlugin.kt:1-798`

**Interfaces:**
- Consumes: `MethodChannel('com.fiskindal.fiskindal_tts')`
- Produces: Crash-free Kotlin `MethodCallHandler` with `INVALID_ARGUMENTS` error replies, bounded retry (max 1), and single-reply `completeSpeakResult(Int)` / `completeSynthResult(Int)`.

- [ ] **Step 1: Add single-reply result helpers and safe PFD cleanup in `FlutterTtsPlugin.kt`**

- Refactor `speakCompletion(success: Int)` and `synthCompletion(success: Int)` (or add `completeSpeakResult(success: Int)` / `completeSynthResult(success: Int)`) so that they atomically capture and clear `speakResult` / `synthResult` before posting `res.success(success)` on `handler?.post { ... }`, preventing any double-reply.
- Update `closeParcelFileDescriptor(isError: Boolean)`: capture `val pfd = this.parcelFileDescriptor; this.parcelFileDescriptor = null`, wrap `pfd?.closeWithError(...)` / `pfd?.close()` in `try { ... } catch (e: Exception) { Log.e(tag, "closeParcelFileDescriptor: ${e.message}") }`.

- [ ] **Step 2: Guard `UtteranceProgressListener` bounds, nulls, and `onStop` completion**

- In `onStart`: for `Build.VERSION.SDK_INT < 26`, use `utterances[utteranceId]?.let { onProgress(utteranceId, 0, it.length) }`.
- In `onProgress(utteranceId, startAt, endAt)`: guard `val text = utterances[utteranceId] ?: return` and `if (startAt < 0 || endAt < startAt || endAt > text.length) return` before `text.substring(startAt, endAt)`.
- In `onStop`: if `awaitSpeakCompletion`, call `completeSpeakResult(0)` (instead of only setting `speaking = false`, which left `speakResult` hanging if `onStop` came from an external interruption).

- [ ] **Step 3: Guard `onMethodCall` arguments, `pause` substring, retry limit, and `synthesizeToFile` failure**

- Replace all `!!` on `call.argument(...)` / `call.arguments()` in `speak`, `synthesizeToFile`, `setVoice`, `areLanguagesInstalled` with null checks returning `result.error("INVALID_ARGUMENTS", "...", null)`.
- In `pause`: clamp `lastProgress` with `val safeStart = lastProgress.coerceIn(0, currentPauseText.length); pauseText = currentPauseText.substring(safeStart)` and use `completeSpeakResult(0)` instead of raw `speakResult!!.success(0)`.
- In `stop`: use `completeSpeakResult(0)` instead of raw `speakResult!!.success(0)`.
- In `speak` retry path: introduce helper `private fun handleSpeak(call: MethodCall, result: Result, retried: Boolean)` so if `speak(text, focus)` returns `false` and `!retried`, it queues `handleSpeak(call, result, retried = true)` once; if already `retried`, it immediately returns `result.success(0)`.
- In `synthesizeToFile(text, fileName, isFullPath): Boolean`: return `Boolean` indicating whether `TextToSpeech.SUCCESS` was returned and `uri`/`parcelFileDescriptor` were valid (catching null `uri`/`pfd` and calling `closeParcelFileDescriptor(true)`). In `onMethodCall`, if `synthesizeToFile(...)` returns `false`, call `result.success(0)` immediately (do not set `synth = true` or store `synthResult`).
- Guard `tts?.` calls in `setSpeechRate`, `isLanguageAvailable`, `isLanguageInstalled`, `setLanguage`, `setVoice`, `clearVoice`, `getVoices`, `getLanguages`, `getEngines`, `getDefaultEngine`, `getDefaultVoice`, `stop`, `setAudioAttributesForNavigation`.

- [ ] **Step 4: Harden `onDetachedFromEngine`**

- Replace all `!!` in `onDetachedFromEngine`:
  - `stop()` (guarded for null `tts`)
  - `tts?.shutdown(); tts = null`
  - `releaseAudioFocus()`
  - `closeParcelFileDescriptor(false)`
  - `synchronized(this) { pendingMethodCalls.clear() }`
  - `completeSpeakResult(0); completeSynthResult(0); engineResult = null`
  - `methodChannel?.setMethodCallHandler(null); methodChannel = null; context = null`

- [ ] **Step 5: Verify Android compilation (if Android SDK is available) and Flutter tests**

Run: `cd example/android && ./gradlew :fiskindal_tts:compileDebugKotlin` (if Gradle/Android SDK is configured on this machine; otherwise report environment status and verify Kotlin syntax carefully) and `flutter test`.
Expected: Kotlin compiles cleanly with zero errors; `flutter test` passes.

- [ ] **Step 6: Commit**

```bash
git add android/src/main/kotlin/com/fiskindal/fiskindal_tts/FlutterTtsPlugin.kt
git commit -m "fix(android): eliminate null/bounds crashes, prevent hung results, and clean up on detach"
```

---

### Task 4: iOS Safe Argument Parsing, Single-Reply Helpers, and Async `synthesizeToFile`

**Files:**
- Modify: `ios/Classes/SwiftFlutterTtsPlugin.swift:1-522`

**Interfaces:**
- Consumes: `MethodChannel('com.fiskindal.fiskindal_tts')`, `AVSpeechSynthesizer`
- Produces: Crash-free Swift `FlutterPlugin` with `INVALID_ARGUMENTS` `FlutterError` replies, `isSynthesizing` concurrency guard, and deterministic async `synthesizeToFile` completion.

- [ ] **Step 1: Add single-reply helpers and `isSynthesizing` state in `SwiftFlutterTtsPlugin.swift`**

- Add `var isSynthesizing: Bool = false`.
- Add `private func completeSpeakResult(_ value: Int)` and `private func completeSynthResult(_ value: Int)`: each captures and clears `speakResult` / `synthResult` (and resets `isSynthesizing = false` for synth) before invoking the closure, guaranteeing single-reply.

- [ ] **Step 2: Replace all `as!` force-casts in `handle(_:result:)` and `setVoice`**

- Replace every `call.arguments as! ...` and `args[...] as! ...` in `speak`, `awaitSpeakCompletion`, `awaitSynthCompletion`, `synthesizeToFile`, `setLanguage`, `setSpeechRate`, `setVolume`, `setPitch`, `isLanguageAvailable`, `setVoice`, `setSharedInstance`, `autoStopSharedSession`, `setIosAudioCategory` with `guard let` returning `FlutterError(code: "INVALID_ARGUMENTS", message: "...", details: nil)`.
- Remove force-unwrap `voice["name"]!` in the unreachable `< iOS 9` fallback of `setVoice` (deployment target is `12.0`).

- [ ] **Step 3: Fix overlapping `speak`, `stop()`, and async `synthesizeToFile`**

- In `speak(text:result:)`: if `self.awaitSpeakCompletion`, call `self.completeSpeakResult(0)` before assigning `self.speakResult = result` so any prior pending Future is never leaked.
- In `stop()`: call `self.synthesizer.stopSpeaking(at: .immediate)` and `self.completeSpeakResult(0)` so `awaitSpeakCompletion` completes even if `didCancel` is not triggered (while `didCancel` remains safe because `completeSpeakResult` is idempotent).
- In `synthesizeToFile(text:fileName:isFullPath:result:)`:
  - If `self.isSynthesizing`, immediately call `result(0)` and return.
  - Validate `#available(iOS 13.0, *)` first; compute `fileURL` once before `self.synthesizer.write(utterance)` (guarding `FileManager.default.urls(...).first`).
  - Set `self.isSynthesizing = true`. If `self.awaitSynthCompletion`, store `self.synthResult = result`; otherwise call `result(1)` immediately after starting synthesis.
  - Inside `self.synthesizer.write(utterance) { buffer in ... }`:
    - If `failed` is already true, return early.
    - On invalid buffer type or file open/write error: set `failed = true`, `output = nil`, `self.isSynthesizing = false`, `self.completeSynthResult(0)`, and invoke `"synth.onError"` on main queue (`DispatchQueue.main.async`).
    - On `pcmBuffer.frameLength == 0`: close file (`output = nil`), set `self.isSynthesizing = false`, call `self.completeSynthResult(1)`, and invoke `"synth.onComplete"` on main queue (`DispatchQueue.main.async`).
- Update `didFinish` and `didCancel` delegates to use `completeSpeakResult(1)` / `completeSpeakResult(0)` and `completeSynthResult(1)` / `completeSynthResult(0)`.
- Remove `print(pcmBuffer.format)` and `print(error)` stdout leaks.

- [ ] **Step 4: Verify iOS Swift build**

Run: `cd example && flutter build ios --simulator --no-codesign` (or `pod lib lint` / `xcodebuild` if simulator runtime is available).
Expected: iOS Swift plugin compiles with zero errors.

- [ ] **Step 5: Commit**

```bash
git add ios/Classes/SwiftFlutterTtsPlugin.swift
git commit -m "fix(ios): remove force-casts, guard concurrent synthesizeToFile, and fix async completion"
```

---

### Task 5: macOS Parity Fixes & macOS 14+ `AVAudioFormat` Support

**Files:**
- Modify: `macos/Classes/FlutterTtsPlugin.swift:1-451`

**Interfaces:**
- Consumes: `MethodChannel('com.fiskindal.fiskindal_tts')`, `AVSpeechSynthesizer`
- Produces: Crash-free macOS Swift `FlutterPlugin` with full parity to iOS fixes plus macOS 14.0+ `AVAudioFormat` float32 handling.

- [ ] **Step 1: Apply iOS parity fixes + macOS 14.0+ `AVAudioFormat` fix in `macos/Classes/FlutterTtsPlugin.swift`**

- Remove unused `iosAudioCategoryKey` and `iosAudioCategoryOptionsKey` properties and dead `< macOS 10.15` / `< iOS 9` fallback branches (deployment target is `10.15`).
- Add `isSynthesizing: Bool = false`, `completeSpeakResult(_ value: Int)`, and `completeSynthResult(_ value: Int)`.
- Replace all `as!` force-casts in `handle(_:result:)` with `guard let` returning `FlutterError(code: "INVALID_ARGUMENTS", message: "...", details: nil)`.
- In `speak(text:result:)` and `stop()`: use `completeSpeakResult(0)` to prevent leaked Futures.
- In `synthesizeToFile`:
  - Guard `if self.isSynthesizing { result(0); return }`.
  - Compute `fileURL` once before `self.synthesizer.write(utterance)`.
  - For `AVAudioFile` creation, add `#available(macOS 14.0, *)` branch using `AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: pcmBuffer.format.sampleRate, channels: 1, interleaved: false)` matching iOS 17+, with existing fallback for older macOS.
  - On error: `failed = true`, `output = nil`, `self.isSynthesizing = false`, `self.completeSynthResult(0)`, dispatch `"synth.onError"` on `DispatchQueue.main.async`.
  - On `pcmBuffer.frameLength == 0`: `output = nil`, `self.isSynthesizing = false`, `self.completeSynthResult(1)`, dispatch `"synth.onComplete"` on `DispatchQueue.main.async`.
- Update `didFinish` / `didCancel` delegates to use `completeSpeakResult` / `completeSynthResult`.

- [ ] **Step 2: Verify macOS Swift build**

Run: `cd example && flutter build macos --debug`
Expected: macOS app + `fiskindal_tts` plugin build succeeds with zero Swift errors.

- [ ] **Step 3: Commit**

```bash
git add macos/Classes/FlutterTtsPlugin.swift
git commit -m "fix(macos): remove force-casts, add macOS 14+ audio format fix, and fix async synthesis"
```

---

### Task 6: Windows Win32 & UWP Concurrency, Handle, and Memory Safety

**Files:**
- Modify: `windows/flutter_tts_plugin.cpp:1-788`

**Interfaces:**
- Consumes: `flutter::MethodChannel` (`com.fiskindal.fiskindal_tts`), WinRT `SpeechSynthesizer` / `MediaPlayer` (UWP branch), SAPI `ISpVoice` (Win32 branch).
- Produces: Race-free `speakResult` completion, clean handle/token teardown, null-safe argument and COM attribute handling across both `#if` (UWP) and `#else` (Win32) branches.

- [ ] **Step 1: Harden UWP (WinRT) branch in `windows/flutter_tts_plugin.cpp`**

- Add `winrt::event_token mediaEndedToken_{};` member and store the token returned by `mPlayer.MediaEnded(...)` in `addMplayer()`.
- In `stop()` (before `mPlayer.Close()`) and `~FlutterTtsPlugin()`: revoke `mediaEndedToken_` via `if (mediaEndedToken_) { mPlayer.MediaEnded(mediaEndedToken_); mediaEndedToken_ = {}; }`.
- In `asyncSpeak(const std::string text)`: wrap `co_await` and playback setup in `try { ... } catch (...)` so failures set `isSpeaking = false`, complete pending `speakResult` with `0` (and reset it), and invoke `"speak.onError"` if `methodChannel` is non-null.
- In `speak()`: if `awaitSpeakCompletion && speakResult`, complete prior `speakResult->Success(0); speakResult.reset();` before storing the new `result`.

- [ ] **Step 2: Harden Win32 (SAPI) branch in `windows/flutter_tts_plugin.cpp`**

- Include `<mutex>` and add `std::mutex resultMutex_;` + helper `void completeSpeakResult(int value)` that locks `resultMutex_`, moves `speakResult` to a local `FlutterResult`, resets `speakResult`, unlocks, and calls `localResult->Success(value)`.
- Update `setResult` callback to take `FlutterTtsPlugin*` (`this`) instead of raw `speakResult.get()` and call `plugin->completeSpeakResult(1)`.
- Add helper `void unregisterWaitHandles()` that unregisters and nulls both `completionWaitHandle` and `resultWaitHandle` safely (`UnregisterWaitEx(handle, NULL)`).
- Call `unregisterWaitHandles()` and `completeSpeakResult(0)` in `stop()` and `~FlutterTtsPlugin()`, and check `if (methodChannel)` before invoking `"speak.onComplete"` / `"speak.onStart"` / `"speak.onCancel"`.
- In `getVoices`, `setVoice`, `getLanguages`, `setLanguage`: replace raw `ISpObjectToken*` with `CComPtr<ISpObjectToken>` and guard every `cpAttribKey->GetStringValue(...)` with `if (FAILED(hr) || psz == NULL) continue;` to prevent COM leaks and null dereferences.

- [ ] **Step 3: Guard shared `HandleMethodCall` argument access**

- Before indexing `method_call.arguments()[0]` in `awaitSpeakCompletion`, `speak`, `setLanguage`, `setVolume`, `setPitch`, `setSpeechRate`, `setVoice`, `isLanguageAvailable`, check `if (!method_call.arguments()) { result->Success(0); return; }` (or `false` for `isLanguageAvailable`).
- In `setVoice`, verify `std::holds_alternative<std::string>(...)` before `std::get<std::string>` on `"locale"` and `"name"` map entries.

- [ ] **Step 4: Static verification & full Dart test suite**

- Re-read both `#if` (UWP) and `#else` (Win32) branches end-to-end to verify balanced `#if`/`#else`/`#endif`, includes (`<mutex>`), member declarations, and zero leaked handles/COM pointers.
- Run: `flutter analyze lib test && flutter test`
Expected: `No issues found!` and all tests PASS.

- [ ] **Step 5: Commit**

```bash
git add windows/flutter_tts_plugin.cpp
git commit -m "fix(windows): prevent hung speakResult, revoke UWP event token, and guard COM/arguments"
```
