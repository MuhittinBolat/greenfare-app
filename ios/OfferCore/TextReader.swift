import CoreVideo
import Foundation
import Vision

/// Apple'ın cihaz içi metin tanıması. Satırlar yukarıdan aşağı, aynı satırdakiler soldan sağa sıralanır.
public enum TextReader {
    /// Tanıma hata verirse nil döner; boş liste "ekranda yazı yok" demektir.
    public static func read(_ handler: VNImageRequestHandler, fast: Bool = false) -> [TextLine]? {
        let r = VNRecognizeTextRequest()
        r.recognitionLevel = fast ? .fast : .accurate
        r.usesLanguageCorrection = false
        r.recognitionLanguages = ["en-US"]   // Latin harfli bütün diller aynı modeli kullanır; sözcük düzeltmesi zaten kapalı.
        r.minimumTextHeight = 0.008
        guard (try? handler.perform([r])) != nil else { return nil }
        let items = (r.results ?? []).compactMap { o in o.topCandidates(1).first.map { ($0.string, o.boundingBox) } }
        return order(items)
    }

    /// Vision koordinatlarında başlangıç sol alttır.
    static func order(_ items: [(String, CGRect)]) -> [TextLine] {
        let sorted = items.sorted { $0.1.midY > $1.1.midY }
        var out: [TextLine] = [], row: [(String, CGRect)] = []
        func flush() { out += row.sorted { $0.1.minX < $1.1.minX }.map { TextLine($0.0, height: $0.1.height * 1000) }; row = [] }
        for i in sorted {
            if let f = row.first, f.1.midY - i.1.midY > f.1.height / 2 { flush() }
            row.append(i)
        }
        flush()
        return out
    }
}

/// Metin tanıma ne zaman çalışsın? Parlaklık düzleminden 24×48 noktayı son okunanla karşılaştırır. Kotlin'deki FrameGate ile aynı kurallar.
/// Açılan teklif kartı ekranın büyük bölümünü değiştirir ve hemen okunur; kayan harita saniyede en çok bir kez.
/// Teklif açıkken her değişikliğe hemen bakılır: aynı biçimde yeni bir teklif gelmişse eski karar ekranda kalmamalı.
public struct FrameGate {
    public enum Verdict { case same, later, read }
    private var last: [UInt8] = []
    private var readAt = 0.0, bigAt = -10.0
    public init() {}

    public mutating func decide(_ b: CVPixelBuffer, now: Double, watching: Bool) -> Verdict { decide(FrameGate.sample(b), now: now, watching: watching) }

    public mutating func decide(_ px: [UInt8], now: Double, watching: Bool) -> Verdict {
        var opened = false
        if last.count == px.count {
            var big = 0, small = 0
            for i in px.indices { let d = abs(Int(px[i]) - Int(last[i])); if d > 14 { big += 1 }; if d > 5 { small += 1 } }
            let b = Double(big) * 100 / Double(px.count), s = Double(small) * 100 / Double(px.count)
            let wait: Double
            opened = b >= 20
            // Dönen harita da ekranın çoğunu değiştirir: büyük değişiklik art arda geliyorsa aralık açılır.
            if opened && now - bigAt >= 2 { wait = 0 } else if opened && !watching { wait = 0.7 } else if watching && px != last { wait = 0.4 } else if s >= 0.4 { wait = 1 } else { return .same }
            if now - readAt < wait { return .later }
        }
        last = px; readAt = now; if opened { bigAt = now }
        return .read
    }

    static func sample(_ b: CVPixelBuffer) -> [UInt8] {
        CVPixelBufferLockBaseAddress(b, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
        let planar = CVPixelBufferIsPlanar(b)
        guard let base = planar ? CVPixelBufferGetBaseAddressOfPlane(b, 0) : CVPixelBufferGetBaseAddress(b) else { return [] }
        let w = CVPixelBufferGetWidth(b), h = CVPixelBufferGetHeight(b)
        let stride = planar ? CVPixelBufferGetBytesPerRowOfPlane(b, 0) : CVPixelBufferGetBytesPerRow(b)
        let step = planar ? 1 : 4, cols = 24, rows = 48
        let p = base.assumingMemoryBound(to: UInt8.self)
        var out = [UInt8](repeating: 0, count: cols * rows)
        for y in 0..<rows {
            for x in 0..<cols {
                // Her noktada küçük bir alanın ortalaması: tek piksel gürültüsü değişiklik sayılmasın.
                let cx = (x * 2 + 1) * w / (cols * 2), cy = (y * 2 + 1) * h / (rows * 2)
                var sum = 0, n = 0
                for dy in Swift.stride(from: -12, through: 12, by: 4) {
                    for dx in Swift.stride(from: -12, through: 12, by: 4) where cx + dx >= 0 && cx + dx < w && cy + dy >= 0 && cy + dy < h {
                        sum += Int(p[(cy + dy) * stride + (cx + dx) * step + (planar ? 0 : 1)]); n += 1
                    }
                }
                out[y * cols + x] = UInt8(sum / max(n, 1))
            }
        }
        return out
    }
}
