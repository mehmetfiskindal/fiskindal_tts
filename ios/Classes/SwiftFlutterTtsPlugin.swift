import Flutter
import UIKit
import AVFoundation

public class SwiftFlutterTtsPlugin: NSObject, FlutterPlugin, AVSpeechSynthesizerDelegate {
  let iosAudioCategoryKey = "iosAudioCategoryKey"
  let iosAudioCategoryOptionsKey = "iosAudioCategoryOptionsKey"
  let iosAudioModeKey = "iosAudioModeKey"

  let synthesizer = AVSpeechSynthesizer()
  var rate: Float = AVSpeechUtteranceDefaultSpeechRate
  var volume: Float = 1.0
  var pitch: Float = 1.0
  var voice: AVSpeechSynthesisVoice?
  var awaitSpeakCompletion: Bool = false
  var awaitSynthCompletion: Bool = false
  var autoStopSharedSession: Bool = true
  private let synthLock = NSLock()
  var isSynthesizing: Bool = false
  var synthFailed: Bool = false
  var synthGeneration: UInt64 = 0
  var synthUtteranceIds = Set<ObjectIdentifier>()
  var activeSynthOutput: AVAudioFile? = nil
  var speakResult: FlutterResult? = nil
  var synthResult: FlutterResult? = nil
  
  lazy var audioSession = AVAudioSession.sharedInstance()
  lazy var language: String = {
    AVSpeechSynthesisVoice.currentLanguageCode()
  }()
  lazy var languages: Set<String> = {
    Set(AVSpeechSynthesisVoice.speechVoices().map(\.language))
  }()
    

