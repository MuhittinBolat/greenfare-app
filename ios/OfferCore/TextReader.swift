import CoreVideo
import Foundation
import Vision

/// Apple'ın cihaz içi metin tanıması. Satırlar yukarıdan aşağı, aynı satırdakiler soldan sağa sıralanır.
public enum TextReader {
    public static func read(_ handler: VNImageRequestHandler, fast: Bool = false) -> [TextLine] {
        let r = VNRecognizeTextRequest()
        r.recognitionLevel = fast ? .fast : .accurate
        r.usesLanguageCorrection = false
        r.recognitionLanguages = ["en-US"]   // Latin harfli bütün diller aynı modeli kullanır; sözcük düzeltmesi zaten kapalı.
        r.minimumTextHeight = 0.008
        guard (try? handler.perform([r])) != nil else { return [] }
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

/// Ekran son okumadan beri belirgin değişti mi? Parlaklık düzleminden 24×48 nokta örnekler; metin tanımadan yüzlerce kat ucuzdur.
public struct FrameGate {
    private var last: [UInt8] = []
    public init() {}

    public mutating func changed(_ b: CVPixelBuffer) -> Bool {
        CVPixelBufferLockBaseAddress(b, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
        let planar = CVPixelBufferIsPlanar(b)
        guard let base = planar ? CVPixelBufferGetBaseAddressOfPlane(b, 0) : CVPixelBufferGetBaseAddress(b) else { return true }
        let w = CVPixelBufferGetWidth(b), h = CVPixelBufferGetHeight(b)
        let stride = planar ? CVPixelBufferGetBytesPerRowOfPlane(b, 0) : CVPixelBufferGetBytesPerRow(b)
        let step = planar ? 1 : 4, cols = 24, rows = 48
        let p = base.assumingMemoryBound(to: UInt8.self)
        var now = [UInt8](repeating: 0, count: cols * rows)
        for y in 0..<rows {
            for x in 0..<cols {
                // Her noktada küçük bir alanın ortalaması: tek piksel gürültüsü değişiklik sayılmasın.
                let cx = (x * 2 + 1) * w / (cols * 2), cy = (y * 2 + 1) * h / (rows * 2)
                var sum = 0, n = 0
                for dy in Swift.stride(from: -6, through: 6, by: 3) {
                    for dx in Swift.stride(from: -6, through: 6, by: 3) where cx + dx >= 0 && cx + dx < w && cy + dy >= 0 && cy + dy < h {
                        sum += Int(p[(cy + dy) * stride + (cx + dx) * step + (planar ? 0 : 1)]); n += 1
                    }
                }
                now[y * cols + x] = UInt8(sum / max(n, 1))
            }
        }
        guard last.count == now.count else { last = now; return true }
        let diff = zip(now, last).reduce(0) { $0 + (abs(Int($1.0) - Int($1.1)) > 14 ? 1 : 0) }
        if diff < now.count * 4 / 100 { return false }
        last = now
        return true
    }
}
