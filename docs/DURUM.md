# Durum

- [x] Araştırma ve playbook
- [x] Motor (Swift + Kotlin, ortak kurallar ve test kartları)
- [x] Android okuma, kart, vardiya
- [x] iPhone yayın uzantısı, yüzen pencere, canlı etkinlik
- [x] Flutter arayüzü (en, tr, es)
- [ ] Baştan sona denetim (25 Aralık 2026): üç bağımsız kod denetimi yapıldı, bulgular aşağıda

## Denetim bulguları

### Motor (iki dilde birden)
- [ ] M1 Tek bacaklı yolculuk "Kontrol et" olmalı, "İyi" değil
- [ ] M2 Kazanç rozetindeki tutar ücret sanılmamalı (metin yolunda yazı boyu yok)
- [ ] M3 Kabul tahmini: Directions, Navigate, Arrived, "swipe to accept", "buscando viajes" yanlış kabul üretiyor; Türkçe ipucu yok
- [ ] M4 Kabul sözcükleri ve para birimleri eksik (₹, kr, CHF, R, zł önekli; Akceptuj, Akzeptieren, Accetta…)
- [ ] M5 İstenmeyen kelime: İ/ı ve aksanlı harfler
- [ ] M6 "Kontrol et" kartında uçuk saatlik sayı gösterilmemeli
- [ ] M7 Aynı süre ve mesafede ücretin yanlış okunması ikinci teklif açmamalı
- [ ] M8 Başlangıcı ve bitişi aynı olan program 24 saat sayılmalı
- [ ] M9 Karar değişince yeniden söylenmeli
- [ ] M10 Çok duraklı uyarısı kartta ve seste görünmeli
- [ ] M11 Kayan harita çok sık okutmamalı

### Android
- [ ] A1 Yedek görüntü okuma doğru koşulda; küçültülmüş; başarısızsa yeniden
- [ ] A2 Yakalama hiç başlamayabilir (yarış); yatay ekran
- [ ] A3 Okuma yolu değişince eskisi kapanmalı; iki okuyucu birlikte çalışmamalı
- [ ] A4 Telefon kapanıp açılınca eski vardiya sürmemeli; unutulan vardiya
- [ ] A5 Yakalamada GreenFare'in kendi ekranı okunmamalı
- [ ] A6 Kart titremesi; "teklif boyunca" 60 sn'de bitiyor
- [ ] A7 Vardiya bitiş yarışları; ses odağı
- [ ] A8 "Bildirim de gönder" çalışmıyor; konum vardiya içinde açılıp kapanınca
- [ ] A9 Onay yedekten gelmemeli; onaysız okuma olmamalı; yakalama için ayrı açıklama

### iPhone
- [ ] I1 Uygulama uykudayken: durdu uyarısı, kaçan teklif bildirimi
- [ ] I2 Konum ve canlı etkinlik vardiya içinde açılıp kapanınca
- [ ] I3 Kendi ekranını okumamalı; vardiyasız yayın
- [ ] I4 Yüzen pencere geç kurulursa; karanlıkta beyaz; 4. sayı kesiliyor
- [ ] I5 Bellek: öldürülürse hafif okumaya geç; okuma hatasında yeniden dene
- [ ] I6 Canlı etkinlik eskimesi ve 8 saat sınırı
- [ ] I7 Yaklaşık konum, ses kısma, eski konum noktası, deneme karışması
- [ ] I8 Zamanı önemli bildirim yetkisi; görüntüler yedeğe girmesin; anahtarlık temizliği

### Ekranlar ve kayıtlar
- [ ] F1 Vardiya içinde ekran okumayı yeniden başlatma düğmesi
- [ ] F2 Deneme teklifi gerçek vardiyayı kapatabiliyor
- [ ] F3 Giderler: sigorta, taksit, yakıt, yıkama
- [ ] F4 Gün sınırını aşan vardiya bölünmeli; canlı vardiya grafikte
- [ ] F5 Araç ya da yakıt değişince geçmiş kâr değişmemeli
- [ ] F6 "1,500" 1,5 sayılıyor
- [ ] F7 Dönem ve "bugün" bayatlıyor; gece yarısı başlayan hafta
- [ ] F8 Para birimine göre başlangıç değerleri
- [ ] F9 Geçersiz girişte uyarı görünmüyor; karanlıkta okunmayan kart
- [ ] F10 Eski yedek yeni kaydı ezmemeli
- [ ] F11 Metinler: İspanyolca net/brüt, gizlilik cümleleri, yüzde yazımı, "other"
- [ ] F12 Etkin profil, kaçan işi elle ekleme, unutulan vardiya hatırlatması
