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
    /// Boşsa okuma sürüyor demektir: pencere ince bir şeride iner. Doluysa (okuma durdu) yazı tam boy görünür.
    private var notice = ""
    private var timer: Timer?
    /// iPhone pencereyi tamamen gizlemeye ya da yuvarlak yapmaya izin vermez; gizlenirse teklif gelince geri açılamaz.
    /// Bu yüzden teklif yokken en ince biçimine iner, teklif gelince karta büyür.
    private var size: CGSize { card == nil && notice.isEmpty ? CGSize(width: 640, height: 64) : CGSize(width: 640, height: 230) }
    var isShowing: Bool { controller?.isPictureInPictureActive ?? false }
    static var supported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }

    func start(in window: UIWindow?, notice: String = "") {
        self.notice = notice
        guard Self.supported, let root = window?.rootViewController?.view else { return }
        Sound.idle()
        if host == nil, let above = root.superview {
            let v = UIView(frame: CGRect(x: 0, y: 0, width: 64, height: 23))
            layer.videoGravity = .resizeAspect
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
            guard let c = card else {
                UIColor(red: 0.07, green: 0.09, blue: 0.12, alpha: 1).setFill(); UIRectFill(CGRect(origin: .zero, size: size))
                if notice.isEmpty {
                    UIColor(red: 0.16, green: 0.78, blue: 0.47, alpha: 1).setFill()
                    UIBezierPath(ovalIn: CGRect(x: size.width / 2 - 11, y: size.height / 2 - 11, width: 22, height: 22)).fill()
                } else { text(notice, 44, .bold, UIColor(red: 1, green: 0.55, blue: 0.55, alpha: 1), CGRect(x: 20, y: 86, width: size.width - 40, height: 60), .center) }
                return
            }
            Self.color(c["verdict"] as? String).setFill(); UIRectFill(CGRect(origin: .zero, size: size))
            let v = c["values"] as? [String] ?? []
            text(c["word"] as? String ?? "", 66, .heavy, .white, CGRect(x: 24, y: 14, width: 330, height: 84))
            text(v.first ?? "", 66, .heavy, .white, CGRect(x: 330, y: 14, width: 286, height: 84), .right)
            text(v.dropFirst().joined(separator: "   "), 40, .bold, .white, CGRect(x: 24, y: 104, width: 592, height: 54))
            text(c["reason"] as? String ?? "", 36, .medium, UIColor.white.withAlphaComponent(0.92), CGRect(x: 24, y: 164, width: 592, height: 50))
        }
    }

    private func draw() {
        guard host != nil, let cg = image().cgImage else { return }
        let shape = CGRect(x: 0, y: 0, width: 64, height: size.height / 10)
        if layer.frame != shape {   // Yüzen pencere, katmanın en boy oranını izler.
            CATransaction.begin(); CATransaction.setDisableActions(true); layer.frame = shape; CATransaction.commit()
            controller?.invalidatePlaybackState()
        }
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
    func pictureInPictureController(_ c: AVPictureInPictureController, didTransitionToRenderSize s: CMVideoDimensions) {}
    func pictureInPictureController(_ c: AVPictureInPictureController, skipByInterval i: CMTime, completion: @escaping () -> Void) { completion() }
    func pictureInPictureController(_ c: AVPictureInPictureController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler done: @escaping (Bool) -> Void) { done(true) }
}
