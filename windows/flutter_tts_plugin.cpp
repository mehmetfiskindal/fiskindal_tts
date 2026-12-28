#include "include/fiskindal_tts/flutter_tts_plugin.h"
// This must be included before many other Windows headers.
#include <windows.h>
#include <ppltasks.h>
#include <VersionHelpers.h>
#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>
#include <atomic>
#include <cstdint>
#include <map>
#include <memory>
#include <mutex>
#include <sstream>

typedef std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> FlutterResult;
//typedef flutter::MethodResult<flutter::EncodableValue>* PFlutterResult;

std::unique_ptr<flutter::MethodChannel<>> methodChannel;

#if defined(WINAPI_FAMILY) && (WINAPI_FAMILY == WINAPI_FAMILY_DESKTOP_APP)
#include <winrt/Windows.Media.SpeechSynthesis.h>
#include <winrt/Windows.Media.Playback.h>
#include <winrt/Windows.Media.Core.h>
using namespace winrt;
using namespace Windows::Media::SpeechSynthesis;
using namespace Concurrency;
using namespace std::chrono_literals;
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Foundation.Collections.h>
namespace {
	class FlutterTtsPlugin : public flutter::Plugin {
	public:
		static void RegisterWithRegistrar(flutter::PluginRegistrarWindows* registrar);
		FlutterTtsPlugin();
		virtual ~FlutterTtsPlugin();
	private:
		// Called when a method is called on this plugin's channel from Dart.
		void HandleMethodCall(
			const flutter::MethodCall<flutter::EncodableValue>& method_call,
			std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
		void speak(const std::string, FlutterResult);
		void pause();
		void continuePlay();
		void stop();
		void setVolume(const double);
		void setPitch(const double);
		void setRate(const double);
		void getVoices(flutter::EncodableList&);
		void setVoice(const std::string, const std::string, FlutterResult&);
		void clearVoice();
		void getLanguages(flutter::EncodableList&);
		void setLanguage(const std::string, FlutterResult&);
		bool isLanguageAvailable(const std::string);
		void getSpeechRateValidRange(flutter::EncodableMap&);
		void addMplayer();
		winrt::Windows::Foundation::IAsyncAction asyncSpeak(
			const std::string text,
			uint64_t generation,
			std::shared_ptr<std::atomic<bool>> alive);
		void completeSpeakResult(int value, uint64_t expectedGen, bool checkGen);
		bool speaking();
		bool paused();
		SpeechSynthesizer synth;
		winrt::Windows::Media::Playback::MediaPlayer mPlayer;
		winrt::event_token mediaEndedToken_{};
		std::mutex stateMutex_;
		std::shared_ptr<std::atomic<bool>> alive_ = std::make_shared<std::atomic<bool>>(true);
		uint64_t speakGeneration_ = 0;
		bool isPaused;
		bool isSpeaking;
		bool awaitSpeakCompletion;
		FlutterResult speakResult;
	};

	void FlutterTtsPlugin::RegisterWithRegistrar(
		flutter::PluginRegistrarWindows* registrar) {
		methodChannel =
			std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
				registrar->messenger(), "com.fiskindal.fiskindal_tts",
				&flutter::StandardMethodCodec::GetInstance());
		auto plugin = std::make_unique<FlutterTtsPlugin>();

		methodChannel->SetMethodCallHandler(
			[plugin_pointer = plugin.get()](const auto& call, auto result) {
			plugin_pointer->HandleMethodCall(call, std::move(result));
		});
		registrar->AddPlugin(std::move(plugin));
	}

	void FlutterTtsPlugin::completeSpeakResult(int value, uint64_t expectedGen, bool checkGen) {
		FlutterResult localResult;
		{
			std::lock_guard<std::mutex> lock(stateMutex_);
			if (checkGen && expectedGen != speakGeneration_) {
				return;
			}
			isSpeaking = false;
			if (speakResult) {
				localResult = std::move(speakResult);
			}
		}
		if (localResult) {
			localResult->Success(value);
		}
	}

	void FlutterTtsPlugin::addMplayer() {
		mPlayer = winrt::Windows::Media::Playback::MediaPlayer::MediaPlayer();
		auto alive = alive_;
		mediaEndedToken_ =
			mPlayer.MediaEnded([this, alive](Windows::Media::Playback::MediaPlayer const& sender,
				Windows::Foundation::IInspectable const& args)
				{
					if (!alive->load()) return;
					FlutterResult localResult;
					{
						std::lock_guard<std::mutex> lock(stateMutex_);
						isSpeaking = false;
						if (awaitSpeakCompletion && speakResult) {
							localResult = std::move(speakResult);
						}
					}
					if (methodChannel) {
						methodChannel->InvokeMethod("speak.onComplete", NULL);
					}
					if (localResult) {
						localResult->Success(1);
					}
				});
	}

