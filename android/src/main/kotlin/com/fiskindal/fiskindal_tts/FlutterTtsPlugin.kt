package com.fiskindal.fiskindal_tts

import android.content.ContentValues
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import io.flutter.Log
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import java.io.File
import java.util.Locale
import java.util.MissingResourceException
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap


/** FlutterTtsPlugin  */
class FlutterTtsPlugin : MethodCallHandler, FlutterPlugin {
    private var handler: Handler? = null
    private var methodChannel: MethodChannel? = null
    private var speakResult: Result? = null
    private var synthResult: Result? = null
    @Volatile
    private var awaitSpeakCompletion = false
    @Volatile
    private var speaking = false
    @Volatile
    private var awaitSynthCompletion = false
    @Volatile
    private var synth = false
    private var context: Context? = null
    private var tts: TextToSpeech? = null
    private val tag = "TTS"
    private val pendingMethodCalls = ArrayList<Runnable>()
    private val utterances = ConcurrentHashMap<String, String>()
    private var bundle: Bundle? = null
    private var silencems = 0
    private var lastProgress = 0
    private var currentText: String? = null
    private var pauseText: String? = null
    private var isPaused: Boolean = false
    private var queueMode: Int = TextToSpeech.QUEUE_FLUSH
    private var ttsStatus: Int? = null
    private var selectedEngine: String? = null
    private var engineResult: Result? = null
    private var parcelFileDescriptor: ParcelFileDescriptor? = null
    private var audioManager: AudioManager? = null
    private var audioFocusRequest: AudioFocusRequest? = null

    companion object {
        private const val SILENCE_PREFIX = "SIL_"
        private const val SYNTHESIZE_TO_FILE_PREFIX = "STF_"
    }

    private fun initInstance(messenger: BinaryMessenger, context: Context) {
        this.context = context
        methodChannel = MethodChannel(messenger, "com.fiskindal.fiskindal_tts")
        methodChannel!!.setMethodCallHandler(this)
        handler = Handler(Looper.getMainLooper())
        bundle = Bundle()
        tts = TextToSpeech(context, onInitListenerWithoutCallback)
    }

