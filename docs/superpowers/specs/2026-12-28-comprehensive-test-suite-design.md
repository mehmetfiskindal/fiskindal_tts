# fiskindal_tts — Kapsamlı Test Paketi Tasarım Dokümanı

**Tarih:** 2026-12-28  
**Kapsam:** Example widget testleri + Gerçek platform entegrasyon testi + Native birim testleri (iOS/macOS XCTest & Android JUnit + `example/android` Gradle güncellemesi). CI workflow'ları kapsam dışıdır.

---

## 1. Amaç ve Hedefler

- **Example Widget Testleri (`example/test/widget_test.dart`):** Örnek uygulamanın metin girişi, `PLAY`/`PAUSE`/`STOP` butonları, slider etkileşimleri ve platform callback'lerine bağlı durum geçişlerini doğrulamak.
- **Gerçek Platform Entegrasyon Testi (`example/integration_test/tts_integration_test.dart`):** Mock olmadan gerçek `AVSpeechSynthesizer` (macOS/iOS) / `TextToSpeech` (Android) üzerinde temel API akışını, dosya sentezini (`synthesizeToFile`) ve native `INVALID_ARGUMENTS` hata yanıtını doğrulamak.
- **iOS & macOS Native Birim Testleri (`XCTest`):** CocoaPods `test_spec 'Tests'` üzerinden `SwiftFlutterTtsPlugin` ve macOS `FlutterTtsPlugin` için `INVALID_ARGUMENTS`, `stop()` tekil tamamlama ve `isSynthesizing` eşzamanlılık testleri.
- **Android Native Birim Testleri (`JUnit` + `example/android` Gradle güncellemesi):** `example/android` Gradle/AGP sürümünü Flutter 3.47+ ile uyumlu hale getirip `android/src/test/kotlin/com/fiskindal/fiskindal_tts/FlutterTtsPluginTest.kt` testlerini yerel olarak çalıştırılabilir yapmak.

## 2. Hedef Dışı Olanlar
- GitHub Actions / CI workflow eklenmesi.
- Windows C++ native birim testi (yerel macOS ortamında derlenemez).
- Public Dart API değişikliği.

## 3. Değerlendirilen Yaklaşımlar ve Seçilen Yol
- **Seçilen Yol:** Üç katmanı (Example Widget + Gerçek Entegrasyon + Native XCTest/JUnit) `example/android` Gradle güncellemesiyle birlikte bu makinede yerel olarak çalıştırılıp doğrulanabilir biçimde kurmak.
- **Reddedilen Alternatifler:** Yalnızca Dart mock testleriyle yetinmek (native crash/concurrency regresyonlarını kaçırır); `example/android` Gradle'ını güncellemeden Android JUnit yazmak (yerel doğrulama olmadan kırık test riski doğurur).

## 4. Uygulayıcıya Bırakılanlar
- CocoaPods `test_spec` veya Xcode test şeması çalıştırma detayları.
- Android JUnit testlerinde `TextToSpeech` / `MethodChannel.Result` mocklama kütüphanesi seçimi (`mockito-core` / `junit:4.13.2`).
