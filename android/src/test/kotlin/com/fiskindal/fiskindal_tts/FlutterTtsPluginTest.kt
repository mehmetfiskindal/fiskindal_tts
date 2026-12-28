package com.fiskindal.fiskindal_tts

import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.Mockito.anyString
import org.mockito.Mockito.eq
import org.mockito.Mockito.isNull
import org.mockito.Mockito.mock
import org.mockito.Mockito.times
import org.mockito.Mockito.verify
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class FlutterTtsPluginTest {

    private lateinit var plugin: FlutterTtsPlugin
    private lateinit var mockTts: TextToSpeech

    @Before
    fun setUp() {
        plugin = FlutterTtsPlugin()
        mockTts = mock(TextToSpeech::class.java)
        setPrivateField(plugin, "tts", mockTts)
        setPrivateField(plugin, "ttsStatus", TextToSpeech.SUCCESS)
        setPrivateField(plugin, "handler", Handler(Looper.getMainLooper()))
        setPrivateField(plugin, "bundle", Bundle())
    }

    private fun setPrivateField(target: Any, name: String, value: Any?) {
        val field = target.javaClass.getDeclaredField(name)
        field.isAccessible = true
        field.set(target, value)
    }

    @Test
    fun wrongTypedArgumentsReturnInvalidArgumentsError() {
        val badCalls = listOf(
            MethodCall("speak", "raw_string_instead_of_map"),
            MethodCall("speak", mapOf("text" to 123, "focus" to false)),
            MethodCall("speak", mapOf("text" to "hi", "focus" to "yes")),
            MethodCall("speakSsml", 123),
            MethodCall("speakSsml", mapOf("text" to 123, "focus" to false)),
            MethodCall("speakSsml", mapOf("text" to "<speak>hi</speak>", "focus" to "yes")),
            MethodCall("synthesizeToFile", "not_a_map"),
            MethodCall("synthesizeToFile", mapOf("text" to "hi")),
            MethodCall("synthesizeToFile", mapOf("fileName" to "a.wav")),
            MethodCall("synthesizeToFile", mapOf("text" to 123, "fileName" to "a.wav", "isFullPath" to true)),
            MethodCall("synthesizeToFile", mapOf("text" to "hi", "fileName" to "a.wav", "isFullPath" to "true")),
            MethodCall("setVoice", "not_a_map"),
            MethodCall("setVoice", mapOf("name" to 123)),
            MethodCall("setVoice", mapOf(123 to "en-US")),
            MethodCall("areLanguagesInstalled", "en-US"),
            MethodCall("areLanguagesInstalled", listOf(123)),
        )

        for (call in badCalls) {
            val result = mock(MethodChannel.Result::class.java)
            plugin.onMethodCall(call, result)
            verify(result).error(eq("INVALID_ARGUMENTS"), anyString(), isNull())
        }
    }

    @Test
    fun setVolumeAndSetPitchValidateRanges() {
        val highVol = mock(MethodChannel.Result::class.java)
        plugin.onMethodCall(MethodCall("setVolume", 1.5), highVol)
        verify(highVol).success(0)

        val lowVol = mock(MethodChannel.Result::class.java)
        plugin.onMethodCall(MethodCall("setVolume", -0.1), lowVol)
        verify(lowVol).success(0)

        val validVol = mock(MethodChannel.Result::class.java)
        plugin.onMethodCall(MethodCall("setVolume", 0.8), validVol)
        verify(validVol).success(1)

        val highPitch = mock(MethodChannel.Result::class.java)
        plugin.onMethodCall(MethodCall("setPitch", 3.0), highPitch)
        verify(highPitch).success(0)

        val lowPitch = mock(MethodChannel.Result::class.java)
        plugin.onMethodCall(MethodCall("setPitch", 0.2), lowPitch)
        verify(lowPitch).success(0)

        val validPitch = mock(MethodChannel.Result::class.java)
        plugin.onMethodCall(MethodCall("setPitch", 1.2), validPitch)
        verify(validPitch).success(1)
    }

    @Test
    fun stopAndPauseCompletePendingSpeakAndSynthResultsExactlyOnce() {
        val pendingSpeak = mock(MethodChannel.Result::class.java)
        val pendingSynth = mock(MethodChannel.Result::class.java)
        setPrivateField(plugin, "awaitSpeakCompletion", true)
        setPrivateField(plugin, "awaitSynthCompletion", true)
        setPrivateField(plugin, "speaking", true)
        setPrivateField(plugin, "synth", true)
        setPrivateField(plugin, "speakResult", pendingSpeak)
        setPrivateField(plugin, "synthResult", pendingSynth)

        val stopResult = mock(MethodChannel.Result::class.java)
        plugin.onMethodCall(MethodCall("stop", null), stopResult)
        verify(stopResult).success(1)

        // Calling pause afterwards must not double-reply to pendingSpeak/pendingSynth.
        val pauseResult = mock(MethodChannel.Result::class.java)
        plugin.onMethodCall(MethodCall("pause", null), pauseResult)
        verify(pauseResult).success(1)

        shadowOf(Looper.getMainLooper()).idle()

        verify(pendingSpeak, times(1)).success(0)
        verify(pendingSynth, times(1)).success(0)

        val speakingField = plugin.javaClass.getDeclaredField("speaking").apply { isAccessible = true }
        val synthField = plugin.javaClass.getDeclaredField("synth").apply { isAccessible = true }
        assertFalse(speakingField.getBoolean(plugin))
        assertFalse(synthField.getBoolean(plugin))
    }

    @Test
    fun utteranceProgressListenerRoutesStfPrefixSeparatelyFromSpeak() {
        val listenerField = plugin.javaClass.getDeclaredField("utteranceProgressListener")
        listenerField.isAccessible = true
        val listener = listenerField.get(plugin) as android.speech.tts.UtteranceProgressListener

        val pendingSpeak = mock(MethodChannel.Result::class.java)
        val pendingSynth = mock(MethodChannel.Result::class.java)
        setPrivateField(plugin, "awaitSpeakCompletion", true)
        setPrivateField(plugin, "awaitSynthCompletion", true)
        setPrivateField(plugin, "speaking", true)
        setPrivateField(plugin, "synth", true)
        setPrivateField(plugin, "speakResult", pendingSpeak)
        setPrivateField(plugin, "synthResult", pendingSynth)

        listener.onStop("STF_test-id", true)
        shadowOf(Looper.getMainLooper()).idle()

        verify(pendingSynth, times(1)).success(0)
        verify(pendingSpeak, times(0)).success(0)

        listener.onStop("SPEAK_test-id", true)
        shadowOf(Looper.getMainLooper()).idle()

        verify(pendingSpeak, times(1)).success(0)
    }

    @Test
    fun pauseHandlesOutOfBoundsLastProgressSafely() {
        setPrivateField(plugin, "pauseText", "hi")
        setPrivateField(plugin, "lastProgress", 999)

        val pauseResult = mock(MethodChannel.Result::class.java)
        plugin.onMethodCall(MethodCall("pause", null), pauseResult)
        verify(pauseResult).success(1)

        val pauseField = plugin.javaClass.getDeclaredField("pauseText")
        pauseField.isAccessible = true
        assertEquals("", pauseField.get(plugin))
    }

    @Test
    fun speakSsmlStripsTagsAndDelegatesToSpeak() {
        val result = mock(MethodChannel.Result::class.java)
        plugin.onMethodCall(
            MethodCall("speakSsml", mapOf("text" to "<speak>Hello <break time=\"200ms\"/> &amp; world</speak>", "focus" to false)),
            result
        )
        val currentTextField = plugin.javaClass.getDeclaredField("currentText").apply { isAccessible = true }
        assertEquals("Hello & world", currentTextField.get(plugin))
    }

    @Test
    fun onDetachedFromEngineHandlesNullTtsSafely() {
        val freshPlugin = FlutterTtsPlugin()
        val binding = mock(FlutterPlugin.FlutterPluginBinding::class.java)
        freshPlugin.onDetachedFromEngine(binding)
    }
}
