import AVKit
import UIKit

/// iPhone'da başka uygulamanın üstünde kart göstermenin tek yolu yüzen video penceresidir (resim içinde resim).
/// Pencereye video yerine karar kartı çizilir; aynı zamanda uygulamayı vardiya boyunca uyanık tutar.
final class HudWindow: NSObject, AVPictureInPictureControllerDelegate, AVPictureInPictureSampleBufferPlaybackDelegate {
    static let shared = HudWindow()
    private let layer = AVSampleBufferDisplayLayer()
    private var host: UIView?
    private var controller: AVPictureInPictureController?
    private var card: [String: Any]?
    /// Boşsa okuma sürüyor demektir: pencerede yalnız yeşil nokta durur. Doluysa okuma durmuştur.
    private var notice = ""
    private var timer: Timer?
    /// Biçim hiç değişmez: en boy oranı değişince iPhone pencereyi yeniden boyutlandırır ve sürücünün parmakla verdiği boyut bozulur.
    /// Pencereyi uygulama küçültemez, yalnız kullanıcı küçültür. Bu yüzden kart en küçük boyda da okunacak kadar iri yazılır.
    private let size = CGSize(width: 640, height: 320)
    var isShowing: Bool { controller?.isPictureInPictureActive ?? false }
    static var supported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }

    func start(in window: UIWindow?, notice: String = "") {
        self.notice = notice
        guard Self.supported, let root = window?.rootViewController?.view else { return }
        Sound.idle()
        if host == nil, let above = root.superview {
            let v = UIView(frame: CGRect(x: 0, y: 0, width: 64, height: 32))
            layer.frame = v.bounds; layer.videoGravity = .resizeAspect
            v.layer.addSublayer(layer); v.isUserInteractionEnabled = false
            above.insertSubview(v, belowSubview: root)   // Arayüzün arkasında durur; sistem katmanın pencerede olmasını ister.
            host = v
        }
        guard host != nil else { return }   // Pencere henüz hazır değil; uygulama öne gelince yeniden denenir.
        if controller == nil {
            let c = AVPictureInPictureController(contentSource: .init(sampleBufferDisplayLayer: layer, playbackDelegate: self))
            c.delegate = self
            c.canStartPictureInPictureAutomaticallyFromInline = true   // Uber'e geçince kendiliğinden açılır.
            c.requiresLinearPlayback = true
            controller = c
        }
        draw()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.draw() }
    }

    var ready: Bool { controller != nil }
    func open() { controller?.startPictureInPicture() }

    func stop() {
        timer?.invalidate(); timer = nil
        controller?.stopPictureInPicture(); controller = nil
        host?.removeFromSuperview(); host = nil
        card = nil
        layer.flushAndRemoveImage()
        Sound.off()
    }

    func show(_ c: [String: Any]?) { card = c; draw() }
    func setNotice(_ s: String) { notice = s; draw() }

    static func color(_ v: String?) -> UIColor {
        switch v {
        case "good": return UIColor(red: 0.05, green: 0.62, blue: 0.36, alpha: 1)
        case "fair": return UIColor(red: 0.76, green: 0.42, blue: 0, alpha: 1)
        case "bad": return UIColor(red: 0.86, green: 0.21, blue: 0.27, alpha: 1)
        case "unsure": return UIColor(red: 0.42, green: 0.35, blue: 0.88, alpha: 1)
        default: return UIColor(red: 0.36, green: 0.42, blue: 0.5, alpha: 1)
        }
    }

    /// Kartın görüntüsü; ekran testlerinde de kullanılır.
    func image() -> UIImage {
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in
            func text(_ s: String, _ size: CGFloat, _ w: UIFont.Weight, _ c: UIColor, _ r: CGRect, _ a: NSTextAlignment = .left) {
                let p = NSMutableParagraphStyle(); p.alignment = a; p.lineBreakMode = .byTruncatingTail
                // Sığmayan yazı kesilmez, küçülür.
                let wide = (s as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: w)]).width
                let pt = wide > r.width ? max(size * 0.6, size * r.width / wide - 0.5) : size
                (s as NSString).draw(in: r, withAttributes: [.font: UIFont.systemFont(ofSize: pt, weight: w), .foregroundColor: c, .paragraphStyle: p])
            }
            func icon(_ name: String, _ size: CGFloat, _ c: UIColor, _ center: CGPoint) {
                guard let i = UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: .bold))?.withTintColor(c, renderingMode: .alwaysOriginal) else { return }
                i.draw(at: CGPoint(x: center.x - i.size.width / 2, y: center.y - i.size.height / 2))
            }
            guard let c = card else {
                UIColor(red: 0.07, green: 0.09, blue: 0.12, alpha: 1).setFill(); UIRectFill(CGRect(origin: .zero, size: size))
                if notice.isEmpty {
                    UIColor(red: 0.16, green: 0.78, blue: 0.47, alpha: 1).setFill()
                    UIBezierPath(ovalIn: CGRect(x: size.width / 2 - 24, y: size.height / 2 - 24, width: 48, height: 48)).fill()
                } else {
                    let red = UIColor(red: 1, green: 0.5, blue: 0.5, alpha: 1)
                    icon("exclamationmark.triangle.fill", 110, red, CGPoint(x: size.width / 2, y: 110))
                    text(notice, 68, .bold, red, CGRect(x: 24, y: 200, width: size.width - 48, height: 90), .center)
                }
                return
            }
            let verdict = c["verdict"] as? String, v = c["values"] as? [String] ?? []
            Self.color(verdict).setFill(); UIRectFill(CGRect(origin: .zero, size: size))
            // Renk ayırt edemeyen sürücü için kararın işareti de çizilir.
            icon(["good": "checkmark.circle.fill", "bad": "xmark.circle.fill", "fair": "minus.circle.fill"][verdict ?? ""] ?? "questionmark.circle.fill", 100, .white, CGPoint(x: 80, y: 90))
            text(v.first ?? c["word"] as? String ?? "", 124, .heavy, .white, CGRect(x: 150, y: 16, width: 470, height: 150))
            text(v.dropFirst().joined(separator: "   "), 62, .bold, .white, CGRect(x: 24, y: 164, width: 592, height: 78))
            text(c["reason"] as? String ?? "", 46, .semibold, UIColor.white.withAlphaComponent(0.92), CGRect(x: 24, y: 246, width: 592, height: 60))
        }
    }

    private func draw() {
        guard host != nil, let cg = image().cgImage else { return }
        var pb: CVPixelBuffer?
        CVPixelBufferCreate(nil, cg.width, cg.height, kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:], kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary, &pb)
        guard let pb else { return }
        CVPixelBufferLockBaseAddress(pb, [])
        CGContext(data: CVPixelBufferGetBaseAddress(pb), width: cg.width, height: cg.height, bitsPerComponent: 8,
                  bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)?
            .draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        CVPixelBufferUnlockBaseAddress(pb, [])
        var fmt: CMFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pb, formatDescriptionOut: &fmt)
        guard let fmt else { return }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        var sb: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pb, formatDescription: fmt, sampleTiming: &timing, sampleBufferOut: &sb)
        guard let sb else { return }
        if let a = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: true) as? [NSMutableDictionary] { a.first?[kCMSampleAttachmentKey_DisplayImmediately] = true }
        if layer.sampleBufferRenderer.status == .failed { layer.sampleBufferRenderer.flush() }
        layer.sampleBufferRenderer.enqueue(sb)
    }

    func pictureInPictureController(_ c: AVPictureInPictureController, setPlaying playing: Bool) {}
    func pictureInPictureControllerTimeRangeForPlayback(_ c: AVPictureInPictureController) -> CMTimeRange { CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity) }
    func pictureInPictureControllerIsPlaybackPaused(_ c: AVPictureInPictureController) -> Bool { false }
    func pictureInPictureController(_ c: AVPictureInPictureController, didTransitionToRenderSize s: CMVideoDimensions) { UserDefaults.standard.set("\(s.width)x\(s.height)", forKey: "hudSize") }
    func pictureInPictureController(_ c: AVPictureInPictureController, skipByInterval i: CMTime, completion: @escaping () -> Void) { completion() }
    func pictureInPictureController(_ c: AVPictureInPictureController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler done: @escaping (Bool) -> Void) { done(true) }
}
