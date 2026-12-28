# fiskindal_tts — Kritik Hata ve Kararlılık Düzeltmeleri Tasarım Dokümanı

**Tarih:** 2026-12-28  
**Kapsam:** Dart çekirdek katmanı + 5 desteklenen platform (Android, iOS, macOS, Windows, Web) + regresyon testleri

---

## 1. Amaç ve Neden

`fiskindal_tts`, `flutter_tts` tabanından çatallanıp yeniden yapılandırılmış çok platformlu bir Flutter TTS eklentisidir. Mevcut kod tabanında üretim ortamında doğrudan çökme (crash), sonsuza kadar askıda kalan `Future`, bellek/kaynak sızıntısı ve çoklu örnek (multi-instance) callback çakışmasına yol açan somut hatalar bulunmaktadır.

Bu çalışmanın amacı, **mevcut public Dart API'sini kırmadan** (geriye dönük uyumlu biçimde) eklentinin tüm platformlardaki çalışma zamanı güvenilirliğini, hata yönetimini ve kaynak temizliğini sağlamlaştırmaktır.

---

## 2. Hedefler, Hedef Dışı Olanlar ve Anti-Hedefler

### Hedefler
- **Sıfır önlenebilir native crash:** Geçersiz/eksik argümanlar, null referanslar veya sınır dışı indeksler nedeniyle Kotlin (`!!`) ve Swift (`as!`) tarafında uygulama çökmesini ortadan kaldırmak; bunun yerine `FlutterError` / `PlatformException` veya belgelenmiş `0` dönüş kodunu üretmek.
- **Askıda kalan Future olmaması:** `awaitSpeakCompletion(true)` ve `awaitSynthCompletion(true)` etkinleştirildiğinde üst üste gelen `speak`, `stop`, `pause`, `cancel` veya hata senaryolarında bekleyen `Result` / `FlutterResult` / `Completer` nesnelerinin her zaman tam bir kez (exactly-once) tamamlanmasını garanti etmek.
- **Güvenli çoklu örnek ve yaşam döngüsü (Dart):** Birden fazla `FlutterTts` örneği oluşturulduğunda callback'lerin birbirini ezmesini engellemek ve kaynak temizliği için opsiyonel `dispose()` metodu sunmak.
- **Kaynak ve bellek güvenliği (Native):** Android `onDetachedFromEngine` temizliği, `ParcelFileDescriptor` kapatma/sıfırlama, Windows Win32 wait handle iptali ve UWP `MediaEnded` event token iptali.
- **Web tutarlılığı:** Web eklentisinin dönüş değerleri (`1`/`0`), `setVoice` dil senkronizasyonu ve `pause` sonrası farklı metin okuma davranışını diğer platformlarla hizalamak.
- **Regresyon test kapsamı:** Dart tarafındaki tüm yeni yaşam döngüsü, çoklu-örnek, hata ve sınır senaryolarını birim testlerle sabitlemek.

### Hedef Dışı Olanlar (Bu Fazda Yapılmayacak)
- Public Dart API metod imzalarının `Future<dynamic>`'ten güçlü tipli modellere dönüştürülmesi (breaking change).
- `plugin_platform_interface` federated plugin mimarisine geçiş.
- Yeni ürün özellikleri: Linux desteği, SSML desteği, uzun metin otomatik bölme, Windows `synthesizeToFile` veya Windows `onProgress`.
- `README.md`, `CHANGELOG.md` veya CI/CD workflow yeniden yazımı.