	bool FlutterTtsPlugin::speaking() {
		std::lock_guard<std::mutex> lock(stateMutex_);
		return isSpeaking;
	}

	bool FlutterTtsPlugin::paused() {
		std::lock_guard<std::mutex> lock(stateMutex_);
		return isPaused;
	}

	winrt::Windows::Foundation::IAsyncAction FlutterTtsPlugin::asyncSpeak(
		const std::string text,
		uint64_t generation,
		std::shared_ptr<std::atomic<bool>> alive) {
		try {
			SpeechSynthesisStream speechStream{
				co_await synth.SynthesizeTextToStreamAsync(to_hstring(text))
			};
			if (!alive->load()) {
				co_return;
			}
			{
				std::lock_guard<std::mutex> lock(stateMutex_);
				if (generation != speakGeneration_) {
					co_return;
				}
			}
			winrt::param::hstring cType = L"Audio";
			winrt::Windows::Media::Core::MediaSource source =
				winrt::Windows::Media::Core::MediaSource::CreateFromStream(speechStream, cType);
			mPlayer.Source(source);
			mPlayer.Play();
		} catch (...) {
			if (!alive->load()) {
				co_return;
			}
			completeSpeakResult(0, generation, true);
			if (methodChannel) {
				methodChannel->InvokeMethod(
					"speak.onError",
					std::make_unique<flutter::EncodableValue>("Error synthesizing speech"));
			}
		}
	}

	void FlutterTtsPlugin::speak(const std::string text, FlutterResult result) {
		uint64_t generation = 0;
		FlutterResult priorResult;
		bool shouldAwait = false;
		{
			std::lock_guard<std::mutex> lock(stateMutex_);
			generation = ++speakGeneration_;
			isSpeaking = true;
			shouldAwait = awaitSpeakCompletion;
			if (shouldAwait) {
				if (speakResult) {
					priorResult = std::move(speakResult);
				}
				speakResult = std::move(result);
			}
		}
		if (priorResult) {
			priorResult->Success(0);
		}
		if (methodChannel) {
			methodChannel->InvokeMethod("speak.onStart", NULL);
		}
		if (!shouldAwait && result) {
			result->Success(1);
		}
		auto my_task{ asyncSpeak(text, generation, alive_) };
	};

	void FlutterTtsPlugin::pause() {
		mPlayer.Pause();
		{
			std::lock_guard<std::mutex> lock(stateMutex_);
			isPaused = true;
		}
		if (methodChannel) {
			methodChannel->InvokeMethod("speak.onPause", NULL);
		}
	}

	void FlutterTtsPlugin::continuePlay() {
		mPlayer.Play();
		{
			std::lock_guard<std::mutex> lock(stateMutex_);
			isPaused = false;
		}
		if (methodChannel) {
			methodChannel->InvokeMethod("speak.onContinue", NULL);
		}
	}

	void FlutterTtsPlugin::stop() {
		FlutterResult localResult;
		{
			std::lock_guard<std::mutex> lock(stateMutex_);
			++speakGeneration_;
			isSpeaking = false;
			isPaused = false;
			if (speakResult) {
				localResult = std::move(speakResult);
			}
		}
		if (methodChannel) {
			methodChannel->InvokeMethod("speak.onCancel", NULL);
		}
		if (localResult) {
			localResult->Success(0);
		}

		if (mediaEndedToken_) {
			mPlayer.MediaEnded(mediaEndedToken_);
			mediaEndedToken_ = {};
		}
		mPlayer.Close();
		addMplayer();
	}
	void FlutterTtsPlugin::setVolume(const double newVolume) { synth.Options().AudioVolume(newVolume); }

	void FlutterTtsPlugin::setPitch(const double newPitch) { synth.Options().AudioPitch(newPitch); }

	void FlutterTtsPlugin::setRate(const double newRate) { synth.Options().SpeakingRate(newRate + 0.5); }

	void FlutterTtsPlugin::getVoices(flutter::EncodableList& voices) {
		auto synthVoices = synth.AllVoices();
		std::for_each(begin(synthVoices), end(synthVoices), [&voices](const VoiceInformation& voice)
			{
				flutter::EncodableMap voiceInfo;
				voiceInfo[flutter::EncodableValue("locale")] = to_string(voice.Language());
				voiceInfo[flutter::EncodableValue("name")] = to_string(voice.DisplayName());
				//  Convert VoiceGender to string
				std::string gender;
				switch (voice.Gender()) {
					case VoiceGender::Male:
						gender = "male";
						break;
					case VoiceGender::Female:
						gender = "female";
						break;
					default:
						gender = "unknown";
						break;
				}
				voiceInfo[flutter::EncodableValue("gender")] = gender; 
				// Identifier example "HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Speech_OneCore\Voices\Tokens\MSTTS_V110_enUS_MarkM"
				voiceInfo[flutter::EncodableValue("identifier")] = to_string(voice.Id());
				voices.push_back(flutter::EncodableMap(voiceInfo));
			});
	}

