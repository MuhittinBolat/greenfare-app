import ActivityKit
import AVFoundation
import CoreLocation
import ReplayKit
import UIKit
import UserNotifications

/// Vardiyanın uygulama tarafı: uzantıdan gelen kararları gösterir, seslendirir, kaydeder; yolu ölçer; okuma durursa haber verir.
final class ShiftManager: NSObject, CLLocationManagerDelegate, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    static let shared = ShiftManager()
    private let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    private var configURL: URL { dir.appendingPathComponent("config.json") }
    private var inboxURL: URL { dir.appendingPathComponent("inbox.jsonl") }
    private var workURL: URL { dir.appendingPathComponent("inbox.work") }
    private var shiftURL: URL { dir.appendingPathComponent("shift.json") }
    private var shotsURL: URL { dir.appendingPathComponent("shots") }

    private(set) var config = Config([:])
    private(set) var shift: [String: Any]?
    var onChange: (() -> Void)?
    private(set) var lastOffer: Double = 0
    private let location = CLLocationManager()
    private var meter = MileMeter()
    private var savedAt = Date.distantPast
    private let voice = AVSpeechSynthesizer()
    private(set) var player: AVAudioPlayer?
    private var activity: Activity<ShiftAttributes>?
    private var timer: Timer?
    private var offers = 0
    private var readerSeen = false, readerLost = false, askAgain = false
    private var hideAt: Date?
    private var practiceRun = 0
    private var stoppedAt = Date.distantPast, movedAt = Date(), aliveAt = Date.distantPast, reminded = false
    private var locating = false
    var window: UIWindow? { UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first }

    func setUp() {
        location.delegate = self; voice.delegate = self
        if let d = try? Data(contentsOf: configURL), let c = Config(json: d) { config = c }
        if !UserDefaults.standard.bool(forKey: "installed") { SharedStore.wipe(); UserDefaults.standard.set(true, forKey: "installed") }
        else if let d = try? Data(contentsOf: configURL) { SharedStore.set("config", d) }   // Yedekten dönen telefonda anahtarlık boş gelir.
        if let d = try? Data(contentsOf: shiftURL) { shift = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] }
        Signal.observe(.message) { [weak self] in self?.drainMessages() }
        Signal.observe(.readerStarted) { [weak self] in self?.readerChanged(true) }
        Signal.observe(.readerFinished) { [weak self] in self?.readerChanged(false) }
        let app = NotificationCenter.default
        app.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.cameToFront() }
        app.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { _ in Signal.appFront.clear() }
        drainMessages()
        guard shift != nil else { return }
        // Kısa süre önce kapatılmışsa ya da yayın sürüyorsa kaldığı yerden sürer. Saatler geçtiyse vardiya son çalıştığı anda bitmiş sayılır.
        let last = (try? shiftURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date()
        if readerRunning || Date().timeIntervalSince(last) < 1800 { resume() } else { closeShift(last); endActivity() }
    }

    /// Öne gelince eksik kalan ne varsa tamamlanır: geç hazır olan pencere, sonradan verilen izin, süresi dolmuş canlı etkinlik.
    private func cameToFront() {
        Signal.appFront.beat()
        drainMessages()
        if shift == nil { startIfReading(); return }
        if !HudWindow.shared.ready { HudWindow.shared.start(in: window, notice: notice) }
        applyLocation(); startActivity()
        // iPhone kilitlenince ekran okumayı kendisi bitirir ve uygulamanın yeniden başlatmasına izin vermez; sürücüye yalnız "Yayını Başlat"a dokunmak kalsın.
        if askAgain, !readerRunning {
            askAgain = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { if self.shift != nil, !self.readerRunning { self.pickBroadcast() } }
        }
    }

    /// Apple'ın yayın penceresini açar. Düğme bulunamazsa false döner; o zaman Denetim Merkezi yolu anlatılır.
    @discardableResult
    func pickBroadcast() -> Bool {
        guard let w = window else { return false }
        let p = RPSystemBroadcastPickerView(frame: CGRect(x: -100, y: -100, width: 44, height: 44))
        p.preferredExtension = (Bundle.main.bundleIdentifier ?? "") + ".broadcast"
        p.showsMicrophoneButton = false
        w.addSubview(p)
        let b = p.subviews.compactMap { $0 as? UIButton }.first
        b?.sendActions(for: .touchUpInside)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { p.removeFromSuperview() }
        return b != nil
    }

    /// Yayın Denetim Merkezi'nden de açılabilir; vardiyasız okuma olmaz, vardiya da başlar.
    private func startIfReading() {
        if shift == nil, readerRunning, Date().timeIntervalSince(stoppedAt) > 10, Date().timeIntervalSince(practiceEnd) > 0 { start(); onChange?() }
    }

    private func s(_ k: String) -> String { config.strings[k] ?? "" }
    /// Yüzen pencerede yalnız sorun yazılır; okuma sürerken yeşil bir nokta durur.
    private var notice: String { readerLost ? s("stoppedVoice") : "" }

    func saveConfig(_ json: String) {
        let d = Data(json.utf8)
        guard let c = Config(json: d) else { return }
        config = c
        try? d.write(to: configURL, options: .atomic)
        SharedStore.set("config", d)
        Signal.post(.config)
        guard shift != nil else { return }
        HudWindow.shared.setNotice(notice)
        applyLocation()
        if (c.raw["liveActivity"] as? NSNumber)?.boolValue ?? true { startActivity() } else { endActivity() }
    }

    // MARK: Vardiya

    func start() {
        if shift == nil {
            shift = ["id": UUID().uuidString.lowercased(), "start": Int64(Date().timeIntervalSince1970 * 1000), "meters": 0.0]
            saveShift(); offers = 0
        }
        resume()
    }

    private func resume() {
        readerSeen = readerRunning; readerLost = false
        meter = MileMeter(meters: (shift?["meters"] as? NSNumber)?.doubleValue ?? 0)
        movedAt = Date(); reminded = false
        applyLocation()
        // Uygulama açılırken pencere henüz hazır olmayabilir.
        DispatchQueue.main.async { HudWindow.shared.start(in: self.window) }
        startActivity()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.tick() }
        tick()
    }

    /// Konum, vardiya içinde izin ya da ayar değişince de hemen açılır veya kapanır.
    private func applyLocation() {
        let want = shift != nil && (config.raw["mileage"] as? NSNumber)?.boolValue ?? true && [.authorizedWhenInUse, .authorizedAlways].contains(location.authorizationStatus)
        guard want != locating else { return }
        locating = want
        if want {
            location.desiredAccuracy = kCLLocationAccuracyBest   // Mesafe süzgeci konmaz: park halindeyken güncelleme kesilirse iOS uygulamayı uyutabilir.
            location.activityType = .automotiveNavigation
            location.pausesLocationUpdatesAutomatically = false
            location.allowsBackgroundLocationUpdates = true
            location.showsBackgroundLocationIndicator = true
            location.startUpdatingLocation()
        } else { location.stopUpdatingLocation() }
    }

    func stop(at end: Date = Date()) {
        timer?.invalidate(); timer = nil; stoppedAt = Date()
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["stopped"])
        Signal.appBeat.clear(); Signal.post(.stop)
        if locating { locating = false; location.stopUpdatingLocation() }
        voice.stopSpeaking(at: .immediate); player?.stop(); player = nil
        HudWindow.shared.stop()
        shift?["meters"] = meter.meters
        closeShift(end)
        endActivity()
        onChange?()
    }

    private func closeShift(_ end: Date) {
        if var x = shift {
            x["end"] = max(Int64(end.timeIntervalSince1970 * 1000), (x["start"] as? NSNumber)?.int64Value ?? 0); x["type"] = "shift"
            append(x)
        }
        shift = nil; try? FileManager.default.removeItem(at: shiftURL)
    }

    private func saveShift() {
        guard let shift, let d = try? JSONSerialization.data(withJSONObject: shift) else { return }
        try? d.write(to: shiftURL, options: .atomic)
    }

    var readerRunning: Bool { (Signal.readerBeat.age ?? 99) < 6 }

    private func tick() {
        Signal.appBeat.beat()
        if UIApplication.shared.applicationState == .active { Signal.appFront.beat() }
        drainMessages()
        if Date().timeIntervalSince(aliveAt) > 60 { aliveAt = Date(); saveShift() }
        if forgotten() { return }
        if readerRunning { readerChanged(true) } else if readerSeen { readerChanged(false) }
        if let h = hideAt, Date() > h { hideCard() }
    }

    /// Saatlerdir ne teklif ne hareket var: önce sorulur, sürerse vardiya son hareket anında kapatılır.
    private func forgotten() -> Bool {
        let last = max(movedAt, Date(timeIntervalSince1970: lastOffer / 1000)), idle = Date().timeIntervalSince(last)
        if idle > 6 * 3600 { stop(at: last); return true }
        if idle > 3 * 3600, !reminded {
            reminded = true
            let c = UNMutableNotificationContent()
            c.title = s("idleTitle"); c.body = s("idleBody"); c.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "idle", content: c, trigger: nil))
        }
        return false
    }

    /// Yayın durduysa sürücü bunu hemen öğrenmeli, akşam boş geçmişe bakınca değil.
    private func readerChanged(_ running: Bool) {
        guard shift != nil else { if running { startIfReading() }; return }
        if running {
            askAgain = false
            if readerLost || !readerSeen { readerLost = false; HudWindow.shared.setNotice(""); updateActivity(nil); onChange?() }
            readerSeen = true
        } else if !readerLost {
            readerLost = true; askAgain = true; readerSeen = false; hideAt = nil
            HudWindow.shared.show(nil)
            HudWindow.shared.setNotice(notice)
            let c = UNMutableNotificationContent()
            c.title = s("stoppedTitle"); c.body = s("stoppedBody"); c.sound = config.soundMode == "chime" ? nil : .default; c.interruptionLevel = .timeSensitive
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "stopped", content: c, trigger: nil))
            if config.soundMode == "voice" { speak(s("stoppedVoice")) } else if config.soundMode == "chime" { chime("stop") }
            updateActivity(nil); onChange?()
        }
    }

    // MARK: Kararlar

    private func drainMessages() { for m in SharedStore.takeMessages() { handle(m) } }

    func handle(_ message: [String: Any]) {
        var m = message
        let card = m.removeValue(forKey: "card") as? [String: Any]
        switch m["type"] as? String {
        case "offer", "update":
            append(m)
            let practice = m["source"] as? String == "practice", isNew = m["type"] as? String == "offer"
            // Kart açılırken eksik okunan teklifin kararı sonradan değişebilir; sürücü yalnız ilk sözü duymuş olmasın.
            let say = isNew || m["changed"] as? Bool == true
            if isNew, !practice { offers += 1; reminded = false; lastOffer = Date().timeIntervalSince1970 * 1000 }
            // Uygulama kapalıyken birikmiş eski teklifler gösterilmez, yalnız kaydedilir.
            let age = Date().timeIntervalSince1970 * 1000 - ((m["ts"] as? NSNumber)?.doubleValue ?? 0)
            if let card, age < 10_000, shift != nil || practice { showCard(card, alert: say); if say { speak(card["speech"] as? String ?? ""); chime(card["sound"] as? String ?? "") } }
        case "again": if let card, shift != nil { showCard(card, alert: false) }
        case "gone": hideCard()
        case "accepted": append(m)
        case "shot":
            guard let id = m["id"] as? String, let d = SharedStore.get("shot." + id) else { break }
            SharedStore.delete("shot." + id)
            saveShot(id, d)
        default: break
        }
        onChange?()
    }

    private func showCard(_ card: [String: Any], alert: Bool) {
        HudWindow.shared.show(card)
        let sec = (config.hud["seconds"] as? NSNumber)?.doubleValue ?? 0
        hideAt = Date().addingTimeInterval(sec > 0 ? sec : 60)
        updateActivity(card, alert: alert)
    }
    private func hideCard() { hideAt = nil; HudWindow.shared.show(nil); updateActivity(nil) }

    private func saveShot(_ id: String, _ d: Data) {
        let fm = FileManager.default
        try? fm.createDirectory(at: shotsURL, withIntermediateDirectories: true)
        let f = shotsURL.appendingPathComponent(id + ".jpg")
        guard (try? d.write(to: f)) != nil else { return }
        var folder = shotsURL, skip = URLResourceValues(); skip.isExcludedFromBackup = true
        try? folder.setResourceValues(skip)   // Teklif görüntüleri iCloud yedeğine girmez.
        let all = (try? fm.contentsOfDirectory(at: shotsURL, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        func date(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
        let limit = (config.raw["maxShots"] as? NSNumber)?.intValue ?? 200
        for old in all.sorted(by: { date($0) > date($1) }).dropFirst(limit) { try? fm.removeItem(at: old) }
        append(["type": "shot", "id": id, "path": f.lastPathComponent])
    }
    func deleteShots() { try? FileManager.default.removeItem(at: shotsURL) }

    // MARK: Canlı etkinlik

    private func state(_ card: [String: Any]?) -> ShiftAttributes.ContentState {
        let miles = config.miles
        let d = String(format: "%.1f %@", meter.meters / (miles ? 1609.344 : 1000), miles ? "mi" : "km")
        if let c = card {
            return .init(verdict: c["verdict"] as? String ?? "unsure", word: c["word"] as? String ?? "", values: c["values"] as? [String] ?? [],
                         reason: c["reason"] as? String ?? "", offers: offers, distance: d)
        }
        return .init(verdict: readerLost ? "stopped" : "idle", word: s(readerLost ? "stoppedTitle" : "watching"), values: [], reason: "", offers: offers, distance: d)
    }

    private func startActivity() {
        guard (config.raw["liveActivity"] as? NSNumber)?.boolValue ?? true, ActivityAuthorizationInfo().areActivitiesEnabled, let shift else { return }
        // Biten (sürücü sildi ya da 8 saat doldu) ve kapanmakta olan etkinlik kullanılmaz, yenisi açılır.
        if let a = activity, a.activityState == .active { return }
        if let old = Activity<ShiftAttributes>.activities.first(where: { $0.activityState == .active && $0.attributes.start == Date(timeIntervalSince1970: ((shift["start"] as? NSNumber)?.doubleValue ?? 0) / 1000) }) { activity = old; updateActivity(nil); return }
        let start = Date(timeIntervalSince1970: ((shift["start"] as? NSNumber)?.doubleValue ?? 0) / 1000)
        activity = try? Activity.request(attributes: ShiftAttributes(start: start, idle: s("watching")), content: .init(state: state(nil), staleDate: nil))
    }

    private func endActivity() {
        activity = nil
        for a in Activity<ShiftAttributes>.activities { Task { await a.end(nil, dismissalPolicy: .immediate) } }
    }

    private func updateActivity(_ card: [String: Any]?, alert: Bool = false) {
        guard let activity else { return }
        let st = state(card)
        // Uyarılı güncelleme Dynamic Island'ı büyütür. Sesi biz verdiğimiz için uyarının kendi sesi boş dosyadır; yoksa iki ses üst üste biner.
        let a = alert ? AlertConfiguration(title: "\(st.word)", body: "\(st.values.joined(separator: "  "))", sound: .named("silence.wav")) : nil
        Task { await activity.update(.init(state: st, staleDate: card == nil ? nil : Date().addingTimeInterval(90)), alertConfiguration: a) }
    }

    // MARK: Ses

    func speak(_ text: String) {
        guard !text.isEmpty else { return }
        voice.stopSpeaking(at: .immediate)
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: ["tr": "tr-TR", "es": "es-US"][config.raw["lang"] as? String ?? ""] ?? "en-US")
        u.rate = AVSpeechUtteranceDefaultSpeechRate * Float((config.voice["rate"] as? NSNumber)?.doubleValue ?? 1)
        Sound.duck { [voice] in voice.speak(u) }
    }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        if !s.isSpeaking { Sound.release(keep: shift != nil) }   // Müzik eski sesine döner.
    }

    /// Kısa karar sesi. Dosyalar iki telefonda ortaktır: engine/shared.
    func chime(_ name: String) {
        guard !name.isEmpty, let u = Bundle.main.url(forResource: name, withExtension: "wav"), let p = try? AVAudioPlayer(contentsOf: u) else { return }
        player?.stop(); player = p; p.delegate = self
        Sound.duck { p.play() }
    }
    func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully ok: Bool) {
        guard player === p else { return }   // Arada yeni teklif geldiyse müziği onun sesi bitince açarız.
        player = nil; Sound.release(keep: shift != nil)
    }

    // MARK: Yol

    func requestLocation() { location.requestWhenInUseAuthorization() }
    /// "Tam Konum" kapalıysa yol ölçülemez; izin verilmiş sayılmaz.
    var locationGranted: Bool { [.authorizedWhenInUse, .authorizedAlways].contains(location.authorizationStatus) && location.accuracyAuthorization == .fullAccuracy }
    var locationAsked: Bool { location.authorizationStatus != .notDetermined }

    func locationManager(_ m: CLLocationManager, didUpdateLocations list: [CLLocation]) {
        guard let start = (shift?["start"] as? NSNumber)?.doubleValue else { return }
        // Telefonun hatırladığı eski nokta vardiyadan önceyse yol sayılmaz.
        let before = meter.meters
        for l in list where l.timestamp.timeIntervalSince1970 * 1000 >= start { meter.feed(l.coordinate.latitude, l.coordinate.longitude, accuracy: l.horizontalAccuracy, ts: Int64(l.timestamp.timeIntervalSince1970 * 1000)) }
        if meter.meters > before { movedAt = Date(); reminded = false }
        if Date().timeIntervalSince(savedAt) > 5 { savedAt = Date(); shift?["meters"] = meter.meters; saveShift() }
    }
    func locationManager(_ m: CLLocationManager, didFailWithError e: Error) {}
    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) { applyLocation(); onChange?() }

    // MARK: Kayıt kutusu (Flutter kendi veritabanına alana kadar)

    private func append(_ o: [String: Any]) {
        guard var d = try? JSONSerialization.data(withJSONObject: o) else { return }
        d.append(0x0A)
        if let h = try? FileHandle(forWritingTo: inboxURL) { h.seekToEndOfFile(); h.write(d); try? h.close() } else { try? d.write(to: inboxURL) }
    }
    /// `ack` çağrılana kadar silinmez: uygulama tam alırken kapanırsa kayıt kaybolmaz.
    func drain() -> String {
        let fm = FileManager.default
        if let d = try? Data(contentsOf: inboxURL) {
            var w = (try? Data(contentsOf: workURL)) ?? Data()
            w.append(d)
            if (try? w.write(to: workURL, options: .atomic)) != nil { try? fm.removeItem(at: inboxURL) }
        }
        return (try? String(contentsOf: workURL, encoding: .utf8)) ?? ""
    }
    func ack() { try? FileManager.default.removeItem(at: workURL) }
    var shiftJSON: String? {
        guard var x = shift else { return nil }
        x["meters"] = meter.meters
        return (try? JSONSerialization.data(withJSONObject: x)).flatMap { String(data: $0, encoding: .utf8) }
    }

    // MARK: Deneme teklifi (gerçek yoldan geçer: ayrıştırma, karar, kart, ses; vardiya açmaz)

    private var practiceEnd = Date.distantPast

    func runPractice(_ lines: [String]) -> Bool {
        guard let url = Bundle.main.url(forResource: "patterns", withExtension: "json"), let p = try? Data(contentsOf: url),
              let pipeline = OfferPipeline(patterns: p, config: config) else { return false }
        practiceRun += 1
        let run = practiceRun, t = lines.map { TextLine($0) }
        practiceEnd = Date().addingTimeInterval(9)
        if shift == nil { HudWindow.shared.start(in: window) }
        for i in 0...17 {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.5) { [weak self] in
                guard let self, run == self.practiceRun else { return }   // Yeni deneme başladıysa eskisi susar.
                if i == 17 { if self.shift == nil { HudWindow.shared.stop() }; return }
                if let m = pipeline.feed(i < 12 ? t : [], source: "practice", package: "com.ubercab.driver") { self.handle(m) }
            }
        }
        return true
    }
}
