import ActivityKit
import AVFoundation
import CoreLocation
import UIKit
import UserNotifications

/// Vardiyanın uygulama tarafı: uzantıdan gelen kararları gösterir, seslendirir, kaydeder; yolu ölçer; okuma durursa haber verir.
final class ShiftManager: NSObject, CLLocationManagerDelegate, AVSpeechSynthesizerDelegate {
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
    private var activity: Activity<ShiftAttributes>?
    private var timer: Timer?
    private var offers = 0
    private var readerSeen = false, readerLost = false
    private var hideAt: Date?
    private var practice: OfferPipeline?
    var window: UIWindow? { UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first }

    func setUp() {
        location.delegate = self; voice.delegate = self
        if let d = try? Data(contentsOf: configURL), let c = Config(json: d) { config = c }
        if let d = try? Data(contentsOf: shiftURL) { shift = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] }
        Signal.observe(.message) { [weak self] in self?.drainMessages() }
        Signal.observe(.readerStarted) { [weak self] in self?.readerChanged(true) }
        Signal.observe(.readerFinished) { [weak self] in self?.readerChanged(false) }
        drainMessages()
        if shift != nil { resume() }   // Uygulama vardiya ortasında kapatılmış: kaldığı yerden sürer.
    }

    private func s(_ k: String) -> String { config.strings[k] ?? "" }

    func saveConfig(_ json: String) {
        let d = Data(json.utf8)
        guard let c = Config(json: d) else { return }
        config = c
        try? d.write(to: configURL, options: .atomic)
        SharedStore.set("config", d)
        Signal.post(.config)
        if shift != nil { HudWindow.shared.setIdle(s("watching")) }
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
        if (config.raw["mileage"] as? NSNumber)?.boolValue ?? true, [.authorizedWhenInUse, .authorizedAlways].contains(location.authorizationStatus) {
            location.desiredAccuracy = kCLLocationAccuracyBest
            location.distanceFilter = 8
            location.activityType = .automotiveNavigation
            location.pausesLocationUpdatesAutomatically = false
            location.allowsBackgroundLocationUpdates = true
            location.showsBackgroundLocationIndicator = true
            location.startUpdatingLocation()
        }
        // Uygulama açılırken pencere henüz hazır olmayabilir.
        DispatchQueue.main.async { HudWindow.shared.start(in: self.window, idle: self.s("watching")) }
        startActivity()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.tick() }
        tick()
    }

    func stop() {
        timer?.invalidate(); timer = nil
        Signal.appBeat.clear(); Signal.post(.stop)
        location.stopUpdatingLocation()
        HudWindow.shared.stop()
        voice.stopSpeaking(at: .immediate)
        if var x = shift {
            x["meters"] = meter.meters; x["end"] = Int64(Date().timeIntervalSince1970 * 1000); x["type"] = "shift"
            append(x)
        }
        shift = nil; try? FileManager.default.removeItem(at: shiftURL)
        for a in Activity<ShiftAttributes>.activities { Task { await a.end(nil, dismissalPolicy: .immediate) } }
        activity = nil
        onChange?()
    }

    private func saveShift() {
        guard let shift, let d = try? JSONSerialization.data(withJSONObject: shift) else { return }
        try? d.write(to: shiftURL, options: .atomic)
    }

    var readerRunning: Bool { (Signal.readerBeat.age ?? 99) < 6 }

    private func tick() {
        Signal.appBeat.beat()
        drainMessages()
        if readerRunning { readerChanged(true) } else if readerSeen { readerChanged(false) }
        if let h = hideAt, Date() > h { hideCard() }
    }

    /// Yayın durduysa sürücü bunu hemen öğrenmeli, akşam boş geçmişe bakınca değil.
    private func readerChanged(_ running: Bool) {
        guard shift != nil else { return }
        if running {
            if readerLost || !readerSeen { readerLost = false; HudWindow.shared.setIdle(s("watching")); updateActivity(nil); onChange?() }
            readerSeen = true
        } else if !readerLost {
            readerLost = true; readerSeen = false
            HudWindow.shared.setIdle(s("stoppedTitle"))
            let c = UNMutableNotificationContent()
            c.title = s("stoppedTitle"); c.body = s("stoppedBody"); c.sound = .default; c.interruptionLevel = .timeSensitive
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "stopped", content: c, trigger: nil))
            speak(s("stoppedVoice")); updateActivity(nil); onChange?()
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
            let isNew = m["type"] as? String == "offer"
            if isNew { offers += 1; lastOffer = Date().timeIntervalSince1970 * 1000 }
            // Uygulama kapalıyken birikmiş eski teklifler gösterilmez, yalnız kaydedilir.
            let age = Date().timeIntervalSince1970 * 1000 - ((m["ts"] as? NSNumber)?.doubleValue ?? 0)
            if let card, age < 10_000, shift != nil { showCard(card, alert: isNew); if isNew { speak(card["speech"] as? String ?? "") } }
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
        if let old = Activity<ShiftAttributes>.activities.first { activity = old; updateActivity(nil); return }
        let start = Date(timeIntervalSince1970: ((shift["start"] as? NSNumber)?.doubleValue ?? 0) / 1000)
        activity = try? Activity.request(attributes: ShiftAttributes(start: start), content: .init(state: state(nil), staleDate: nil))
    }

    private func updateActivity(_ card: [String: Any]?, alert: Bool = false) {
        guard let activity else { return }
        let st = state(card)
        // Uyarılı güncelleme Dynamic Island'ı büyütür; sesi biz söylediğimiz için uyarı yalnız yeni teklifte verilir.
        let a = alert ? AlertConfiguration(title: "\(st.word)", body: "\(st.values.joined(separator: "  "))", sound: .default) : nil
        Task { await activity.update(.init(state: st, staleDate: nil), alertConfiguration: a) }
    }

    // MARK: Ses

    func speak(_ text: String) {
        guard !text.isEmpty, (config.voice["enabled"] as? NSNumber)?.boolValue ?? true else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.duckOthers])
        try? session.setActive(true)
        voice.stopSpeaking(at: .immediate)
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: ["tr": "tr-TR", "es": "es-US"][config.raw["lang"] as? String ?? ""] ?? "en-US")
        u.rate = AVSpeechUtteranceDefaultSpeechRate * Float((config.voice["rate"] as? NSNumber)?.doubleValue ?? 1)
        voice.speak(u)
    }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        guard !s.isSpeaking else { return }
        let session = AVAudioSession.sharedInstance()
        if shift != nil { try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers]) }   // Müzik eski sesine döner.
        else { try? session.setActive(false, options: .notifyOthersOnDeactivation) }
    }

    // MARK: Yol

    func requestLocation() { location.requestWhenInUseAuthorization() }
    var locationGranted: Bool { [.authorizedWhenInUse, .authorizedAlways].contains(location.authorizationStatus) }

    func locationManager(_ m: CLLocationManager, didUpdateLocations list: [CLLocation]) {
        guard shift != nil else { return }
        for l in list { meter.feed(l.coordinate.latitude, l.coordinate.longitude, accuracy: l.horizontalAccuracy, ts: Int64(l.timestamp.timeIntervalSince1970 * 1000)) }
        if Date().timeIntervalSince(savedAt) > 5 { savedAt = Date(); shift?["meters"] = meter.meters; saveShift() }
    }
    func locationManager(_ m: CLLocationManager, didFailWithError e: Error) {}
    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) { onChange?() }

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

    // MARK: Deneme teklifi (gerçek yoldan geçer: ayrıştırma, karar, kart, ses)

    func runPractice(_ lines: [String]) -> Bool {
        guard shift != nil, let url = Bundle.main.url(forResource: "patterns", withExtension: "json"), let p = try? Data(contentsOf: url) else { return false }
        practice = OfferPipeline(patterns: p, config: config)
        let t = lines.map { TextLine($0) }
        for i in 0...16 {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.5) { [weak self] in
                if let m = self?.practice?.feed(i < 12 ? t : [], source: "practice", package: "com.ubercab.driver") { self?.handle(m) }
            }
        }
        return true
    }
}