	void FlutterTtsPlugin::setVoice(const std::string voiceLanguage, const std::string voiceName, FlutterResult& result) {
		bool found = false;
		auto voices = synth.AllVoices();
		VoiceInformation newVoice = synth.Voice();
		std::for_each(begin(voices), end(voices), [&voiceLanguage, &voiceName, &found, &newVoice](const VoiceInformation& voice)
			{
				if (to_string(voice.Language()) == voiceLanguage && to_string(voice.DisplayName()) == voiceName)
				{
					newVoice = voice;
					found = true;
				}
			});
		synth.Voice(newVoice);
		if (found) result->Success(1);
		else result->Success(0);
	}

	void FlutterTtsPlugin::clearVoice() {
		synth.Voice(SpeechSynthesizer::DefaultVoice());
	}

	bool FlutterTtsPlugin::isLanguageAvailable(const std::string voiceLanguage) {
		auto voices = synth.AllVoices();
		for (const auto& voice : voices) {
			if (to_string(voice.Language()) == voiceLanguage) {
				return true;
			}
		}
		return false;
	}

	void FlutterTtsPlugin::getSpeechRateValidRange(flutter::EncodableMap& range) {
		range[flutter::EncodableValue("min")] = flutter::EncodableValue("0.0");
		range[flutter::EncodableValue("normal")] = flutter::EncodableValue("0.5");
		range[flutter::EncodableValue("max")] = flutter::EncodableValue("5.5");
		range[flutter::EncodableValue("platform")] = flutter::EncodableValue("windows");
	}

	void FlutterTtsPlugin::getLanguages(flutter::EncodableList& languages) {
		auto synthVoices = synth.AllVoices();
		std::set<flutter::EncodableValue> languagesSet = {};
		std::for_each(begin(synthVoices), end(synthVoices), [&languagesSet](const VoiceInformation& voice)
			{
				languagesSet.insert(flutter::EncodableValue(to_string(voice.Language())));
			});
		std::for_each(begin(languagesSet), end(languagesSet), [&languages](const flutter::EncodableValue value)
			{
				languages.push_back(value);
			});
	}
	void FlutterTtsPlugin::setLanguage(const std::string voiceLanguage, FlutterResult& result) {
		bool found = false;
		auto voices = synth.AllVoices();
		VoiceInformation newVoice = synth.Voice();
		std::for_each(begin(voices), end(voices), [&voiceLanguage, &newVoice, &found](const VoiceInformation& voice)
			{
				if (to_string(voice.Language()) == voiceLanguage) {
					newVoice = voice;
					found = true;
				}
			});
		synth.Voice(newVoice);
		if (found) result->Success(1);
		else result->Success(0);
	}


	FlutterTtsPlugin::FlutterTtsPlugin() {
		synth = SpeechSynthesizer();
		addMplayer();
		isPaused = false;
		isSpeaking = false;
		awaitSpeakCompletion = false;
		speakResult = FlutterResult();
	}

	FlutterTtsPlugin::~FlutterTtsPlugin() {
		alive_->store(false);
		if (mediaEndedToken_) {
			mPlayer.MediaEnded(mediaEndedToken_);
			mediaEndedToken_ = {};
		}
		completeSpeakResult(0, 0, false);
		mPlayer.Close();
	}

