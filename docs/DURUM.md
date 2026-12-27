# Durum

- [x] Araştırma ve playbook
- [x] Motor (Swift + Kotlin, ortak kurallar ve test kartları)
- [x] Android okuma, kart, vardiya
- [x] iPhone yayın uzantısı, yüzen pencere, canlı etkinlik
- [x] Flutter arayüzü (en, tr, es)
- [x] Baştan sona denetim (25 Aralık 2026): üç bağımsız kod denetimi yapıldı, bulguların hepsi düzeltildi; Android emülatöründe ve iPhone simülatöründe baştan sona gezildi
- [x] İlk sürüm yalnız iPhone (iPad kapalı: sonradan eklenebilir, yayımlandıktan sonra kaldırılamaz)

## Denetim bulguları

### Motor (iki dilde birden)
- [x] M1 Tek bacaklı yolculuk "Kontrol et" olmalı, "İyi" değil
- [x] M2 Kazanç rozetindeki tutar ücret sanılmamalı (metin yolunda yazı boyu yok)
- [x] M3 Kabul tahmini: Directions, Navigate, Arrived, "swipe to accept", "buscando viajes" yanlış kabul üretiyor; Türkçe ipucu yok
- [x] M4 Kabul sözcükleri ve para birimleri eksik (₹, kr, CHF, R, zł önekli; Akceptuj, Akzeptieren, Accetta…)
- [x] M5 İstenmeyen kelime: İ/ı ve aksanlı harfler
- [x] M6 "Kontrol et" kartında uçuk saatlik sayı gösterilmemeli
- [x] M7 Aynı süre ve mesafede ücretin yanlış okunması ikinci teklif açmamalı
- [x] M8 Başlangıcı ve bitişi aynı olan program 24 saat sayılmalı
- [x] M9 Karar değişince yeniden söylenmeli
- [x] M10 Çok duraklı uyarısı kartta ve seste görünmeli
- [x] M11 Kayan harita çok sık okutmamalı

### Android
- [x] A1 Yedek görüntü okuma doğru koşulda; küçültülmüş; başarısızsa yeniden
- [x] A2 Yakalama hiç başlamayabilir (yarış); yatay ekran
- [x] A3 Okuma yolu değişince eskisi kapanmalı; iki okuyucu birlikte çalışmamalı
- [x] A4 Telefon kapanıp açılınca eski vardiya sürmemeli; unutulan vardiya
- [x] A5 Yakalamada GreenFare'in kendi ekranı okunmamalı
- [x] A6 Kart titremesi; "teklif boyunca" 60 sn'de bitiyor
- [x] A7 Vardiya bitiş yarışları; ses odağı
- [x] A8 "Bildirim de gönder" çalışmıyor; konum vardiya içinde açılıp kapanınca
- [x] A9 Onay yedekten gelmemeli; onaysız okuma olmamalı; yakalama için ayrı açıklama

### iPhone
- [x] I1 Uygulama uykudayken: durdu uyarısı, kaçan teklif bildirimi
- [x] I2 Konum ve canlı etkinlik vardiya içinde açılıp kapanınca
- [x] I3 Kendi ekranını okumamalı; vardiyasız yayın
- [x] I4 Yüzen pencere geç kurulursa; karanlıkta beyaz; 4. sayı kesiliyor
- [x] I5 Bellek: öldürülürse hafif okumaya geç; okuma hatasında yeniden dene
- [x] I6 Canlı etkinlik eskimesi ve 8 saat sınırı
- [x] I7 Yaklaşık konum, ses kısma, eski konum noktası, deneme karışması
- [x] I8 Zamanı önemli bildirim yetkisi; görüntüler yedeğe girmesin; anahtarlık temizliği

### Ekranlar ve kayıtlar
- [x] F1 Vardiya içinde ekran okumayı yeniden başlatma düğmesi
- [x] F2 Deneme teklifi gerçek vardiyayı kapatabiliyor
- [x] F3 Giderler: sigorta, taksit, yakıt, yıkama
- [x] F4 Gün sınırını aşan vardiya bölünmeli; canlı vardiya grafikte
- [x] F5 Araç ya da yakıt değişince geçmiş kâr değişmemeli
- [x] F6 "1,500" 1,5 sayılıyor
- [x] F7 Dönem ve "bugün" bayatlıyor; gece yarısı başlayan hafta
- [x] F8 Para birimine göre başlangıç değerleri
- [x] F9 Geçersiz girişte uyarı görünmüyor; karanlıkta okunmayan kart
- [x] F10 Eski yedek yeni kaydı ezmemeli
- [x] F11 Metinler: İspanyolca net/brüt, gizlilik cümleleri, yüzde yazımı, "other"
- [x] F12 Etkin profil, kaçan işi elle ekleme, unutulan vardiya hatırlatması

## Yalnız gerçek telefonda denenebilecekler

- [ ] iPhone: ekran yayını, yüzen pencere, Dynamic Island, müzik kısma, uzantının bellek sınırı
- [ ] iPhone: uygulama arkadayken uyuyup uyumadığı ve teklifin bildirimle gelişi
- [ ] Gerçek Uber, Lyft, DoorDash teklif kartları (denemelerde yayımlanmış kart metinleri ve taklit uygulama kullanıldı)
- [ ] Bir tam vardiyada pil ve ısınma
- [ ] Samsung ve Xiaomi'nin arka plan kısıtları; Android 11–14

## App Store yayını (27 Aralık 2026'da hazırlandı, sayfalar yayında, ilk yapı Apple’a yüklendi, incelemeye gönderilmedi)

- [x] Mağaza metinleri ve inceleme notu: `tool/store/listing.json` (ad, alt başlık, açıklama, anahtar sözcükler, ABD, ücretsiz)
- [x] Yedi görsel, 1320 × 2868: `tool/store/apple/en-US` — yeniden üretmek için `TZ=Asia/Tokyo flutter test tool/store/shots_test.dart`, sonra `swift tool/store/flatten.swift tool/store/apple/en-US/*.png`
- [x] Yardım, gizlilik ve örnek teklif sayfaları: `site/` (gizlilik sayfası `docs/PRIVACY.md`'den `tool/store/privacy_page.py` ile üretilir)
- [x] Uygulama içinde gizlilik ve yardım bağlantıları (`siteUrl`), iki pakette de Apple gizlilik beyan dosyası
- [x] Sayfalar yayında: <https://muhittinbolat.github.io/greenfare/> (`site/` klasörünün kopyası)
- [x] Paket kimliklerinin kaydı (`com.onaysoft.greenfare`, `.broadcast`, `.widget`)
- [x] App Store Connect'te uygulama kaydı (sahibi açtı)
- [x] Mağaza paketi derleniyor ve imzalanıyor: `tool/store/release-ios.sh`
- [x] TestFlight yüklemesi: 1.0.0, yapı 2612270502 (27 Aralık 2026), iç test grubu "GreenFare Test"
- [ ] Birkaç gün TestFlight denemesi, sonra incelemeye gönderme

## Yayından önce sahibin yapacakları

- [ ] Play Console'da uygulama kaydı; erişilebilirlik beyanı ve videosu, ön plan hizmeti beyanları (konum, ekran yakalama)
- [ ] "GreenFare" adı için marka taraması
- [ ] Play yükleme anahtarı (`android/key.properties`): henüz yok, şimdiki Android derlemesi deneme anahtarıyla imzalı