### Anti-Hedefler
- Mevcut `FlutterTts` kullanıcılarının kodunda derleme hatası veya davranış kırılması yaratmak.
- Platformlar arası `MethodChannel` adını (`com.fiskindal.fiskindal_tts`) veya mevcut metod adlarını değiştirmek.
- `FlutterResult` / Android `Result` nesnesini iki kez tamamlamak (double-reply crash'i yaratmak).

---

## 3. Teknik Kısıtlar

- **Dart / Flutter:** `sdk: ">=3.4.0 <4.0.0"`, `analysis_options.yaml` içinde `strict-casts: true`, `strict-inference: true`, `strict-raw-types: true` kuralları geçerlidir. `flutter analyze` (paket kökünde) ve `flutter test` sıfır hata ile geçmelidir.
- **Android:** `minSdkVersion 24`, `compileSdk 36`, Kotlin `2.2.20`, Java 11. `TextToSpeech` `onRangeStart` yalnızca API 26+ cihazlarda çağrılır.
- **iOS:** Deployment target `12.0`, Swift `5.0`. `AVSpeechSynthesizer.write(_:toBufferCallback:)` iOS 13+, `AVAudioFormat` düzeltmesi iOS 17+ ile koşulludur.
- **macOS:** Deployment target `10.15`, Swift `5.0`. `AVSpeechSynthesizer.write` macOS 10.15+, premium voice quality macOS 13.0+, `AVAudioFormat` düzeltmesi macOS 14.0+ ile koşulludur.
- **Windows:** C++ (WinRT UWP ve Win32 SAPI olmak üzere iki derleme dalı `#if defined(WINAPI_FAMILY) && (WINAPI_FAMILY == WINAPI_FAMILY_DESKTOP_APP)` ile ayrılır). Geliştirme ortamı macOS olduğundan Windows C++ değişiklikleri yerel olarak derlenemez; derleme uyumluluğu ve thread/lifetime güvenliği statik inceleme ile doğrulanmalıdır.
- **Web:** `dart:js_interop` ve `dart:js_interop_unsafe` kullanır; `dart:html` veya `dart:js` kullanılmaz.

---

## 4. Değerlendirilen Yaklaşımlar ve Seçilen Yol

1. **Yaklaşım A — Tüm Platformlarda Tam Kararlılık + Güvenli Yaşam Döngüsü *(Seçildi)*:** Mevcut Dart API'sini kırmadan Dart + Android + iOS + macOS + Windows + Web katmanlarındaki tüm kritik crash, kilitlenme, kaynak sızıntısı ve çoklu-örnek hatalarını tek bir kararlılık paketinde çözmek.
2. **Yaklaşım B — Sadece Yerel Doğrulanabilir Platformlar (Windows Hariç):** Windows C++ değişikliklerini ayrı bir faza bırakmak. Windows Win32 `stop()` kilidini ve UWP use-after-free riskini açık bıraktığı için tercih edilmedi.
3. **Yaklaşım C — Minimal Acil Müdahale:** Yalnızca native crash ve askıda kalan `Future` düzeltmeleri yapıp çoklu-örnek çakışmasını ve Web tutarsızlıklarını bırakmak. Çoklu `FlutterTts` kullanımında sessiz callback kaybı devam edeceği için tercih edilmedi.

---

## 5. Detaylı Tasarım (Bileşen Bazında)

### 5.1 Dart Katmanı (`lib/fiskindal_tts.dart`)

**Sorun:** `FlutterTts` sınıfı statik `_channel` üzerinde her kurucu çağrısında `_channel.setMethodCallHandler(platformCallHandler)` çağırıyor. İkinci bir `FlutterTts()` örneği oluşturulduğunda ilk örneğin tüm callback'leri sessizce devre dışı kalıyor. Ayrıca `print(...)` kullanımı mevcut ve `dispose()` metodu yok.

**Tasarım:**
- Statik bir zayıf referans listesi (`static final List<WeakReference<FlutterTts>> _instances = <WeakReference<FlutterTts>>[];`) ve tek seferlik kanal kurulumu (`static bool _isChannelHandlerRegistered = false;`) eklenir. *(Tasarım kararı: Güçlü `List<FlutterTts>` yerine `WeakReference<FlutterTts>` kullanılır; böylece `dispose()` çağırmayan mevcut uygulamalarda ekrandan çıkan `FlutterTts` örnekleri ve yakaladıkları `State`/`BuildContext` nesneleri bellek sızıntısına yol açmaz.)*
- Kanal dinleyicisi (`_handlePlatformCall(MethodCall call)`) gelen her platform çağrısında önce GC'ye uğramış (`ref.target == null`) girdileri temizler, ardından aktif örneklerin anlık bir kopyası üzerinden her birinin `platformCallHandler(call)` metodunu çağırır. Tüm aktif örnekler temizlendiyse kanal dinleyicisini kaldırır.
- Yeni opsiyonel `void dispose()` metodu eklenir:
  - Örneği `_instances` listesinden deterministik olarak çıkarır (GC beklenmez).
  - Örnek üzerindeki tüm handler referanslarını (`startHandler`, `completionHandler`, `pauseHandler`, `continueHandler`, `cancelHandler`, `progressHandler`, `errorHandler`) `null` yapar.
  - `_instances` içinde aktif örnek kalmadığında `_channel.setMethodCallHandler(null)` çağırıp `_isChannelHandlerRegistered = false` yapar.
- Mevcut `platformCallHandler(MethodCall call)` public olarak korunur (mevcut testler doğrudan çağırıyor). `speak.onProgress` içinde `call.arguments` güvenli tip kontrolünden (`is Map`) geçirilir; eksik/bozuk alanlarda crash yerine sessizce atlanır.
- `print(...)` çağrıları `debugPrint(...)` (`package:flutter/foundation.dart`) ile değiştirilir.

### 5.2 Android Katmanı (`android/src/main/kotlin/com/fiskindal/fiskindal_tts/FlutterTtsPlugin.kt`)

**Sorunlar ve Düzeltmeler:**
1. **Null ve sınır dışı indeks crash'leri:**
   - `onProgress(utteranceId, startAt, endAt)`: `utterances[utteranceId]` null ise veya `startAt < 0 || endAt < startAt || endAt > text.length` ise `substring` çağrılmadan güvenli şekilde çıkılır.
   - `onStart` (`SDK_INT < 26`): `utterances[utteranceId]?.length` güvenli kontrolü yapılır.
   - `pause`: `pauseText` üzerinde `lastProgress.coerceIn(0, currentPauseText.length)` kullanılarak `IndexOutOfBoundsException` engellenir.
   - `onMethodCall` içindeki `call.argument<String>("text")`, `call.argument<Boolean>("focus")`, `fileName`, `isFullPath`, `voice`, `languages` gibi tüm zorunlu argümanlarda `!!` kaldırılır; eksik/geçersiz argümanda `result.error("INVALID_ARGUMENTS", ..., null)` dönülür.
2. **Askıda kalan `Result` ve double-reply koruması:**
   - `speakResult` ve `synthResult` tamamlamaları için tekil yardımcı metodlar (`completeSpeakResult(value)` ve `completeSynthResult(value)`) kullanılır; tamamlandıktan hemen sonra referans `null` yapılır.
   - `synthesizeToFile` başarısız döndüğünde (`result != TextToSpeech.SUCCESS` veya `uri == null` / `parcelFileDescriptor == null`), `closeParcelFileDescriptor(true)` çağrılır, `synth = false` yapılır ve `awaitSynthCompletion` açık olsa dahi `result.success(0)` dönülür (Future askıda kalmaz).
   - `closeParcelFileDescriptor(isError)` içinde kapatma sonrası `this.parcelFileDescriptor = null` yapılır ve `IOException` yakalanır.
   - `onStop` çağrıldığında `awaitSpeakCompletion` açıksa bekleyen `speakResult` `0` ile tamamlanır (eğer `pause`/`stop` henüz tamamlamadıysa).
3. **Sonsuz yeniden deneme (retry) koruması:**
   - `speak()` başarısız olduğunda (`!b`), `pendingMethodCalls` içine sınırsız re-queue yapmak yerine tek bir yeniden başlatma denemesi (ör. `retried: Boolean` bayrağı ile max 1 retry) yapılır; ikinci denemede de başarısız olursa `result.success(0)` dönülür.
4. **Temiz `onDetachedFromEngine`:**
   - `tts?.stop()`, `tts?.shutdown()`, `tts = null`, `releaseAudioFocus()`, `closeParcelFileDescriptor(false)`, `synchronized(this) { pendingMethodCalls.clear() }`, `completeSpeakResult(0)`, `completeSynthResult(0)`, `engineResult = null`, `methodChannel?.setMethodCallHandler(null)`, `methodChannel = null`, `context = null`. Hiçbir satırda `!!` kullanılmaz.

### 5.3 iOS Katmanı (`ios/Classes/SwiftFlutterTtsPlugin.swift`)

**Sorunlar ve Düzeltmeler:**
1. **Force-cast (`as!`) eliminasyonu:**
   - `handle(_:result:)` içindeki tüm `as!` dönüşümleri `guard let ... as? ...` ile değiştirilir. Geçersiz argümanlarda `result(FlutterError(code: "INVALID_ARGUMENTS", message: "...", details: nil))` dönülür.
2. **Üst üste `speak` ve `Result` güvenliği:**
   - Yeni bir `speak` çağrısında `self.speakResult` zaten doluysa (önceki `awaitSpeakCompletion` henüz tamamlanmadıysa), önceki `speakResult(0)` ile kapatılıp yeni `result` atanır.
   - Aynı şekilde `stop()` çağrıldığında eğer bekleyen `speakResult` veya `synthResult` varsa (delegate `didCancel` tetiklenmese bile) güvenli şekilde tamamlanıp `nil` yapılır. (Delegate `didCancel` geldiğinde referans zaten `nil` olacağından double-reply olmaz.)
3. **`synthesizeToFile` asenkron tamamlama, eşzamanlılık koruması ve dosya kapanışı:**
   - `self.synthesizer.write(utterance)` bloğu asenkron çalışır. Mevcut kod `result(failed ? 0 : 1)` satırını closure dışından hemen çağırıyor ve `didFinish` bekliyordu (oysa `AVSpeechSynthesizer.write` her iOS sürümünde `didFinish` tetiklemeyebilir, bitiş sinyali `pcmBuffer.frameLength == 0` ile gelir).
   - **Karar:** Eşzamanlı `synthesizeToFile` çağrılarına karşı `isSynthesizing: Bool` koruması eklenir; hâlihazırda sentez sürüyorsa (Android ile aynı şekilde) aktif sentezi veya `speak()` akışını bozmadan hemen `result(0)` dönülür.
   - `synthesizeToFile` başlatıldığında `isSynthesizing = true` yapılır ve:
     - `synthResult` yalnızca bir kez tamamlanacak şekilde korunur (`completeSynthResult(_ value: Int)` içinde `isSynthesizing = false` yapılır).
     - Buffer yazımında hata olursa `output = nil`, `isSynthesizing = false`, `completeSynthResult(0)` çağrılır ve `"synth.onError"` gönderilir.
     - `pcmBuffer.frameLength == 0` geldiğinde dosya serbest bırakılır (`output = nil`), `isSynthesizing = false`, `completeSynthResult(1)` çağrılır ve `"synth.onComplete"` gönderilir.
     - `awaitSynthCompletion == false` ise başlangıç doğrulaması geçtikten sonra `result(1)` dönülür; dosya `frameLength == 0` olduğunda `output = nil`, `isSynthesizing = false` ile kapatılıp `"synth.onComplete"` bildirilir.
   - `print(pcmBuffer.format)` ve `print(error)` logları kaldırılır/temizlenir.
   - `setVoice` içindeki `voice["name"]!` (iOS < 9 dalı; deployment target zaten 12.0) güvenli hale getirilir.

### 5.4 macOS Katmanı (`macos/Classes/FlutterTtsPlugin.swift`)

**Sorunlar ve Düzeltmeler:**
- iOS katmanındaki düzeltmelerin birebir karşılığı uygulanır:
  1. Tüm `as!` force-cast'ler `guard let` + `FlutterError(code: "INVALID_ARGUMENTS", ...)` ile değiştirilir.
  2. `speakResult` / `synthResult` için `completeSpeakResult` / `completeSynthResult` (exactly-once) yardımcıları eklenir; üst üste `speak` veya `stop()` durumlarında bekleyen Future askıda kalmaz.
  3. `synthesizeToFile` içinde `isSynthesizing` eşzamanlılık koruması (sentez sürerken `result(0)` dönme — iOS/Android ile tutarlı), macOS 14.0+ için `AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: pcmBuffer.format.sampleRate, channels: 1, interleaved: false)` desteği (iOS 17+ düzeltmesinin macOS eşdeğeri) eklenir ve `frameLength == 0` / hata anında dosya kapatma (`output = nil`) + `completeSynthResult` + `"synth.onComplete"` / `"synth.onError"` bildirimi yapılır.
  4. Kullanılmayan `iosAudioCategoryKey` / `iosAudioCategoryOptionsKey` alanları ve ölü iOS < 9 dalı temizlenir.

### 5.5 Windows Katmanı (`windows/flutter_tts_plugin.cpp`)

**Sorunlar ve Düzeltmeler:**
1. **Win32 (SAPI) dalı:**
   - `stop()` çağrıldığında:
     - Aktif `completionWaitHandle` ve `resultWaitHandle` `UnregisterWaitEx(..., INVALID_HANDLE_VALUE)` veya `UnregisterWait` ile iptal edilip `NULL` yapılır (böylece durdurulmuş konuşma için sonradan `speak.onComplete` tetiklenmez).
     - Bekleyen `speakResult` varsa `speakResult->Success(0); speakResult.reset();` ile tamamlanır (askıda kalan Future çözülür).
   - `setResult` callback'i ham pointer (`speakResult.get()`) yerine `FlutterTtsPlugin*` üzerinden mutex korumalı bir tamamlama metodunu çağırır; böylece `stop()` ile `onCompletion` yarışında (race condition) use-after-free veya double-reply oluşmaz.
   - `speak()` / `onCompletion` içindeki `methodChannel` null kontrolü eklenir ve `~FlutterTtsPlugin()` içinde bekleyen `speakResult` temizlenir.
   - `getVoices` / `setVoice` / `getLanguages` / `setLanguage` içindeki `cpAttribKey->GetStringValue` çağrılarında `FAILED(hr) || psz == NULL` kontrolü ve `cpVoiceToken->Release()` sızıntı önlemi ( `CComPtr<ISpObjectToken>` kullanımı) sağlanır.
2. **UWP (WinRT) dalı:**
   - `MediaEnded` event token'ı üye değişken (`winrt::event_token mediaEndedToken_{};`) olarak saklanır; `stop()` içinde `mPlayer.Close()` öncesi ve `~FlutterTtsPlugin()` içinde `mPlayer.MediaEnded(mediaEndedToken_)` ile iptal edilir.
   - `asyncSpeak` içindeki `co_await` başarısız olursa (exception) yakalanır, `isSpeaking = false` yapılır, bekleyen `speakResult` `0` ile tamamlanır ve `speak.onError` bildirilir.
   - `HandleMethodCall` içinde `method_call.arguments()` null pointer kontrolü (`if (!method_call.arguments())`) eklenir.
3. **Not (Thread Dispatch):** Win32 `RegisterWaitForSingleObject` callback'i thread-pool thread'inde çalışır. Flutter Windows SDK'da `MethodChannel::InvokeMethod` platform thread'inden çağrılmalıdır; ancak mevcut `windows/flutter_tts_plugin.cpp` HWND veya task runner tutmamaktadır. Bu fazda Win32'de yarış durumunu (race/UAF/double-reply) mutex ile tamamen güvenli hale getirmek **kararımızdır**; gerekirse `PostMessage` ile UI thread dispatch mekanizması uygulanıcı (builder) tarafından Win32 registrar üzerinden değerlendirilebilir veya ayrı bir takip işi olarak bırakılabilir.

### 5.6 Web Katmanı (`lib/fiskindal_tts_web.dart`)

**Sorunlar ve Düzeltmeler:**
- `handleMethodCall` içindeki `'speak'` dalı:
  - Metin `null`/boş ise veya TTS zaten aktif konuşuyorsa (`isPlaying || isContinued`) — Android (`QUEUE_FLUSH`) ve Windows ile tutarlı olarak — aktif `_speechCompleter`'a dokunmadan doğrudan `return 0;` döner *(Tasarım kararı: Aktif konuşmayı kesmek yerine `0` ile reddeder).*
  - `isPaused` durumundayken gelen `text` mevcut `utterance.text` ile **aynıysa** `synth.resume()` çağrılır (mevcut `_speechCompleter` korunur veya `awaitSpeakCompletion` açıksa yeni completer beklenir); **farklıysa** bekleyen `_speechCompleter` (varsa) `0` ile tamamlanır, `synth.cancel()` çağrılır ve yeni metin okunur.
  - `isStopped` durumunda `awaitSpeakCompletion == true` ise yeni `_speechCompleter` oluşturulup `future` döndürülür; `false` ise `return 1;` döner.
- `_setVoice` başarılı olduğunda `utterance.lang = targetList.first.lang;` de güncellenir.
- `_isLanguageAvailable(String? language)`: null veya boş dil geldiğinde crash (`language!`) yerine `false` döner.
- `print(...)` yerine `debugPrint(...)` kullanılır.

---

## 6. Doğrulama ve Test Stratejisi

- **Dart Birim Testleri (`test/fiskindal_tts_test.dart`):**
  - Çoklu `FlutterTts` örneği: İki örnek aynı anda oluşturulduğunda ikisinin de `onStart`, `onProgress`, `onComplete`, `onError` olaylarını alması.
  - `dispose()`: Bir örnek `dispose()` edildikten sonra artık olay almaması, diğer aktif örneğin almaya devam etmesi; son örnek `dispose()` edildiğinde kanal handler'ının temizlenmesi.
  - Bozuk/eksik `speak.onProgress` argümanlarında çökmeden devam etmesi.
  - Mevcut tüm testlerin geçmesi.
- **Statik Analiz ve Derleme:**
  - `flutter analyze` (paket kökünde sıfır hata/uyarı).
  - `flutter test` (tüm testler yeşil).
  - Mevcut macOS ortamında `example` uygulaması için iOS/macOS Swift derleme veya pod lint kontrolü (mümkünse Android Gradle derlemesi).
  - Windows C++ değişiklikleri için detaylı kod ve statik mantık doğrulaması.

---

## 7. Uygulayıcıya (Builder) Bırakılan Kararlar

- Android ve Swift tarafındaki `completeSpeakResult` / `completeSynthResult` yardımcı fonksiyonlarının tam dahili isimlendirmesi ve kilit (synchronization) ayrıntıları.
- Swift tarafında `synthesizeToFile` için dosya yazım sırasında oluşan hatalarda `FlutterError` yerine `0` dönülmesi mi yoksa `synth.onError` + `0` birlikte dönülmesi mi (tasarım ikisini birlikte önerir: `synth.onError` bildir + `0` dön).
- Windows Win32 `RegisterWaitForSingleObject` callback'leri için platform thread dispatch'i (gizli mesaj penceresi / `PostMessage`) bu fazda eklenip eklenmeyeceği — en azından mutex korumalı tekil tamamlama ve `UnregisterWait` zorunludur.