    /** Android Plugin APIs  */
    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        initInstance(binding.binaryMessenger, binding.applicationContext)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        stop()
        tts?.shutdown()
        tts = null
        releaseAudioFocus()
        closeParcelFileDescriptor(false)
        synchronized(this@FlutterTtsPlugin) {
            pendingMethodCalls.clear()
        }
        completeSpeakResult(0)
        completeSynthResult(0)
        engineResult = null
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
        context = null
    }

    private val utteranceProgressListener: UtteranceProgressListener =
        object : UtteranceProgressListener() {
            override fun onStart(utteranceId: String) {
                if (utteranceId.startsWith(SYNTHESIZE_TO_FILE_PREFIX)) {
                    invokeMethod("synth.onStart", true)
                } else {
                    if (isPaused) {
                        invokeMethod("speak.onContinue", true)
                        isPaused = false
                    } else {
                        Log.d(tag, "Utterance ID has started: $utteranceId")
                        invokeMethod("speak.onStart", true)
                    }
                }
                if (Build.VERSION.SDK_INT < 26) {
                    utterances[utteranceId]?.let { text ->
                        onProgress(utteranceId, 0, text.length)
                    }
                }
            }

            override fun onDone(utteranceId: String) {
                if (utteranceId.startsWith(SILENCE_PREFIX)) return
                if (utteranceId.startsWith(SYNTHESIZE_TO_FILE_PREFIX)) {
                    closeParcelFileDescriptor(false)
                    Log.d(tag, "Utterance ID has completed: $utteranceId")
                    if (awaitSynthCompletion) {
                        completeSynthResult(1)
                    }
                    invokeMethod("synth.onComplete", true)
                } else {
                    Log.d(tag, "Utterance ID has completed: $utteranceId")
                    if (awaitSpeakCompletion && queueMode == TextToSpeech.QUEUE_FLUSH) {
                        completeSpeakResult(1)
                    }
                    invokeMethod("speak.onComplete", true)
                }
                lastProgress = 0
                pauseText = null
                utterances.remove(utteranceId)
                releaseAudioFocus()
            }

            override fun onStop(utteranceId: String, interrupted: Boolean) {
                Log.d(
                    tag,
                    "Utterance ID has been stopped: $utteranceId. Interrupted: $interrupted"
                )
                utterances.remove(utteranceId)
                if (utteranceId.startsWith(SYNTHESIZE_TO_FILE_PREFIX)) {
                    closeParcelFileDescriptor(true)
                    if (awaitSynthCompletion) {
                        completeSynthResult(0)
                    } else {
                        synth = false
                    }
                    invokeMethod("synth.onError", "Synthesize to file stopped")
                } else {
                    if (awaitSpeakCompletion) {
                        completeSpeakResult(0)
                    } else {
                        speaking = false
                    }
                    if (isPaused) {
                        invokeMethod("speak.onPause", true)
                    } else {
                        invokeMethod("speak.onCancel", true)
                    }
                }
                releaseAudioFocus()
            }

            private fun onProgress(utteranceId: String?, startAt: Int, endAt: Int) {
                if (utteranceId != null && !utteranceId.startsWith(SYNTHESIZE_TO_FILE_PREFIX)) {
                    val text = utterances[utteranceId] ?: return
                    if (startAt < 0 || endAt < startAt || endAt > text.length) {
                        return
                    }
                    val data = HashMap<String, String?>()
                    data["text"] = text
                    data["start"] = startAt.toString()
                    data["end"] = endAt.toString()
                    data["word"] = text.substring(startAt, endAt)
                    invokeMethod("speak.onProgress", data)
                }
            }

            // Requires Android 26 or later
            override fun onRangeStart(utteranceId: String, startAt: Int, endAt: Int, frame: Int) {
                if (!utteranceId.startsWith(SYNTHESIZE_TO_FILE_PREFIX)) {
                    lastProgress = startAt
                    super.onRangeStart(utteranceId, startAt, endAt, frame)
                    onProgress(utteranceId, startAt, endAt)
                }
            }

            @Deprecated("")
            override fun onError(utteranceId: String) {
                utterances.remove(utteranceId)
                if (utteranceId.startsWith(SYNTHESIZE_TO_FILE_PREFIX)) {
                    closeParcelFileDescriptor(true)
                    if (awaitSynthCompletion) {
                        completeSynthResult(0)
                    } else {
                        synth = false
                    }
                    invokeMethod("synth.onError", "Error from TextToSpeech (synth)")
                } else {
                    if (awaitSpeakCompletion) {
                        completeSpeakResult(0)
                    } else {
                        speaking = false
                    }
                    invokeMethod("speak.onError", "Error from TextToSpeech (speak)")
                }
                releaseAudioFocus()
            }

            override fun onError(utteranceId: String, errorCode: Int) {
                utterances.remove(utteranceId)
                if (utteranceId.startsWith(SYNTHESIZE_TO_FILE_PREFIX)) {
                    closeParcelFileDescriptor(true)
                    if (awaitSynthCompletion) {
                        completeSynthResult(0)
                    } else {
                        synth = false
                    }
                    invokeMethod("synth.onError", "Error from TextToSpeech (synth) - $errorCode")
                } else {
                    if (awaitSpeakCompletion) {
                        completeSpeakResult(0)
                    } else {
                        speaking = false
                    }
                    invokeMethod("speak.onError", "Error from TextToSpeech (speak) - $errorCode")
                }
                releaseAudioFocus()
            }
        }

    fun speakCompletion(success: Int) {
        completeSpeakResult(success)
    }

    fun synthCompletion(success: Int) {
        completeSynthResult(success)
    }

    private fun completeSpeakResult(success: Int) {
        val pending: Result?
        synchronized(this@FlutterTtsPlugin) {
            speaking = false
            pending = speakResult
            speakResult = null
        }
        if (pending != null) {
            handler?.post {
                pending.success(success)
            }
        }
    }

    private fun completeSynthResult(success: Int) {
        val pending: Result?
        synchronized(this@FlutterTtsPlugin) {
            synth = false
            pending = synthResult
            synthResult = null
        }
        if (pending != null) {
            handler?.post {
                pending.success(success)
            }
        }
    }

    private val onInitListenerWithCallback: TextToSpeech.OnInitListener =
        TextToSpeech.OnInitListener { status ->
            val engine = tts
            if (status == TextToSpeech.SUCCESS && engine != null) {
                engine.setOnUtteranceProgressListener(utteranceProgressListener)
                try {
                    val locale: Locale? = engine.defaultVoice?.locale
                    if (locale != null && isLanguageAvailable(locale)) {
                        engine.language = locale
                    }
                } catch (e: NullPointerException) {
                    Log.e(tag, "getDefaultLocale: " + e.message)
                } catch (e: IllegalArgumentException) {
                    Log.e(tag, "getDefaultLocale: " + e.message)
                }
            }

            // Handle pending method calls (sent while TTS was initializing)
            synchronized(this@FlutterTtsPlugin) {
                ttsStatus = status
                for (call in pendingMethodCalls) {
                    call.run()
                }
                pendingMethodCalls.clear()
            }

            if (status == TextToSpeech.SUCCESS) {
                engineResult?.success(1)
            } else {
                engineResult?.error("TtsError","Failed to initialize TextToSpeech with status: $status", null)
            }
            engineResult = null
        }

    private val onInitListenerWithoutCallback: TextToSpeech.OnInitListener =
        TextToSpeech.OnInitListener { status ->
            val engine = tts
            if (status == TextToSpeech.SUCCESS && engine != null) {
                engine.setOnUtteranceProgressListener(utteranceProgressListener)
                try {
                    val locale: Locale? = engine.defaultVoice?.locale
                    if (locale != null && isLanguageAvailable(locale)) {
                        engine.language = locale
                    }
                } catch (e: NullPointerException) {
                    Log.e(tag, "getDefaultLocale: " + e.message)
                } catch (e: IllegalArgumentException) {
                    Log.e(tag, "getDefaultLocale: " + e.message)
                }
            } else if (status != TextToSpeech.SUCCESS) {
                Log.e(tag, "Failed to initialize TextToSpeech with status: $status")
            }

            // Handle pending method calls (sent while TTS was initializing)
            synchronized(this@FlutterTtsPlugin) {
                ttsStatus = status
                for (call in pendingMethodCalls) {
                    call.run()
                }
                pendingMethodCalls.clear()
            }
        }

    override fun onMethodCall(call: MethodCall, result: Result) {
        // If TTS is still loading
        synchronized(this@FlutterTtsPlugin) {
            if (ttsStatus == null) {
                // Suspend method call until the TTS engine is ready
                val suspendedCall = Runnable { onMethodCall(call, result) }
                pendingMethodCalls.add(suspendedCall)
                return
            }
        }
        when (call.method) {
            "speak" -> handleSpeak(call, result, retried = false)

            "speakSsml" -> handleSpeakSsml(call, result)

            "awaitSpeakCompletion" -> {
                awaitSpeakCompletion = java.lang.Boolean.parseBoolean(call.arguments.toString())
                result.success(1)
            }

            "awaitSynthCompletion" -> {
                awaitSynthCompletion = java.lang.Boolean.parseBoolean(call.arguments.toString())
                result.success(1)
            }

            "getMaxSpeechInputLength" -> {
                val res = maxSpeechInputLength
                result.success(res)
            }

            "synthesizeToFile" -> {
                val args = call.arguments as? Map<*, *>
                val text = args?.get("text") as? String
                val fileName = args?.get("fileName") as? String
                val isFullPath = args?.get("isFullPath") as? Boolean
                if (text == null || fileName == null || isFullPath == null) {
                    result.error(
                        "INVALID_ARGUMENTS",
                        "synthesizeToFile requires non-null String text, String fileName, and Boolean isFullPath",
                        null
                    )
                    return
                }
                val shouldAwait = awaitSynthCompletion
                synchronized(this@FlutterTtsPlugin) {
                    if (synth) {
                        result.success(0)
                        return
                    }
                    synth = true
                    if (shouldAwait) {
                        synthResult = result
                    }
                }
                val started = synthesizeToFile(text, fileName, isFullPath)
                if (!started) {
                    val pending: Result?
                    synchronized(this@FlutterTtsPlugin) {
                        synth = false
                        pending = synthResult
                        synthResult = null
                    }
                    if (shouldAwait) {
                        pending?.success(0)
                    } else {
                        result.success(0)
                    }
                    return
                }
                if (!shouldAwait) {
                    result.success(1)
                }
            }

            "pause" -> {
                isPaused = true
                val currentPauseText = pauseText
                if (currentPauseText != null) {
                    val safeStart = lastProgress.coerceIn(0, currentPauseText.length)
                    pauseText = currentPauseText.substring(safeStart)
                }
                stop()
                closeParcelFileDescriptor(true)
                result.success(1)
                completeSpeakResult(0)
                completeSynthResult(0)
            }

            "stop" -> {
                isPaused = false
                pauseText = null
                stop()
                closeParcelFileDescriptor(true)
                lastProgress = 0
                result.success(1)
                completeSpeakResult(0)
                completeSynthResult(0)
            }

            "setEngine" -> {
                val engine: String = call.arguments.toString()
                setEngine(engine, result)
            }

            "setSpeechRate" -> {
                val rate: String = call.arguments.toString()
                // To make the FlutterTts API consistent across platforms,
                // Android 1.0 is mapped to flutter 0.5.
                setSpeechRate(rate.toFloat() * 2.0f)
                result.success(1)
            }

            "setVolume" -> {
                val volume: String = call.arguments.toString()
                setVolume(volume.toFloat(), result)
            }

            "setPitch" -> {
                val pitch: String = call.arguments.toString()
                setPitch(pitch.toFloat(), result)
            }

            "setLanguage" -> {
                val language: String = call.arguments.toString()
                setLanguage(language, result)
            }

            "getLanguages" -> getLanguages(result)
            "getVoices" -> getVoices(result)
            "getSpeechRateValidRange" -> getSpeechRateValidRange(result)
            "getEngines" -> getEngines(result)
            "getDefaultEngine" -> getDefaultEngine(result)
            "getDefaultVoice" -> getDefaultVoice(result)
            "setVoice" -> {
                val rawMap = call.arguments as? Map<*, *>
                if (rawMap == null) {
                    result.error("INVALID_ARGUMENTS", "setVoice requires a voice map", null)
                    return
                }
                val voice = HashMap<String?, String>()
                for ((k, v) in rawMap) {
                    if (k != null && k !is String) {
                        result.error("INVALID_ARGUMENTS", "setVoice map keys must be strings", null)
                        return
                    }
                    if (v !is String) {
                        result.error("INVALID_ARGUMENTS", "setVoice map values must be strings", null)
                        return
                    }
                    voice[k as? String] = v
                }
                setVoice(voice, result)
            }

            "clearVoice" -> clearVoice(result)

            "isLanguageAvailable" -> {
                val language: String = call.arguments.toString()
                val locale: Locale = Locale.forLanguageTag(language)
                result.success(isLanguageAvailable(locale))
            }

            "setSilence" -> {
                val silencems: String = call.arguments.toString()
                this.silencems = silencems.toInt()
                result.success(1)
            }

            "setSharedInstance" -> result.success(1)
            "isLanguageInstalled" -> {
                val language: String = call.arguments.toString()
                result.success(isLanguageInstalled(language))
            }

            "areLanguagesInstalled" -> {
                val rawList = call.arguments as? List<*>
                if (rawList == null || rawList.any { it != null && it !is String }) {
                    result.error(
                        "INVALID_ARGUMENTS",
                        "areLanguagesInstalled requires a list of language strings",
                        null
                    )
                    return
                }
                val languages = rawList.map { it as? String }
                result.success(areLanguagesInstalled(languages))
            }

            "setQueueMode" -> {
                val queueMode: String = call.arguments.toString()
                this.queueMode = queueMode.toInt()
                result.success(1)
            }

            "setAudioAttributesForNavigation" -> {
                setAudioAttributesForNavigation()
                result.success(1)
            }

            else -> result.notImplemented()
        }
    }

    private fun stripSsmlTags(ssml: String): String {
        return ssml
            .replace(Regex("<\\?[^>]*\\?>"), " ")
            .replace(Regex("<!--[\\s\\S]*?-->"), " ")
            .replace(Regex("<[^>]+>"), " ")
            .replace("&amp;", "&")
            .replace("&lt;", "<")
            .replace("&gt;", ">")
            .replace("&quot;", "\"")
            .replace("&apos;", "'")
            .replace(Regex("\\s+"), " ")
            .trim()
    }

    private fun handleSpeakSsml(call: MethodCall, result: Result) {
        val (rawText, focus) = when (val args = call.arguments) {
            is String -> Pair(args, false)
            is Map<*, *> -> {
                val textArg = args["text"] as? String
                val focusObj = args["focus"]
                if (textArg == null || (focusObj != null && focusObj !is Boolean)) {
                    result.error(
                        "INVALID_ARGUMENTS",
                        "speakSsml requires String or Map with String text and optional Boolean focus",
                        null
                    )
                    return
                }
                Pair(textArg, (focusObj as? Boolean) ?: false)
            }
            else -> {
                result.error(
                    "INVALID_ARGUMENTS",
                    "speakSsml requires String or Map with String text and optional Boolean focus",
                    null
                )
                return
            }
        }
        val plainText = stripSsmlTags(rawText)
        val delegatedCall = MethodCall("speak", mapOf("text" to plainText, "focus" to focus))
        handleSpeak(delegatedCall, result, retried = false)
    }

    private fun handleSpeak(call: MethodCall, result: Result, retried: Boolean) {
        val args = call.arguments as? Map<*, *>
        val textArg = args?.get("text") as? String
        val focusObj = args?.get("focus")
        if (textArg == null || (focusObj != null && focusObj !is Boolean)) {
            result.error("INVALID_ARGUMENTS", "speak requires String text and optional Boolean focus", null)
            return
        }
        var text: String = textArg
        val focus: Boolean = (focusObj as? Boolean) ?: false
        if (pauseText == null) {
            pauseText = text
            currentText = text
        }
        if (isPaused) {
            // Ensure the text hasn't changed
            if (currentText == text) {
                text = pauseText ?: text
            } else {
                pauseText = text
                currentText = text
                lastProgress = 0
            }
        }
        val shouldAwait = awaitSpeakCompletion && queueMode == TextToSpeech.QUEUE_FLUSH
        synchronized(this@FlutterTtsPlugin) {
            if (speaking && queueMode == TextToSpeech.QUEUE_FLUSH) {
                result.success(0)
                return
            }
            if (shouldAwait) {
                speaking = true
                speakResult = result
            }
        }
        val b = speak(text, focus)
        if (!b) {
            if (shouldAwait) {
                synchronized(this@FlutterTtsPlugin) {
                    speaking = false
                    speakResult = null
                }
            }
            if (!retried) {
                synchronized(this@FlutterTtsPlugin) {
                    val suspendedCall = Runnable { handleSpeak(call, result, retried = true) }
                    pendingMethodCalls.add(suspendedCall)
                }
            } else {
                result.success(0)
            }
            return
        }
        if (!shouldAwait) {
            result.success(1)
        }
    }

    private fun setSpeechRate(rate: Float) {
        tts?.setSpeechRate(rate)
    }

    private fun isLanguageAvailable(locale: Locale?): Boolean {
        val engine = tts ?: return false
        return engine.isLanguageAvailable(locale) >= TextToSpeech.LANG_AVAILABLE
    }

    private fun areLanguagesInstalled(languages: List<String?>): Map<String?, Boolean> {
        val result: MutableMap<String?, Boolean> = HashMap()
        for (language in languages) {
            result[language] = isLanguageInstalled(language)
        }
        return result
    }

    private fun isLanguageInstalled(language: String?): Boolean {
        if (language == null) return false
        val engine = tts ?: return false
        val locale: Locale = Locale.forLanguageTag(language)
        if (isLanguageAvailable(locale)) {
            var voiceToCheck: Voice? = null
            for (v in engine.voices.orEmpty()) {
                if (v.locale == locale && !v.isNetworkConnectionRequired) {
                    voiceToCheck = v
                    break
                }
            }
            if (voiceToCheck != null) {
                val features: Set<String> = voiceToCheck.features
                return (!features.contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED))
            }
        }
        return false
    }

    private fun setEngine(engine: String?, result: Result) {
        ttsStatus = null
        selectedEngine = engine
        engineResult = result
        tts?.shutdown()
        tts = TextToSpeech(context, onInitListenerWithCallback, engine)
    }

    private fun setLanguage(language: String?, result: Result) {
        if (language == null) {
            result.success(0)
            return
        }
        val locale: Locale = Locale.forLanguageTag(language)
        if (isLanguageAvailable(locale)) {
            tts?.language = locale
            result.success(1)
        } else {
            result.success(0)
        }
    }

    private fun setVoice(voice: HashMap<String?, String>, result: Result) {
        val engine = tts
        if (engine == null) {
            result.success(0)
            return
        }
        for (ttsVoice in engine.voices.orEmpty()) {
            if (ttsVoice.name == voice["name"] && ttsVoice.locale
                    .toLanguageTag() == voice["locale"]
            ) {
                engine.voice = ttsVoice
                result.success(1)
                return
            }
        }
        Log.d(tag, "Voice name not found: $voice")
        result.success(0)
    }

    private fun clearVoice(result: Result) {
        val engine = tts
        if (engine != null) {
            engine.voice = engine.defaultVoice
        }
        result.success(1)
    }

    private fun setVolume(volume: Float, result: Result) {
        if (volume in (0.0f..1.0f)) {
            bundle?.putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, volume)
            result.success(1)
        } else {
            Log.d(tag, "Invalid volume $volume value - Range is from 0.0 to 1.0")
            result.success(0)
        }
    }

    private fun setPitch(pitch: Float, result: Result) {
        if (pitch in (0.5f..2.0f)) {
            tts?.setPitch(pitch)
            result.success(1)
        } else {
            Log.d(tag, "Invalid pitch $pitch value - Range is from 0.5 to 2.0")
            result.success(0)
        }
    }

    private fun getVoices(result: Result) {
        val voices = ArrayList<HashMap<String, String>>()
        try {
            val engine = tts ?: run {
                result.success(null)
                return
            }
            for (voice in engine.voices.orEmpty()) {
                val voiceMap = HashMap<String, String>()
                readVoiceProperties(voiceMap, voice)
                voices.add(voiceMap)
            }
            result.success(voices)
        } catch (e: NullPointerException) {
            Log.d(tag, "getVoices: " + e.message)
            result.success(null)
        }
    }

    private fun getLanguages(result: Result) {
        val locales = ArrayList<String>()
        try {
            val engine = tts
            if (engine != null) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    // While this method was introduced in API level 21, it seems that it
                    // has not been implemented in the speech service side until API Level 23.
                    for (locale in engine.availableLanguages.orEmpty()) {
                        locales.add(locale.toLanguageTag())
                    }
                } else {
                    for (locale in Locale.getAvailableLocales()) {
                        if (locale.variant.isEmpty() && isLanguageAvailable(locale)) {
                            locales.add(locale.toLanguageTag())
                        }
                    }
                }
            }
        } catch (e: MissingResourceException) {
            Log.d(tag, "getLanguages: " + e.message)
        } catch (e: NullPointerException) {
            Log.d(tag, "getLanguages: " + e.message)
        }
        result.success(locales)
    }

    private fun getEngines(result: Result) {
        val engines = ArrayList<String>()
        try {
            for (engineInfo in tts?.engines.orEmpty()) {
                engines.add(engineInfo.name)
            }
        } catch (e: Exception) {
            Log.d(tag, "getEngines: " + e.message)
        }
        result.success(engines)
    }

    private fun getDefaultEngine(result: Result) {
        val defaultEngine: String? = tts?.defaultEngine
        result.success(defaultEngine)
    }

    private fun getDefaultVoice(result: Result) {
        val defaultVoice: Voice? = tts?.defaultVoice
        val voice = HashMap<String, String>()
        if (defaultVoice != null) {
            readVoiceProperties(voice, defaultVoice)
        }
        result.success(voice)
    }
    // Add voice properties into the voice map
    fun readVoiceProperties(map: MutableMap<String, String>, voice: Voice) {
        map["name"] = voice.name
        map["locale"] = voice.locale.toLanguageTag()
        map["quality"] = qualityToString(voice.quality)
        map["latency"] = latencyToString(voice.latency)
        map["network_required"] = if (voice.isNetworkConnectionRequired) "1" else "0"
        map["features"] = voice.features.joinToString(separator = "\t")
        
    }

    // Function to map quality integer to the constant name
    fun qualityToString(quality: Int): String {
        return when (quality) {
            Voice.QUALITY_VERY_HIGH -> "very high"
            Voice.QUALITY_HIGH -> "high"
            Voice.QUALITY_NORMAL -> "normal"
            Voice.QUALITY_LOW -> "low"
            Voice.QUALITY_VERY_LOW -> "very low"
            else -> "unknown"
        }
    }
    // Function to map latency integer to the constant name
    fun latencyToString(quality: Int): String {
        return when (quality) {
            Voice.LATENCY_VERY_HIGH -> "very high"
            Voice.LATENCY_HIGH -> "high"
            Voice.LATENCY_NORMAL -> "normal"
            Voice.LATENCY_LOW -> "low"
            Voice.LATENCY_VERY_LOW -> "very low"
            else -> "unknown"
        }
    }

    private fun getSpeechRateValidRange(result: Result) {
        // Valid values available in the android documentation.
        // https://developer.android.com/reference/android/speech/tts/TextToSpeech#setSpeechRate(float)
        // To make the FlutterTts API consistent across platforms,
        // we map Android 1.0 to flutter 0.5 and so on.
        val data = HashMap<String, String>()
        data["min"] = "0"
        data["normal"] = "0.5"
        data["max"] = "1.5"
        data["platform"] = "android"
        result.success(data)
    }

    private fun speak(text: String, focus: Boolean): Boolean {
        val uuid: String = UUID.randomUUID().toString()
        utterances[uuid] = text
        val engine = tts
        if (engine == null) {
            ttsStatus = null
            tts = TextToSpeech(context, onInitListenerWithoutCallback, selectedEngine)
            return false
        }
        if (focus) {
            requestAudioFocus()
        }
        val result = if (silencems > 0) {
            engine.playSilentUtterance(
                silencems.toLong(),
                TextToSpeech.QUEUE_FLUSH,
                SILENCE_PREFIX + uuid
            )
            engine.speak(text, TextToSpeech.QUEUE_ADD, bundle, uuid)
        } else {
            engine.speak(text, queueMode, bundle, uuid)
        }
        if (result == TextToSpeech.SUCCESS) {
            return true
        }
        utterances.remove(uuid)
        ttsStatus = null
        tts?.shutdown()
        tts = TextToSpeech(context, onInitListenerWithoutCallback, selectedEngine)
        return false
    }

    private fun stop() {
        if (awaitSynthCompletion) synth = false
        if (awaitSpeakCompletion) speaking = false
        tts?.stop()
    }

    private val maxSpeechInputLength: Int
        get() = TextToSpeech.getMaxSpeechInputLength()

    private fun closeParcelFileDescriptor(isError: Boolean) {
        val pfd = this.parcelFileDescriptor
        this.parcelFileDescriptor = null
        if (pfd != null) {
            try {
                if (isError) {
                    pfd.closeWithError("Error synthesizing TTS to file")
                } else {
                    pfd.close()
                }
            } catch (e: Exception) {
                Log.e(tag, "closeParcelFileDescriptor: ${e.message}")
            }
        }
    }

    private fun synthesizeToFile(text: String, fileName: String, isFullPath: Boolean): Boolean {
        val engine = tts ?: return false
        val synthBundle = bundle ?: Bundle().also { bundle = it }
        val fullPath: String
        val uuid: String = UUID.randomUUID().toString()
        synthBundle.putString(
            TextToSpeech.Engine.KEY_PARAM_UTTERANCE_ID,
            SYNTHESIZE_TO_FILE_PREFIX + uuid
        )

        var insertedUri: Uri? = null
        val result: Int =
            if (isFullPath) {
                val file = File(fileName)
                fullPath = file.path
                engine.synthesizeToFile(text, synthBundle, file, SYNTHESIZE_TO_FILE_PREFIX + uuid)
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val resolver = this.context?.contentResolver
                val contentValues = ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
                    put(MediaStore.MediaColumns.MIME_TYPE, "audio/wav")
                    put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_MUSIC)
                }
                val uri = resolver?.insert(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, contentValues)
                    ?: return false
                insertedUri = uri
                val pfd = try {
                    resolver.openFileDescriptor(uri, "rw")
                } catch (e: Exception) {
                    Log.e(tag, "openFileDescriptor failed: ${e.message}")
                    null
                }
                if (pfd == null) {
                    try {
                        resolver.delete(uri, null, null)
                    } catch (e: Exception) {
                        Log.e(tag, "delete orphaned MediaStore uri failed: ${e.message}")
                    }
                    return false
                }
                this.parcelFileDescriptor = pfd
                fullPath = uri.path + File.separatorChar + fileName
                engine.synthesizeToFile(text, synthBundle, pfd, SYNTHESIZE_TO_FILE_PREFIX + uuid)
            } else {
                val musicDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MUSIC)
                val file = File(musicDir, fileName)
                fullPath = file.path
                engine.synthesizeToFile(text, synthBundle, file, SYNTHESIZE_TO_FILE_PREFIX + uuid)
            }

        if (result == TextToSpeech.SUCCESS) {
            Log.d(tag, "Successfully created file : $fullPath")
            return true
        } else {
            closeParcelFileDescriptor(true)
            if (insertedUri != null) {
                try {
                    this.context?.contentResolver?.delete(insertedUri, null, null)
                } catch (e: Exception) {
                    Log.e(tag, "delete failed MediaStore uri failed: ${e.message}")
                }
            }
            Log.d(tag, "Failed creating file : $fullPath")
            return false
        }
    }

    private fun invokeMethod(method: String, arguments: Any) {
        handler?.post {
            methodChannel?.invokeMethod(
                method,
                arguments
            )
        }
    }

    // Method to set AudioAttributes for navigation usage
    private fun setAudioAttributesForNavigation() {
        val engine = tts ?: return
        val audioAttributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ASSISTANCE_NAVIGATION_GUIDANCE)
            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
            .build()
        engine.setAudioAttributes(audioAttributes)
    }

    private fun requestAudioFocus() {
        val manager = context?.getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return
        audioManager = manager

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
                .setOnAudioFocusChangeListener { /* opcional para monitorar mudanças de foco */ }
                .build()
            audioFocusRequest = request
            manager.requestAudioFocus(request)
        } else {
            manager.requestAudioFocus(null, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
        }
    }

    private fun releaseAudioFocus() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            audioFocusRequest?.let { audioManager?.abandonAudioFocusRequest(it) }
        } else {
            audioManager?.abandonAudioFocus(null)
        }
    }
}
