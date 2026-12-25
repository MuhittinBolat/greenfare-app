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

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        guard let url = Bundle.main.url(forResource: "patterns", withExtension: "json"), let p = try? Data(contentsOf: url) else { return }
        let config = SharedStore.get("config").flatMap(Config.init(json:)) ?? Config([:])
        pipeline = OfferPipeline(patterns: p, config: config)
        Signal.observe(.config) { [weak self] in
            self?.queue.async { if let c = SharedStore.get("config").flatMap(Config.init(json:)) { self?.pipeline?.config = c } }
        }
        Signal.observe(.stop) { [weak self] in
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
            if self.pending != nil { self.process() }
            else if self.pipeline?.watching == true, CACurrentMediaTime() - self.lastAt > 0.45 { self.handle(self.lastLines) }
        }
        t.resume(); timer = t
    }

    override func broadcastFinished() {
        timer?.cancel()
        Signal.readerBeat.clear(); Signal.post(.readerFinished)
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
        switch gate.decide(pixels, now: CACurrentMediaTime(), watching: pipeline?.watching ?? false) {
        case .same: handle(lastLines); return true
        case .later: handle(lastLines); return false
        case .read: break
        }
        // Bellek daraldıysa daha hafif tanımaya geçilir; uzantının sistemce kapatılmasından iyidir.
        let tight = os_proc_available_memory() < 14_000_000
        lastLines = TextReader.read(VNImageRequestHandler(cvPixelBuffer: pixels, orientation: orientation), fast: tight)
        handle(lastLines)
        if let id = wantShot { wantShot = nil; if !tight { saveShot(id, pixels) } }
        return true
    }

    private func handle(_ lines: [TextLine]) {
        guard let p = pipeline, let m = p.feed(lines, source: "cast") else { return }
        SharedStore.post(m)
        guard let card = m["card"] as? [String: Any], m["type"] as? String == "offer" else { return }
        if (p.config.raw["screenshots"] as? NSNumber)?.boolValue ?? false { wantShot = m["id"] as? String }
        // Uygulama uykudaysa yüzen pencere ve ses çalışmaz; karar bildirimle gelir.
        let asleep = (Signal.appBeat.age ?? 99) > 6
        if asleep || (p.config.hud["notify"] as? NSNumber)?.boolValue ?? false { notify(card, sound: asleep) }
    }

    private func notify(_ card: [String: Any], sound: Bool) {
        let c = UNMutableNotificationContent()
        c.title = [card["word"] as? String, card["reason"] as? String].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        c.body = (card["values"] as? [String] ?? []).joined(separator: "   ")
        c.sound = sound ? .default : nil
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
