import Foundation

/// Vardiya boyunca kat edilen yol. Kaba konumları, park halindeki titremeyi ve sıçramaları saymaz. Kotlin'deki MileMeter ile aynı.
public final class MileMeter {
    public private(set) var meters: Double
    private var last: (lat: Double, lon: Double, at: Int64)?
    public init(meters: Double = 0) { self.meters = meters }

    /// Yol eklendiyse true.
    @discardableResult
    public func feed(_ lat: Double, _ lon: Double, accuracy: Double, ts: Int64) -> Bool {
        guard accuracy >= 0, accuracy <= 40 else { return false }
        guard let l = last else { last = (lat, lon, ts); return false }
        let d = Self.distance(l.lat, l.lon, lat, lon), dt = Double(ts - l.at) / 1000
        guard dt > 0 else { return false }
        if d / dt > 60 { last = (lat, lon, ts); return false }   // 216 km/sa üstü: konum sıçraması
        if d < max(10, accuracy) { return false }                // Eski nokta kalır; yavaş ilerleyiş birikince sayılır.
        meters += d; last = (lat, lon, ts)
        return true
    }

    static func distance(_ a1: Double, _ o1: Double, _ a2: Double, _ o2: Double) -> Double {
        let r = Double.pi / 180
        let h = pow(sin((a2 - a1) * r / 2), 2) + cos(a1 * r) * cos(a2 * r) * pow(sin((o2 - o1) * r / 2), 2)
        return 2 * 6_371_000 * asin(min(1, sqrt(h)))
    }
}
