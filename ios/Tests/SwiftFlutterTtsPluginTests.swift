import AVFoundation
import Flutter
import XCTest
@testable import fiskindal_tts

final class SwiftFlutterTtsPluginTests: XCTestCase {
  private var plugin: SwiftFlutterTtsPlugin!

  override func setUp() {
    super.setUp()
    plugin = SwiftFlutterTtsPlugin(channel: FlutterMethodChannel())
  }

  override func tearDown() {
    plugin.handle(FlutterMethodCall(methodName: "stop", arguments: nil)) { _ in }
    plugin = nil
    super.tearDown()
  }

  private func invoke(_ method: String, arguments: Any? = nil) -> Any? {
    var captured: Any?
    plugin.handle(FlutterMethodCall(methodName: method, arguments: arguments)) { result in
      captured = result
    }
    return captured
  }

  func testWrongTypedArgumentsReturnInvalidArgumentsError() {
    let badCalls: [(String, Any?)] = [
      ("speak", 123),
      ("speakSsml", 123),
      ("awaitSpeakCompletion", "yes"),
      ("awaitSynthCompletion", "no"),
      ("setLanguage", 42),
      ("setSpeechRate", "fast"),
      ("setVolume", "loud"),
      ("setPitch", "high"),
      ("isLanguageAvailable", 99),
      ("setVoice", "not_a_map"),
      ("setSharedInstance", "true"),
      ("autoStopSharedSession", "false"),
      ("setIosAudioCategory", "bad"),
      ("synthesizeToFile", "not_a_map"),
      ("synthesizeToFile", ["text": "hello"]),
      ("synthesizeToFile", ["fileName": "out.caf"]),
      ("synthesizeToFile", ["text": "hello", "fileName": "out.caf", "isFullPath": "true"]),
    ]

    for (method, args) in badCalls {
      let result = invoke(method, arguments: args)
      guard let error = result as? FlutterError else {
        XCTFail("Expected FlutterError for \(method) with args \(String(describing: args)), got \(String(describing: result))")
        continue
      }
      XCTAssertEqual(error.code, "INVALID_ARGUMENTS", "Unexpected error code for \(method)")
    }
  }

  func testVolumeAndPitchRangeValidation() {
    XCTAssertEqual(invoke("setVolume", arguments: 1.5) as? Int, 0)
    XCTAssertEqual(invoke("setVolume", arguments: -0.1) as? Int, 0)
    XCTAssertEqual(invoke("setVolume", arguments: 0.7) as? Int, 1)

    XCTAssertEqual(invoke("setPitch", arguments: 3.0) as? Int, 0)
    XCTAssertEqual(invoke("setPitch", arguments: 0.2) as? Int, 0)
    XCTAssertEqual(invoke("setPitch", arguments: 1.2) as? Int, 1)
  }

  func testStopCompletesPendingSpeakAndSynthResultsExactlyOnce() {
    var speakReplies: [Int] = []
    var synthReplies: [Int] = []
    let synthUtterance = AVSpeechUtterance(string: "synth")

    plugin.awaitSpeakCompletion = true
    plugin.awaitSynthCompletion = true
    plugin.isSynthesizing = true
    plugin.synthUtteranceIds.insert(ObjectIdentifier(synthUtterance))
    plugin.speakResult = { value in
      if let intVal = value as? Int { speakReplies.append(intVal) }
    }
    plugin.synthResult = { value in
      if let intVal = value as? Int { synthReplies.append(intVal) }
    }

    XCTAssertEqual(invoke("stop") as? Int, 1)
    // Simulate a new speak starting right after stop(), then late didCancel for the old synth utterance.
    var newSpeakReplies: [Int] = []
    plugin.speakResult = { value in
      if let intVal = value as? Int { newSpeakReplies.append(intVal) }
    }
    plugin.speechSynthesizer(plugin.synthesizer, didCancel: synthUtterance)

    XCTAssertEqual(speakReplies, [0])
    XCTAssertEqual(synthReplies, [0])
    XCTAssertTrue(newSpeakReplies.isEmpty, "Late synth didCancel must not cancel a newly started speak")
    XCTAssertFalse(plugin.isSynthesizing)
  }

  func testConcurrentSynthesizeToFileIsRejectedWithZero() {
    plugin.isSynthesizing = true
    let result = invoke(
      "synthesizeToFile",
      arguments: ["text": "Hello", "fileName": "out.caf", "isFullPath": false]
    )
    XCTAssertEqual(result as? Int, 0)
  }

  func testGetSpeechRateValidRangeReturnsIOSPlatform() {
    let range = invoke("getSpeechRateValidRange") as? [String: String]
    XCTAssertNotNil(range)
    XCTAssertEqual(range?["platform"], "ios")
    XCTAssertNotNil(range?["min"])
    XCTAssertNotNil(range?["normal"])
    XCTAssertNotNil(range?["max"])
  }

  func testSpeakSsmlAcceptsMarkupAndReturnsOne() {
    let result = invoke("speakSsml", arguments: "<speak>Hello <break time=\"100ms\"/> world</speak>")
    XCTAssertEqual(result as? Int, 1)
  }
}