  var channel = FlutterMethodChannel()
  init(channel: FlutterMethodChannel) {
    super.init()
    self.channel = channel
    synthesizer.delegate = self
  }

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "com.fiskindal.fiskindal_tts", binaryMessenger: registrar.messenger())
    let instance = SwiftFlutterTtsPlugin(channel: channel)
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  private func completeSpeakResult(_ value: Int) {
    let pending = self.speakResult
    self.speakResult = nil
    pending?(value)
  }

  private func completeSynthResult(_ value: Int, generation: UInt64? = nil) -> Bool {
    var pending: FlutterResult?
    var completed = false
    synthLock.lock()
    if generation == nil || generation == self.synthGeneration {
      if self.isSynthesizing || self.synthResult != nil {
        completed = true
      }
      self.isSynthesizing = false
      self.activeSynthOutput = nil
      pending = self.synthResult
      self.synthResult = nil
    }
    synthLock.unlock()
    if let pending = pending {
      if Thread.isMainThread {
        pending(value)
      } else {
        DispatchQueue.main.async {
          pending(value)
        }
      }
    }
    return completed
  }

  private func invalidArgumentsError(_ method: String) -> FlutterError {
    return FlutterError(
      code: "INVALID_ARGUMENTS",
      message: "iOS could not recognize flutter arguments in method: \(method)",
      details: nil
    )
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "speak":
      guard let text = call.arguments as? String else {
        result(invalidArgumentsError(call.method))
        return
      }
      self.speak(text: text, result: result)
    case "speakSsml":
      guard let ssml = call.arguments as? String else {
        result(invalidArgumentsError(call.method))
        return
      }
      self.speakSsml(ssml: ssml, result: result)
    case "awaitSpeakCompletion":
      guard let awaitCompletion = call.arguments as? Bool else {
        result(invalidArgumentsError(call.method))
        return
      }
      self.awaitSpeakCompletion = awaitCompletion
      result(1)
    case "awaitSynthCompletion":
      guard let awaitCompletion = call.arguments as? Bool else {
        result(invalidArgumentsError(call.method))
        return
      }
      self.awaitSynthCompletion = awaitCompletion
      result(1)
    case "synthesizeToFile":
      guard let args = call.arguments as? [String: Any],
            let text = args["text"] as? String,
            let fileName = args["fileName"] as? String else {
        result(invalidArgumentsError(call.method))
        return
      }
      let isFullPath: Bool
      if let rawIsFullPath = args["isFullPath"] {
        guard let boolVal = rawIsFullPath as? Bool else {
          result(invalidArgumentsError(call.method))
          return
        }
        isFullPath = boolVal
      } else {
        isFullPath = false
      }
      self.synthesizeToFile(text: text, fileName: fileName, isFullPath: isFullPath, result: result)
    case "pause":
      self.pause(result: result)
    case "setLanguage":
      guard let language = call.arguments as? String else {
        result(invalidArgumentsError(call.method))
        return
      }
      self.setLanguage(language: language, result: result)
    case "setSpeechRate":
      guard let rate = call.arguments as? Double else {
        result(invalidArgumentsError(call.method))
        return
      }
      self.setRate(rate: Float(rate))
      result(1)
    case "setVolume":
      guard let volume = call.arguments as? Double else {
        result(invalidArgumentsError(call.method))
        return
      }
      self.setVolume(volume: Float(volume), result: result)
    case "setPitch":
      guard let pitch = call.arguments as? Double else {
        result(invalidArgumentsError(call.method))
        return
      }
      self.setPitch(pitch: Float(pitch), result: result)
    case "stop":
      self.stop()
      result(1)
    case "getLanguages":
      self.getLanguages(result: result)
    case "getSpeechRateValidRange":
      self.getSpeechRateValidRange(result: result)
    case "isLanguageAvailable":
      guard let language = call.arguments as? String else {
        result(invalidArgumentsError(call.method))
        return
      }
      self.isLanguageAvailable(language: language, result: result)
    case "getVoices":
      self.getVoices(result: result)
    case "setVoice":
      guard let args = call.arguments as? [String: String] else {
        result(invalidArgumentsError(call.method))
        return
      }
      self.setVoice(voice: args, result: result)
    case "clearVoice":
      self.clearVoice()
      result(1)
    case "setSharedInstance":
      guard let sharedInstance = call.arguments as? Bool else {
        result(invalidArgumentsError(call.method))
        return
      }
      self.setSharedInstance(sharedInstance: sharedInstance, result: result)
    case "autoStopSharedSession":
      guard let autoStop = call.arguments as? Bool else {
        result(invalidArgumentsError(call.method))
        return
      }
      self.autoStopSharedSession = autoStop
      result(1)
    case "setIosAudioCategory":
      guard let args = call.arguments as? [String: Any] else {
        result(invalidArgumentsError(call.method))
        return
      }
      let audioCategory = args["iosAudioCategoryKey"] as? String
      let audioOptions = args[iosAudioCategoryOptionsKey] as? Array<String>
      let audioModes = args[iosAudioModeKey] as? String
      self.setAudioCategory(audioCategory: audioCategory, audioOptions: audioOptions, audioMode: audioModes, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func stripSsmlTags(_ ssml: String) -> String {
    var text = ssml.replacingOccurrences(of: "<\\?[^>]*\\?>", with: " ", options: .regularExpression)
    text = text.replacingOccurrences(of: "<!--[\\s\\S]*?-->", with: " ", options: .regularExpression)
    text = text.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
    text = text
      .replacingOccurrences(of: "&amp;", with: "&")
      .replacingOccurrences(of: "&lt;", with: "<")
      .replacingOccurrences(of: "&gt;", with: ">")
      .replacingOccurrences(of: "&quot;", with: "\"")
      .replacingOccurrences(of: "&apos;", with: "'")
    return text
      .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private func speak(text: String, result: @escaping FlutterResult) {
    let utterance = AVSpeechUtterance(string: text)
    self.speakUtterance(utterance, result: result)
  }

  private func speakSsml(ssml: String, result: @escaping FlutterResult) {
    let utterance: AVSpeechUtterance
    if #available(iOS 16.0, *), let ssmlUtterance = AVSpeechUtterance(ssmlRepresentation: ssml) {
      utterance = ssmlUtterance
    } else {
      utterance = AVSpeechUtterance(string: stripSsmlTags(ssml))
    }
    self.speakUtterance(utterance, result: result)
  }

  private func speakUtterance(_ utterance: AVSpeechUtterance, result: @escaping FlutterResult) {
    if (self.synthesizer.isPaused) {
      if (self.synthesizer.continueSpeaking()) {
        if self.awaitSpeakCompletion {
          self.completeSpeakResult(0)
          self.speakResult = result
        } else {
          result(1)
        }
      } else {
        result(0)
      }
    } else {
      if let selectedVoice = self.voice {
        utterance.voice = selectedVoice
      } else {
        utterance.voice = AVSpeechSynthesisVoice(language: self.language)
      }
      utterance.rate = self.rate
      utterance.volume = self.volume
      utterance.pitchMultiplier = self.pitch

      if self.awaitSpeakCompletion {
        self.completeSpeakResult(0)
        self.speakResult = result
      }
      self.synthesizer.speak(utterance)
      if !self.awaitSpeakCompletion {
        result(1)
      }
    }
  }

  private func synthesizeToFile(text: String, fileName: String, isFullPath: Bool, result: @escaping FlutterResult) {
    synthLock.lock()
    let alreadySynthesizing = self.isSynthesizing
    synthLock.unlock()
    if alreadySynthesizing {
      result(0)
      return
    }
    guard #available(iOS 13.0, *) else {
      result("Unsupported iOS version")
      return
    }

    let fileURL: URL
    if isFullPath {
      fileURL = URL(fileURLWithPath: fileName)
    } else {
      guard let docDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
        result(0)
        return
      }
      fileURL = docDir.appendingPathComponent(fileName)
    }

    let utterance = AVSpeechUtterance(string: text)

    if let selectedVoice = self.voice {
      utterance.voice = selectedVoice
    } else {
      utterance.voice = AVSpeechSynthesisVoice(language: self.language)
    }
    utterance.rate = self.rate
    utterance.volume = self.volume
    utterance.pitchMultiplier = self.pitch

    let currentGeneration: UInt64
    synthLock.lock()
    if self.isSynthesizing {
      synthLock.unlock()
      result(0)
      return
    }
    self.isSynthesizing = true
    self.synthFailed = false
    self.synthGeneration &+= 1
    currentGeneration = self.synthGeneration
    self.synthUtteranceIds.insert(ObjectIdentifier(utterance))
    self.activeSynthOutput = nil
    if self.awaitSynthCompletion {
      self.synthResult = result
    }
    synthLock.unlock()

    if !self.awaitSynthCompletion {
      result(1)
    }

    self.synthesizer.write(utterance) { [weak self] (buffer: AVAudioBuffer) in
      guard let self = self else { return }
      self.synthLock.lock()
      guard self.synthGeneration == currentGeneration,
            self.isSynthesizing,
            !self.synthFailed else {
        self.synthLock.unlock()
        return
      }

      guard let pcmBuffer = buffer as? AVAudioPCMBuffer else {
        NSLog("Unknown buffer type: \(buffer)")
        self.synthFailed = true
        self.synthLock.unlock()
        _ = self.completeSynthResult(0, generation: currentGeneration)
        DispatchQueue.main.async {
          self.channel.invokeMethod("synth.onError", arguments: "Unknown audio buffer type")
        }
        return
      }

      if pcmBuffer.frameLength == 0 {
        self.synthLock.unlock()
        if self.completeSynthResult(1, generation: currentGeneration) {
          DispatchQueue.main.async {
            self.channel.invokeMethod("synth.onComplete", arguments: nil)
          }
        }
        return
      }

      if self.activeSynthOutput == nil {
        do {
          if #available(iOS 17.0, *) {
            guard let audioFormat = AVAudioFormat(
              commonFormat: .pcmFormatFloat32,
              sampleRate: pcmBuffer.format.sampleRate,
              channels: 1,
              interleaved: false
            ) else {
              NSLog("Error creating audio format for iOS 17+")
              self.synthFailed = true
              self.synthLock.unlock()
              _ = self.completeSynthResult(0, generation: currentGeneration)
              DispatchQueue.main.async {
                self.channel.invokeMethod("synth.onError", arguments: "Error creating audio format")
              }
              return
            }
            self.activeSynthOutput = try AVAudioFile(forWriting: fileURL, settings: audioFormat.settings)
          } else {
            self.activeSynthOutput = try AVAudioFile(
              forWriting: fileURL,
              settings: pcmBuffer.format.settings,
              commonFormat: .pcmFormatFloat32,
              interleaved: false
            )
          }
        } catch {
          NSLog("Error creating AVAudioFile: \(error.localizedDescription)")
          self.synthFailed = true
          self.synthLock.unlock()
          _ = self.completeSynthResult(0, generation: currentGeneration)
          DispatchQueue.main.async {
            self.channel.invokeMethod("synth.onError", arguments: error.localizedDescription)
          }
          return
        }
      }

      do {
        try self.activeSynthOutput?.write(from: pcmBuffer)
        self.synthLock.unlock()
      } catch {
        NSLog("Error writing AVAudioPCMBuffer: \(error.localizedDescription)")
        self.synthFailed = true
        self.synthLock.unlock()
        _ = self.completeSynthResult(0, generation: currentGeneration)
        DispatchQueue.main.async {
          self.channel.invokeMethod("synth.onError", arguments: error.localizedDescription)
        }
      }
    }
  }

  private func pause(result: FlutterResult) {
      if (self.synthesizer.pauseSpeaking(at: AVSpeechBoundary.word)) {
        result(1)
      } else {
        result(0)
      }
  }

  private func setLanguage(language: String, result: FlutterResult) {
    if !(self.languages.contains(where: {$0.range(of: language, options: [.caseInsensitive, .anchored]) != nil})) {
      result(0)
    } else {
      self.language = language
      self.voice = nil
      result(1)
    }
  }

  private func setRate(rate: Float) {
    self.rate = rate
  }

  private func setVolume(volume: Float, result: FlutterResult) {
    if (volume >= 0.0 && volume <= 1.0) {
      self.volume = volume
      result(1)
    } else {
      result(0)
    }
  }

  private func setPitch(pitch: Float, result: FlutterResult) {
    if (pitch >= 0.5 && pitch <= 2.0) {
      self.pitch = pitch
      result(1)
    } else {
      result(0)
    }
  }

  private func setSharedInstance(sharedInstance: Bool, result: FlutterResult) {
      do {
          try AVAudioSession.sharedInstance().setActive(sharedInstance)
          result(1)
      } catch {
          result(0)
      }
  }

  private func setAudioCategory(audioCategory: String?, audioOptions: Array<String>?, audioMode: String?, result: FlutterResult){
    let category: AVAudioSession.Category = AudioCategory(rawValue: audioCategory ?? "")?.toAVAudioSessionCategory() ?? audioSession.category
    let options: AVAudioSession.CategoryOptions = audioOptions?.reduce([], { (result, option) -> AVAudioSession.CategoryOptions in
      return result.union(AudioCategoryOptions(rawValue: option)?.toAVAudioSessionCategoryOptions() ?? [])}) ?? []
    do {
        if #available(iOS 12.0, *) {
            if audioMode == nil {
                try audioSession.setCategory(category, options: options)
            } else {
                let mode: AVAudioSession.Mode? = AudioModes(rawValue: audioMode ?? "")?.toAVAudioSessionMode() ?? AVAudioSession.Mode.default
                try audioSession.setCategory(category, mode: mode!, options: options)
            }
        } else {
            try audioSession.setCategory(category, options: options)
        }
      result(1)
    } catch {
      NSLog("setAudioCategory error: \(error.localizedDescription)")
      result(0)
    }
  }

  private func stop() {
    self.synthesizer.stopSpeaking(at: AVSpeechBoundary.immediate)
    self.completeSpeakResult(0)
    synthLock.lock()
    self.synthGeneration &+= 1
    synthLock.unlock()
    _ = self.completeSynthResult(0)
  }

  private func getLanguages(result: FlutterResult) {
    result(Array(self.languages))
  }

  private func getSpeechRateValidRange(result: FlutterResult) {
    let validSpeechRateRange: [String:String] = [
      "min": String(AVSpeechUtteranceMinimumSpeechRate),
      "normal": String(AVSpeechUtteranceDefaultSpeechRate),
      "max": String(AVSpeechUtteranceMaximumSpeechRate),
      "platform": "ios"
    ]
    result(validSpeechRateRange)
  }

  private func isLanguageAvailable(language: String, result: FlutterResult) {
    var isAvailable: Bool = false
    if (self.languages.contains(where: {$0.range(of: language, options: [.caseInsensitive, .anchored]) != nil})) {
      isAvailable = true
    }
    result(isAvailable);
  }

  private func getVoices(result: FlutterResult) {
    if #available(iOS 9.0, *) {
      let voices = NSMutableArray()
      var voiceDict: [String: String] = [:]
      for voice in AVSpeechSynthesisVoice.speechVoices() {
        voiceDict["name"] = voice.name
        voiceDict["locale"] = voice.language
        voiceDict["quality"] = voice.quality.stringValue
        if #available(iOS 13.0, *) {
          voiceDict["gender"] = voice.gender.stringValue
        }
        voiceDict["identifier"] = voice.identifier
        voices.add(voiceDict)
      }
      result(voices)
    } else {
      // Since voice selection is not supported below iOS 9, make voice getter and setter
      // have the same bahavior as language selection.
      getLanguages(result: result)
    }
  }

  private func setVoice(voice: [String: String], result: FlutterResult) {
      if #available(iOS 9.0, *) {
          // Check if identifier exists and is not empty
          if let identifier = voice["identifier"], !identifier.isEmpty {
              // Find the voice by identifier
              if let selectedVoice = AVSpeechSynthesisVoice(identifier: identifier) {
                  self.voice = selectedVoice
                  self.language = selectedVoice.language
                  result(1)
                  return
              }
          }
          
          // If no valid identifier, search by name and locale, then prioritize by quality
          if let name = voice["name"], let locale = voice["locale"] {
              let matchingVoices = AVSpeechSynthesisVoice.speechVoices().filter { $0.name == name && $0.language == locale }
              
              if !matchingVoices.isEmpty {
                  // Sort voices by quality: premium (if available) > enhanced > others
                  let sortedVoices = matchingVoices.sorted { (voice1, voice2) -> Bool in
                      let quality1 = voice1.quality
                      let quality2 = voice2.quality
                      
                      // macOS 13.0+ supports premium quality
                      if #available(iOS 16.0, *) {
                          if quality1 == .premium {
                              return true
                          } else if quality1 == .enhanced && quality2 != .premium {
                              return true
                          } else {
                              return false
                          }
                      } else {
                          // Fallback for macOS versions before 13.0 (no premium)
                          if quality1 == .enhanced {
                              return true
                          } else {
                              return false
                          }
                      }
                  }
                  
                  // Select the highest quality voice
                  if let selectedVoice = sortedVoices.first {
                      self.voice = selectedVoice
                      self.language = selectedVoice.language
                      result(1)
                      return
                  }
              }
          }
          
          // No matching voice found
          result(0)
      } else {
          if let name = voice["name"] {
              setLanguage(language: name, result: result)
          } else {
              result(0)
          }
      }
  }

  private func clearVoice() {
    self.voice = nil
  }

  private func shouldDeactivateAndNotifyOthers(_ session: AVAudioSession) -> Bool {
    var options: AVAudioSession.CategoryOptions = .duckOthers
    if #available(iOS 9.0, *) {
      options.insert(.interruptSpokenAudioAndMixWithOthers)
    }
    options.remove(.mixWithOthers)

    return !options.isDisjoint(with: session.categoryOptions)
  }

  public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
    synthLock.lock()
    let isSynth = self.synthUtteranceIds.remove(ObjectIdentifier(utterance)) != nil
    let shouldCompleteSynth = isSynth && self.isSynthesizing && !self.synthFailed
    let gen = self.synthGeneration
    synthLock.unlock()
    if isSynth {
      if shouldCompleteSynth && self.completeSynthResult(1, generation: gen) {
        self.channel.invokeMethod("synth.onComplete", arguments: nil)
      }
      return
    }
    if shouldDeactivateAndNotifyOthers(audioSession) && self.autoStopSharedSession {
      do {
        try audioSession.setActive(false, options: .notifyOthersOnDeactivation)
      } catch {
        NSLog("deactivate audioSession error: \(error.localizedDescription)")
      }
    }
    if self.awaitSpeakCompletion {
      self.completeSpeakResult(1)
    }
    self.channel.invokeMethod("speak.onComplete", arguments: nil)
  }

  public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
    self.channel.invokeMethod("speak.onStart", arguments: nil)
  }

  public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didPause utterance: AVSpeechUtterance) {
    self.channel.invokeMethod("speak.onPause", arguments: nil)
  }

  public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didContinue utterance: AVSpeechUtterance) {
    self.channel.invokeMethod("speak.onContinue", arguments: nil)
  }

  public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
    synthLock.lock()
    let isSynth = self.synthUtteranceIds.remove(ObjectIdentifier(utterance)) != nil
    let shouldCancelSynth = isSynth && self.isSynthesizing
    let gen = self.synthGeneration
    synthLock.unlock()
    if isSynth {
      if shouldCancelSynth {
        _ = self.completeSynthResult(0, generation: gen)
      }
      return
    }
    if self.awaitSpeakCompletion {
      self.completeSpeakResult(0)
    }
    self.channel.invokeMethod("speak.onCancel", arguments: nil)
  }

  public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString characterRange: NSRange, utterance: AVSpeechUtterance) {
    let nsWord = utterance.speechString as NSString
    let data: [String:String] = [
      "text": utterance.speechString,
      "start": String(characterRange.location),
      "end": String(characterRange.location + characterRange.length),
      "word": nsWord.substring(with: characterRange)
    ]
    self.channel.invokeMethod("speak.onProgress", arguments: data)
  }

}

extension AVSpeechSynthesisVoiceQuality {
    var stringValue: String {
        switch self {
        case .default:
            return "default"
        case .premium:
            return "premium"
        case .enhanced:
            return "enhanced"
        @unknown default:
            return "unknown"
        }
    }
}

@available(iOS 13.0, *)
extension AVSpeechSynthesisVoiceGender {
    var stringValue: String {
        switch self {
        case .male:
            return "male"
        case .female:
            return "female"
        case .unspecified:
            return "unspecified"
        @unknown default:
            return "unknown"
        }
    }
}