	void FlutterTtsPlugin::HandleMethodCall(
		const flutter::MethodCall<flutter::EncodableValue>& method_call,
		FlutterResult result) {
		if (method_call.method_name().compare("getPlatformVersion") == 0) {
			std::ostringstream version_stream;
			version_stream << "Windows UWP";
			result->Success(flutter::EncodableValue(version_stream.str()));
		}

#else
#include <string>
#include <atlstr.h>
#include <array>
#include <sapi.h>
#pragma warning(disable:4996)
#include <sphelper.h>
#pragma warning(default: 4996)
namespace {

	class FlutterTtsPlugin : public flutter::Plugin {
	public:
		static void RegisterWithRegistrar(flutter::PluginRegistrarWindows* registrar);
		FlutterTtsPlugin();
		virtual ~FlutterTtsPlugin();
	private:
		// Called when a method is called on this plugin's channel from Dart.
		void HandleMethodCall(
			const flutter::MethodCall<flutter::EncodableValue>& method_call,
			std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

		void speak(const std::string, FlutterResult);
		void pause();
		void continuePlay();
		void stop();
		void setVolume(const double);
		void setPitch(const double);
		void setRate(const double);
		void getVoices(flutter::EncodableList&);
		void setVoice(const std::string, const std::string, FlutterResult&);
		void clearVoice();
		void getLanguages(flutter::EncodableList&);
		void setLanguage(const std::string, FlutterResult&);
		struct WaitContext {
			FlutterTtsPlugin* plugin;
			uint64_t generation;
		};
		bool isLanguageAvailable(const std::string);
		void getSpeechRateValidRange(flutter::EncodableMap&);
		void completeSpeakResult(int value, uint64_t expectedGen, bool checkGen);
		void unregisterWaitHandles();
		static void CALLBACK setResult(PVOID lpParam, BOOLEAN TimerOrWaitFired);
		static void CALLBACK onCompletion(PVOID lpParam, BOOLEAN TimerOrWaitFired);

		ISpVoice* pVoice;
		bool awaitSpeakCompletion = false;
		bool isPaused;
		double pitch;
		bool speaking();
		bool paused();
		std::mutex resultMutex_;
		uint64_t speakGeneration_ = 0;
		WaitContext completionContext_{ this, 0 };
		WaitContext resultContext_{ this, 0 };
		FlutterResult speakResult;
		HANDLE completionWaitHandle;
		HANDLE resultWaitHandle;
	};

	void FlutterTtsPlugin::RegisterWithRegistrar(
		flutter::PluginRegistrarWindows* registrar) {
		methodChannel =
			std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
				registrar->messenger(), "com.fiskindal.fiskindal_tts",
				&flutter::StandardMethodCodec::GetInstance());
		auto plugin = std::make_unique<FlutterTtsPlugin>();
		methodChannel->SetMethodCallHandler(
			[plugin_pointer = plugin.get()](const auto& call, auto result) {
			plugin_pointer->HandleMethodCall(call, std::move(result));
		});

		registrar->AddPlugin(std::move(plugin));
	}

	FlutterTtsPlugin::FlutterTtsPlugin() {
		completionWaitHandle = NULL;
		resultWaitHandle = NULL;
		isPaused = false;
		speakResult = NULL;
		pVoice = NULL;
		HRESULT hr;
		hr = CoInitializeEx(NULL, COINIT_APARTMENTTHREADED);
		if (FAILED(hr))
		{
			throw std::exception("TTS init failed");
		}

		hr = CoCreateInstance(CLSID_SpVoice, NULL, CLSCTX_ALL, IID_ISpVoice, (void**)&pVoice);
		if (FAILED(hr))
		{
			throw std::exception("TTS create instance failed");
		}
		pitch = 1.0;
	}

	FlutterTtsPlugin::~FlutterTtsPlugin() {
		{
			std::lock_guard<std::mutex> lock(resultMutex_);
			++speakGeneration_;
		}
		unregisterWaitHandles();
		completeSpeakResult(0, 0, false);
		if (pVoice != NULL) {
			pVoice->Release();
			pVoice = NULL;
		}
		::CoUninitialize();
	}

	void FlutterTtsPlugin::completeSpeakResult(int value, uint64_t expectedGen, bool checkGen) {
		FlutterResult localResult;
		{
			std::lock_guard<std::mutex> lock(resultMutex_);
			if (checkGen && expectedGen != speakGeneration_) {
				return;
			}
			if (speakResult) {
				localResult = std::move(speakResult);
			}
		}
		if (localResult) {
			localResult->Success(value);
		}
	}

	void FlutterTtsPlugin::unregisterWaitHandles() {
		if (completionWaitHandle != NULL) {
			UnregisterWaitEx(completionWaitHandle, INVALID_HANDLE_VALUE);
			completionWaitHandle = NULL;
		}
		if (resultWaitHandle != NULL) {
			UnregisterWaitEx(resultWaitHandle, INVALID_HANDLE_VALUE);
			resultWaitHandle = NULL;
		}
	}

	void CALLBACK FlutterTtsPlugin::setResult(PVOID lpParam, BOOLEAN TimerOrWaitFired) {
		auto* ctx = static_cast<WaitContext*>(lpParam);
		if (ctx != nullptr && ctx->plugin != nullptr) {
			ctx->plugin->completeSpeakResult(1, ctx->generation, true);
		}
	}

	void CALLBACK FlutterTtsPlugin::onCompletion(PVOID lpParam, BOOLEAN TimerOrWaitFired) {
		auto* ctx = static_cast<WaitContext*>(lpParam);
		if (ctx == nullptr || ctx->plugin == nullptr) return;
		{
			std::lock_guard<std::mutex> lock(ctx->plugin->resultMutex_);
			if (ctx->generation != ctx->plugin->speakGeneration_) {
				return;
			}
		}
		if (methodChannel) {
			methodChannel->InvokeMethod("speak.onComplete", NULL);
		}
	}

	bool FlutterTtsPlugin::speaking()
	{
		SPVOICESTATUS status;
		pVoice->GetStatus(&status, NULL);
		if (status.dwRunningState == SPRS_IS_SPEAKING) return true;
		return false;
	}
	bool FlutterTtsPlugin::paused() { return isPaused; }


	std::string escapeXml(const std::string& input) {
		std::string output;
		output.reserve(input.size());
		for (char c : input) {
			switch (c) {
				case '&': output.append("&amp;"); break;
				case '<': output.append("&lt;"); break;
				case '>': output.append("&gt;"); break;
				case '"': output.append("&quot;"); break;
				case '\'': output.append("&apos;"); break;
				default: output.push_back(c); break;
			}
		}
		return output;
	}

	void FlutterTtsPlugin::speak(const std::string text, FlutterResult result) {
		HRESULT hr;
		const std::string arg = "<PITCH MIDDLE = '" + std::to_string(int((pitch - 1) * 10 * (1 + (pitch < 1)) )) + "'/>" + escapeXml(text);

		int wchars_num = MultiByteToWideChar(CP_UTF8, 0, arg.c_str(), -1, NULL, 0);
		wchar_t* wstr = new wchar_t[wchars_num];
		MultiByteToWideChar(CP_UTF8, 0, arg.c_str(), -1, wstr, wchars_num);
		unregisterWaitHandles();
		uint64_t generation = 0;
		{
			std::lock_guard<std::mutex> lock(resultMutex_);
			generation = ++speakGeneration_;
		}
		hr = pVoice->Speak(wstr, 1, NULL);
		delete[] wstr;
		HANDLE speakCompletionHandle = pVoice->SpeakCompleteEvent();
		if (methodChannel) {
			methodChannel->InvokeMethod("speak.onStart", NULL);
		}
		completionContext_ = WaitContext{ this, generation };
		RegisterWaitForSingleObject(&completionWaitHandle, speakCompletionHandle, (WAITORTIMERCALLBACK)&FlutterTtsPlugin::onCompletion, &completionContext_, INFINITE, WT_EXECUTEONLYONCE);
		if (awaitSpeakCompletion){
			completeSpeakResult(0, 0, false);
			{
				std::lock_guard<std::mutex> lock(resultMutex_);
				speakResult = std::move(result);
			}
			resultContext_ = WaitContext{ this, generation };
			RegisterWaitForSingleObject(&resultWaitHandle, speakCompletionHandle, (WAITORTIMERCALLBACK)&FlutterTtsPlugin::setResult, &resultContext_, INFINITE, WT_EXECUTEONLYONCE);
		}
		else result->Success(1);
	}
	void FlutterTtsPlugin::pause()
	{
		if (isPaused == false)
		{
			pVoice->Pause();
			isPaused = true;
		}
		if (methodChannel) {
			methodChannel->InvokeMethod("speak.onPause", NULL);
		}
	}
	void FlutterTtsPlugin::continuePlay()
	{
		isPaused = false;
		pVoice->Resume();
		if (methodChannel) {
			methodChannel->InvokeMethod("speak.onContinue", NULL);
		}
	}
	void FlutterTtsPlugin::stop()
	{
		{
			std::lock_guard<std::mutex> lock(resultMutex_);
			++speakGeneration_;
		}
		unregisterWaitHandles();
		pVoice->Speak(L"", 2, NULL);
		pVoice->Resume();
		isPaused = false;
		completeSpeakResult(0, 0, false);
		if (methodChannel) {
			methodChannel->InvokeMethod("speak.onCancel", NULL);
		}
	}
	void FlutterTtsPlugin::setVolume(const double newVolume)
	{
		const USHORT volume = (short)(100 * newVolume);
		pVoice->SetVolume(volume);
	}
	void FlutterTtsPlugin::setPitch(const double newPitch) {pitch = newPitch;}
	void FlutterTtsPlugin::setRate(const double newRate)
	{
		const long speechRate = (long)((newRate - 0.5) * 15);
		pVoice->SetRate(speechRate);
	}
	void FlutterTtsPlugin::getVoices(flutter::EncodableList& voices) {
		HRESULT hr;
		CComPtr<IEnumSpObjectTokens> cpEnum;
		hr = SpEnumTokens(SPCAT_VOICES, NULL, NULL, &cpEnum);
		if (FAILED(hr)) return;

		ULONG ulCount = 0;
		// Get the number of voices.
		hr = cpEnum->GetCount(&ulCount);
		if (FAILED(hr)) return;
		while (ulCount--)
		{
			CComPtr<ISpObjectToken> cpVoiceToken;
			hr = cpEnum->Next(1, &cpVoiceToken, NULL);
			if (FAILED(hr)) return;
			CComPtr<ISpDataKey> cpAttribKey;
			hr = cpVoiceToken->OpenKey(L"Attributes", &cpAttribKey);
			if (FAILED(hr)) continue;
			WCHAR* psz = NULL;
			hr = cpAttribKey->GetStringValue(L"Language", &psz);
			if (FAILED(hr) || psz == NULL) continue;
			wchar_t locale[25];
			LCIDToLocaleName((LCID)std::strtol(CW2A(psz), NULL, 16), locale, 25, 0);
			::CoTaskMemFree(psz);
			std::string language = CW2A(locale);
			psz = NULL;
			hr = cpAttribKey->GetStringValue(L"Name", &psz);
			if (FAILED(hr) || psz == NULL) continue;
			std::string name = CW2A(psz);
			::CoTaskMemFree(psz);
			flutter::EncodableMap voiceInfo;
			voiceInfo[flutter::EncodableValue("locale")] = language;
			voiceInfo[flutter::EncodableValue("name")] = name;
			voices.push_back(flutter::EncodableMap(voiceInfo));
		}
	}
	void FlutterTtsPlugin::setVoice(const std::string voiceLanguage, const std::string voiceName, FlutterResult& result) {
		HRESULT hr;
		CComPtr<IEnumSpObjectTokens> cpEnum;
		hr = SpEnumTokens(SPCAT_VOICES, NULL, NULL, &cpEnum);
		if (FAILED(hr)) { result->Success(0); return; }
		ULONG ulCount = 0;
		hr = cpEnum->GetCount(&ulCount);
		if (FAILED(hr)) { result->Success(0); return; }
		bool success = false;
		while (ulCount--)
		{
			CComPtr<ISpObjectToken> cpVoiceToken;
			hr = cpEnum->Next(1, &cpVoiceToken, NULL);
			if (FAILED(hr)) { result->Success(0); return; }
			CComPtr<ISpDataKey> cpAttribKey;
			hr = cpVoiceToken->OpenKey(L"Attributes", &cpAttribKey);
			if (FAILED(hr)) continue;
			WCHAR* psz = NULL;
			hr = cpAttribKey->GetStringValue(L"Name", &psz);
			if (FAILED(hr) || psz == NULL) continue;
			std::string name = CW2A(psz);
			::CoTaskMemFree(psz);
			psz = NULL;
			hr = cpAttribKey->GetStringValue(L"Language", &psz);
			if (FAILED(hr) || psz == NULL) continue;
			wchar_t locale[25];
			LCIDToLocaleName((LCID)std::strtol(CW2A(psz), NULL, 16), locale, 25, 0);
			::CoTaskMemFree(psz);
			std::string language = CW2A(locale);
			if (name == voiceName && language == voiceLanguage)
			{
				pVoice->SetVoice(cpVoiceToken);
				success = true;
			}
		}
		result->Success(success ? 1 : 0);
	}
	void FlutterTtsPlugin::clearVoice() {
		if (pVoice != NULL) {
			pVoice->SetVoice(NULL);
		}
	}

	bool FlutterTtsPlugin::isLanguageAvailable(const std::string voiceLanguage) {
		HRESULT hr;
		CComPtr<IEnumSpObjectTokens> cpEnum;
		hr = SpEnumTokens(SPCAT_VOICES, NULL, NULL, &cpEnum);
		if (FAILED(hr)) return false;
		ULONG ulCount = 0;
		hr = cpEnum->GetCount(&ulCount);
		if (FAILED(hr)) return false;
		while (ulCount--)
		{
			CComPtr<ISpObjectToken> cpVoiceToken;
			hr = cpEnum->Next(1, &cpVoiceToken, NULL);
			if (FAILED(hr)) return false;
			CComPtr<ISpDataKey> cpAttribKey;
			hr = cpVoiceToken->OpenKey(L"Attributes", &cpAttribKey);
			if (FAILED(hr)) continue;
			WCHAR* psz = NULL;
			hr = cpAttribKey->GetStringValue(L"Language", &psz);
			if (FAILED(hr) || psz == NULL) continue;
			wchar_t locale[25];
			LCIDToLocaleName((LCID)std::strtol(CW2A(psz), NULL, 16), locale, 25, 0);
			std::string language = CW2A(locale);
			::CoTaskMemFree(psz);
			if (language == voiceLanguage) {
				return true;
			}
		}
		return false;
	}

	void FlutterTtsPlugin::getSpeechRateValidRange(flutter::EncodableMap& range) {
		range[flutter::EncodableValue("min")] = flutter::EncodableValue("0.0");
		range[flutter::EncodableValue("normal")] = flutter::EncodableValue("0.5");
		range[flutter::EncodableValue("max")] = flutter::EncodableValue("1.0");
		range[flutter::EncodableValue("platform")] = flutter::EncodableValue("windows");
	}

	void FlutterTtsPlugin::getLanguages(flutter::EncodableList& languages)
	{
		HRESULT hr;
		CComPtr<IEnumSpObjectTokens> cpEnum;
		hr = SpEnumTokens(SPCAT_VOICES, NULL, NULL, &cpEnum);
		if (FAILED(hr)) return;

		ULONG ulCount = 0;
		// Get the number of voices.
		hr = cpEnum->GetCount(&ulCount);
		if (FAILED(hr)) return;
		std::set<flutter::EncodableValue> languagesSet = {};
		while (ulCount--)
		{
			CComPtr<ISpObjectToken> cpVoiceToken;
			hr = cpEnum->Next(1, &cpVoiceToken, NULL);
			if (FAILED(hr)) return;
			CComPtr<ISpDataKey> cpAttribKey;
			hr = cpVoiceToken->OpenKey(L"Attributes", &cpAttribKey);
			if (FAILED(hr)) continue;

			WCHAR* psz = NULL;
			hr = cpAttribKey->GetStringValue(L"Language", &psz);
			if (FAILED(hr) || psz == NULL) continue;
			wchar_t locale[25];
			LCIDToLocaleName((LCID)std::strtol(CW2A(psz), NULL, 16), locale, 25, 0);
			std::string language = CW2A(locale);
			languagesSet.insert(flutter::EncodableValue(language));
			::CoTaskMemFree(psz);
		}
		std::for_each(begin(languagesSet), end(languagesSet), [&languages](const flutter::EncodableValue value)
			{
				languages.push_back(value);
			});
	}

	void FlutterTtsPlugin::setLanguage(const std::string voiceLanguage, FlutterResult& result) {
		HRESULT hr;
		CComPtr<IEnumSpObjectTokens> cpEnum;
		hr = SpEnumTokens(SPCAT_VOICES, NULL, NULL, &cpEnum);
		if (FAILED(hr)) { result->Success(0); return; }
		ULONG ulCount = 0;
		hr = cpEnum->GetCount(&ulCount);
		if (FAILED(hr)) { result->Success(0); return; }
		bool found = false;
		while (ulCount--)
		{
			CComPtr<ISpObjectToken> cpVoiceToken;
			hr = cpEnum->Next(1, &cpVoiceToken, NULL);
			if (FAILED(hr)) { result->Success(0); return; }
			CComPtr<ISpDataKey> cpAttribKey;
			hr = cpVoiceToken->OpenKey(L"Attributes", &cpAttribKey);
			if (FAILED(hr)) continue;

			WCHAR* psz = NULL;
			hr = cpAttribKey->GetStringValue(L"Language", &psz);
			if (FAILED(hr) || psz == NULL) continue;
			wchar_t locale[25];
			LCIDToLocaleName((LCID)std::strtol(CW2A(psz), NULL, 16), locale, 25, 0);
			std::string language = CW2A(locale);
			if (language == voiceLanguage)
			{
				pVoice->SetVoice(cpVoiceToken);
				found = true;
			}
			::CoTaskMemFree(psz);
		}
		if (found) result->Success(1);
		else result->Success(0);
	}


	void FlutterTtsPlugin::HandleMethodCall(
		const flutter::MethodCall<flutter::EncodableValue>& method_call,
		FlutterResult result) {

		if (method_call.method_name().compare("getPlatformVersion") == 0) {
			std::ostringstream version_stream;
			version_stream << "Windows ";
			if (IsWindows10OrGreater()) {
				version_stream << "10+";
			}
			else if (IsWindows8OrGreater()) {
				version_stream << "8";
			}
			else if (IsWindows7OrGreater()) {
				version_stream << "7";
			}
			result->Success(flutter::EncodableValue(version_stream.str()));
		}
#endif
		else if (method_call.method_name().compare("awaitSpeakCompletion") == 0) {
			if (!method_call.arguments()) { result->Success(0); return; }
			const flutter::EncodableValue& arg = *method_call.arguments();
			if (std::holds_alternative<bool>(arg)) {
				awaitSpeakCompletion = std::get<bool>(arg);
				result->Success(1);
			}
			else result->Success(0);
		}
		else if (method_call.method_name().compare("speak") == 0) {
			if (isPaused) { continuePlay(); result->Success(1); return; }
			if (!method_call.arguments()) { result->Success(0); return; }
			const flutter::EncodableValue& arg = *method_call.arguments();
			if (std::holds_alternative<std::string>(arg)) {
				if (!speaking()) {
					const std::string text = std::get<std::string>(arg);
					speak(text, std::move(result));
				}
				else result->Success(0);
			}
			else result->Success(0);
		}
		else if (method_call.method_name().compare("pause") == 0) {
			FlutterTtsPlugin::pause();
			result->Success(1);
		}
		else if (method_call.method_name().compare("setLanguage") == 0) {
			if (!method_call.arguments()) { result->Success(0); return; }
			const flutter::EncodableValue& arg = *method_call.arguments();
			if (std::holds_alternative<std::string>(arg)) {
				const std::string lang = std::get<std::string>(arg);
				setLanguage(lang, result);
			}
			else result->Success(0);
		}
		else if (method_call.method_name().compare("setVolume") == 0) {
			if (!method_call.arguments()) { result->Success(0); return; }
			const flutter::EncodableValue& arg = *method_call.arguments();
			if (std::holds_alternative<double>(arg)) {
				const double newVolume = std::get<double>(arg);
				setVolume(newVolume);
				result->Success(1);
			}
			else result->Success(0);
		}
		else if (method_call.method_name().compare("setSpeechRate") == 0) {
			if (!method_call.arguments()) { result->Success(0); return; }
			const flutter::EncodableValue& arg = *method_call.arguments();
			if (std::holds_alternative<double>(arg)) {
				const double newRate = std::get<double>(arg);
				setRate(newRate);
				result->Success(1);
			}
			else result->Success(0);
		}
		else if (method_call.method_name().compare("setPitch") == 0) {
			if (!method_call.arguments()) { result->Success(0); return; }
			const flutter::EncodableValue& arg = *method_call.arguments();
			if (std::holds_alternative<double>(arg)) {
				const double newPitch = std::get<double>(arg);
				setPitch(newPitch);
				result->Success(1);
			}
			else result->Success(0);
		}
		else if (method_call.method_name().compare("setVoice") == 0) {
			if (!method_call.arguments()) { result->Success(0); return; }
			const flutter::EncodableValue& arg = *method_call.arguments();
			if (std::holds_alternative<flutter::EncodableMap>(arg)) {
				const flutter::EncodableMap& voiceInfo = std::get<flutter::EncodableMap>(arg);
				std::string voiceLanguage = "";
				std::string voiceName = "";
				auto voiceLanguage_it = voiceInfo.find(flutter::EncodableValue("locale"));
				if (voiceLanguage_it != voiceInfo.end() &&
					std::holds_alternative<std::string>(voiceLanguage_it->second)) {
					voiceLanguage = std::get<std::string>(voiceLanguage_it->second);
				}
				auto voiceName_it = voiceInfo.find(flutter::EncodableValue("name"));
				if (voiceName_it != voiceInfo.end() &&
					std::holds_alternative<std::string>(voiceName_it->second)) {
					voiceName = std::get<std::string>(voiceName_it->second);
				}
				setVoice(voiceLanguage, voiceName, result);
			}
			else result->Success(0);
		}
		else if (method_call.method_name().compare("stop") == 0) {
			stop();
			result->Success(1);
		}
		else if (method_call.method_name().compare("getLanguages") == 0) {
			flutter::EncodableList l;
			getLanguages(l);
			result->Success(l);
		}
		else if (method_call.method_name().compare("getVoices") == 0) {
			flutter::EncodableList l;
			getVoices(l);
			result->Success(l);
		}
		else if (method_call.method_name().compare("clearVoice") == 0) {
			clearVoice();
			result->Success(1);
		}
		else if (method_call.method_name().compare("isLanguageAvailable") == 0) {
			if (!method_call.arguments()) { result->Success(false); return; }
			const flutter::EncodableValue& arg = *method_call.arguments();
			if (std::holds_alternative<std::string>(arg)) {
				const std::string lang = std::get<std::string>(arg);
				result->Success(isLanguageAvailable(lang));
			}
			else result->Success(false);
		}
		else if (method_call.method_name().compare("getSpeechRateValidRange") == 0) {
			flutter::EncodableMap range;
			getSpeechRateValidRange(range);
			result->Success(range);
		}
		else {
			result->NotImplemented();
		}
	}
}

void FlutterTtsPluginRegisterWithRegistrar(
	FlutterDesktopPluginRegistrarRef registrar) {
	FlutterTtsPlugin::RegisterWithRegistrar(
		flutter::PluginRegistrarManager::GetInstance()
		->GetRegistrar<flutter::PluginRegistrarWindows>(registrar));
}
