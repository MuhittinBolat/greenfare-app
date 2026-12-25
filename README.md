# GreenFare

Sürücüye gelen teklifin araba masrafı düşülünce değip değmediğini bir saniyede söyler: yeşil, sarı ya da kırmızı.
Hesap ve sunucu yoktur, hiçbir şey telefondan çıkmaz. Yalnız okur; sürücü yerine kabul ya da ret yapmaz.

- Araştırma, özellik listesi ve kararlar: [docs/PLAYBOOK.md](docs/PLAYBOOK.md)
- Neyin bittiği, neyin gerçek telefonda deneneceği: [docs/DURUM.md](docs/DURUM.md)

## Yapı

| Yer | Ne |
|---|---|
| `lib/` | Ekranlar, kayıtlar, raporlar (Flutter) |
| `engine/shared/patterns.json` | Teklif metnini tanıyan kurallar; iki platform da bunu okur |
| `engine/fixtures/` | İki motorun da aynı sonucu vermesi gereken örnek kartlar |
| `android/.../engine`, `ios/OfferCore` | Aynı motorun Kotlin ve Swift hâli |
| `android/.../greenfare` | Erişilebilirlik ve ekran yakalama okuyucusu, kart, ses, yol ölçümü |
| `ios/Broadcast` | Ekran yayınını okuyan uzantı |
| `ios/Runner` | Yüzen pencere, vardiya, ses, yol ölçümü |
| `ios/OfferWidget` | Kilit ekranı ve Dynamic Island |

## Testler

```sh
flutter test                                              # ekranlar, kayıtlar, raporlar
(cd engine/swift && swift test)                           # Swift motoru
(cd android && ./gradlew :app:testDebugUnitTest)          # Kotlin motoru
(cd ios && xcodebuild test -project Runner.xcodeproj -scheme Runner -destination 'platform=iOS Simulator,name=<cihaz>')
```

## Sık yapılacak işler

- **Yeni bir sürücü uygulaması eklemek:** `patterns.json` içindeki `packages` ile `android/app/src/main/res/xml/offer_reader.xml` birlikte değişir (PackageListTest denetler), `lib/data/models.dart` içindeki `platformNames` listesine ad eklenir.
- **Bir uygulama teklif kartını değiştirdiyse:** yeni metin `engine/fixtures/cards.json` içine eklenir, `patterns.json` düzeltilir, iki motorun testi de çalıştırılır.
- **IRS yeni oran açıklayınca:** `lib/logic/stats.dart` içindeki `irsRates` listesine bir satır eklenir.
- **Android mağaza imzası:** `android/key.properties` (depoya girmez): `storeFile`, `storePassword`, `keyAlias`, `keyPassword`.
