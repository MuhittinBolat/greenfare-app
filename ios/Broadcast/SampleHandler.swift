import ReplayKit
import UserNotifications
import VideoToolbox
import Vision
import UIKit

/// Ekran yayınını okuyan uzantı. Kareler yalnız bellekte işlenir; kaydedilmez, gönderilmez.
/// Bellek sınırı ~50 MB olduğundan kareler sırayla işlenir ve ekran değişmedikçe metin tanıma çalışmaz.
class SampleHandler: RPBroadcastSampleHandler {
    private let queue = DispatchQueue(label: "reader")
    private var pipeline: OfferPipeline?
    private var gate = FrameGate()
    private var lastLines: [TextLine] = []
    private var lastAt = 0.0
    private var pending: (CVPixelBuffer, CGImagePropertyOrientation)?
    private var timer: DispatchSourceTimer?
    private var wantShot: String?
    private var failures = 0
    private var light = false
    private var alarmAt = 0.0
    private var stopping = false

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        guard let url = Bundle.main.url(forResource: "patterns", withExtension: "json"), let p = try? Data(contentsOf: url) else { return }
        let config = SharedStore.get("config").flatMap(Config.init(json:)) ?? Config([:])
        pipeline = OfferPipeline(patterns: p, config: config)
        // Önceki yayın düzgün kapanmadıysa sistem uzantıyı bellekten atmış olabilir; ikinci kez olursa hafif tanımayla çalışılır.
        let d = UserDefaults.standard
        if d.bool(forKey: "open") { d.set(d.integer(forKey: "kills") + 1, forKey: "kills") }
        d.set(true, forKey: "open")
        light = d.integer(forKey: "kills") >= 2
        Signal.observe(.config) { [weak self] in
            self?.queue.async { if let c = SharedStore.get("config").flatMap(Config.init(json:)) { self?.pipeline?.config = c } }
        }
        Signal.observe(.stop) { [weak self] in
            self?.stopping = true
            let text = self?.pipeline?.config.strings["broadcastEnded"] ?? "Shift ended"
            self?.finishBroadcastWithError(NSError(domain: "greenfare", code: 0, userInfo: [NSLocalizedDescriptionKey: text]))
        }
        Signal.readerBeat.beat(); Signal.post(.readerStarted)
        // Ekran hiç değişmezse kare gelmeyebilir; son metin yinelenir ki açık teklif "kapandı" sayılmasın.
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 0.35, repeating: 0.35)
        t.setEventHandler { [weak self] in
            Signal.readerBeat.beat()
            guard let self else { return }
            self.armAlarm()
            if self.pending != nil { self.process() }
            else if self.pipeline?.watching == true, CACurrentMediaTime() - self.lastAt > 0.45 { self.handle(self.lastLines) }
        }
        t.resume(); timer = t
    }

    override func broadcastPaused() { queue.async { self.disarm() } }

    override func broadcastFinished() {
        timer?.cancel()
        UserDefaults.standard.set(false, forKey: "open")
        // Vardiyayı sürücü bitirdiyse uyarı gerekmez; yayın kendiliğinden kapandıysa uygulama uyuyor olsa da haber verilir.
        if stopping { disarm() } else { alarm(after: 0) }
        Signal.readerBeat.clear(); Signal.post(.readerFinished)
    }

    // Okuma durursa sürücü akşam boş geçmişe bakınca değil, hemen öğrenmeli. Uygulama uykuda, uzantı da bellekten atılmış olabilir;
    // bu yüzden 25 saniye sonrasına kurulu bir bildirim hep hazır durur ve okuma sürdükçe ertelenir.

    private func armAlarm() {
        guard !stopping, CACurrentMediaTime() - alarmAt > 8 else { return }
        alarmAt = CACurrentMediaTime()
        alarm(after: 25)
    }
    private func disarm() { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["stopped"]) }
    private func alarm(after s: TimeInterval) {
        guard let t = pipeline?.config.strings, let title = t["stoppedTitle"] else { return }
        let c = UNMutableNotificationContent()
        c.title = title; c.body = t["stoppedBody"] ?? ""; c.sound = .default; c.interruptionLevel = .timeSensitive
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "stopped", content: c, trigger: s > 0 ? UNTimeIntervalNotificationTrigger(timeInterval: s, repeats: false) : nil))
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with type: RPSampleBufferType) {
        guard type == .video, let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        var orientation = CGImagePropertyOrientation.up
        if let n = CMGetAttachment(sampleBuffer, key: RPVideoSampleOrientationKey as CFString, attachmentModeOut: nil) as? NSNumber,
           let o = CGImagePropertyOrientation(rawValue: n.uint32Value) { orientation = o }
        // Yalnız en son kare tutulur: ekran bir anda değişip durursa başka kare gelmez, atlanan kare teklifin kendisi olabilir.
        // İşlem bitene kadar bu çağrı döner; kareler birikip belleği doldurmaz.
        queue.sync { self.pending = (pixels, orientation); self.process() }
    }

    private func process() {
        guard let (pixels, orientation) = pending, CACurrentMediaTime() - lastAt >= 0.3 else { return }
        lastAt = CACurrentMediaTime()
        autoreleasepool { if read(pixels, orientation) { pending = nil } }
    }

    /// Kare ile iş bittiyse true; ekran henüz sırası gelmemiş bir değişiklik gösteriyorsa false.
    private func read(_ pixels: CVPixelBuffer, _ orientation: CGImagePropertyOrientation) -> Bool {
        // GreenFare'in kendi ekranı öndeyken geçmişteki teklifler yeniden okunmasın.
        if (Signal.appFront.age ?? 99) < 5 { lastLines = []; gate = FrameGate(); handle([]); return true }
        switch gate.decide(pixels, now: CACurrentMediaTime(), watching: pipeline?.watching ?? false) {
        case .same: handle(lastLines); return true
        case .later: handle(lastLines); return false
        case .read: break
        }
        // Bellek daraldıysa daha hafif tanımaya geçilir; uzantının sistemce kapatılmasından iyidir.
        let tight = light || failures > 0 || os_proc_available_memory() < 14_000_000
        guard let lines = TextReader.read(VNImageRequestHandler(cvPixelBuffer: pixels, orientation: orientation), fast: tight) else {
            // Tanıma hata verdi: kare okunmuş sayılmaz, hafif tanımayla yeniden denenir.
            failures += 1; gate = FrameGate()
            return failures % 4 == 0
        }
        failures = 0
        lastLines = lines
        handle(lastLines)
        if let id = wantShot { wantShot = nil; if !tight { saveShot(id, pixels) } }
        return true
    }

    private func handle(_ lines: [TextLine]) {
        guard let p = pipeline, let m = p.feed(lines, source: "cast") else { return }
        let account = SharedStore.post(m)
        let isNew = m["type"] as? String == "offer"
        guard let card = m["card"] as? [String: Any], isNew || m["changed"] as? Bool == true else { return }
        if isNew, (p.config.raw["screenshots"] as? NSNumber)?.boolValue ?? false { wantShot = m["id"] as? String }
        // Uygulama uykudaysa yüzen pencere ve ses çalışmaz; karar bildirimle gelir.
        let asleep = (Signal.appBeat.age ?? 99) > 6
        if asleep || (p.config.hud["notify"] as? NSNumber)?.boolValue ?? false { notify(card, sound: asleep); return }
        // Uygulama yeni uyumuş olabilir: bir saniye sonra mesaj hâlâ alınmadıysa karar yine bildirimle verilir.
        queue.asyncAfter(deadline: .now() + 1) { [weak self] in if let account, SharedStore.exists(account) { self?.notify(card, sound: true) } }
    }

    private func notify(_ card: [String: Any], sound: Bool) {
        let c = UNMutableNotificationContent()
        c.title = [card["word"] as? String, card["reason"] as? String].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        c.body = (card["values"] as? [String] ?? []).joined(separator: "   ")
        // Uygulama uyuyorsa sesi bildirim verir: kısa sesler uygulamanın içindeki dosyalardır, bulunamazsa iPhone kendi sesini çalar.
        let chime = card["sound"] as? String ?? "", speech = card["speech"] as? String ?? ""
        c.sound = !sound ? nil : !chime.isEmpty ? UNNotificationSound(named: .init(chime + ".wav")) : speech.isEmpty ? nil : .default
        c.interruptionLevel = .timeSensitive
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "offer", content: c, trigger: nil))
    }

    private func saveShot(_ id: String, _ pixels: CVPixelBuffer) {
        var cg: CGImage?
        VTCreateCGImageFromCVPixelBuffer(pixels, options: nil, imageOut: &cg)
        guard let cg else { return }
        let size = CGSize(width: 480, height: 480 * CGFloat(cg.height) / CGFloat(cg.width))
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        let jpg = UIGraphicsImageRenderer(size: size, format: f).jpegData(withCompressionQuality: 0.6) { _ in UIImage(cgImage: cg).draw(in: CGRect(origin: .zero, size: size)) }
        SharedStore.set("shot." + id, jpg)
        SharedStore.post(["type": "shot", "id": id])
    }
}
