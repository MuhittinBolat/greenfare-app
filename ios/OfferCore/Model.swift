import Foundation

/// Ekrandan okunan tek satır. `height` yalnız metin tanımada bilinir (kartın en büyük yazısı ücrettir).
public struct TextLine {
    public var text: String
    public var height: Double
    public init(_ text: String, height: Double = 0) { self.text = text; self.height = height }
}

public struct Offer: Equatable {
    public var platform = "other"
    public var product: String?
    public var kind = "ride"
    public var currency = "$"
    public var fare = 0.0
    public var pickupMin: Double?
    public var pickupKm: Double?
    public var tripMin: Double?
    public var tripKm: Double?
    public var totalMin: Double?
    public var totalKm: Double?
    public var rating: Double?
    public var stops = 0
    public var orders = 1
    public var multiStop = false
    public var shared = false
    public var reserved = false
    public var tipIncluded = false
    public var pickup: String?
    public var drop: String?
    /// Yalnız alış mesafesi okunabildi; yolculuğun kendisi bilinmiyor.
    public var partial = false
    /// Karta ait bütün metin: istenmeyen/istenen bölge kelimeleri burada aranır.
    public var cardText = ""
    /// Geçmişe yazılan metin: yalnız teklif kartı. Ekranın geri kalanı (mesajlar, harita) saklanmaz.
    public var ownText = ""

    public var completeness: Int {
        var n = 0
        if totalMin != nil { n += 2 }
        if totalKm != nil { n += 2 }
        if !partial { n += 1 }
        if rating != nil { n += 1 }
        if pickup != nil { n += 1 }
        if drop != nil { n += 1 }
        if platform != "other" { n += 1 }
        return n
    }
}

public struct Rules: Equatable {
    public var hourGood = 25.0, hourOk = 18.0, distGood = 1.5, distOk = 1.0
    public var useHour = true, useDist = true
    public var net = true
    public var matchAll = true
    public var minFare = 0.0, maxPickupDist = 0.0, maxPickupMin = 0.0, maxTotalMin = 0.0, minRating = 0.0
    public var rejectMultiStop = false
    public var avoid: [String] = [], prefer: [String] = []

    /// Sözlükteki alanları mevcut değerlerin üstüne yazar (uygulama başına farklı hedef de böyle uygulanır).
    public func applying(_ d: [String: Any]) -> Rules {
        var r = self
        func num(_ k: String, _ v: inout Double) { if let x = d[k] as? NSNumber { v = x.doubleValue } }
        func flag(_ k: String, _ v: inout Bool) { if let x = d[k] as? NSNumber { v = x.boolValue } }
        num("hourGood", &r.hourGood); num("hourOk", &r.hourOk); num("distGood", &r.distGood); num("distOk", &r.distOk)
        num("minFare", &r.minFare); num("maxPickupDist", &r.maxPickupDist); num("maxPickupMin", &r.maxPickupMin)
        num("maxTotalMin", &r.maxTotalMin); num("minRating", &r.minRating)
        flag("useHour", &r.useHour); flag("useDist", &r.useDist); flag("net", &r.net); flag("matchAll", &r.matchAll)
        flag("rejectMultiStop", &r.rejectMultiStop)
        if let x = d["avoid"] as? [String] { r.avoid = x }
        if let x = d["prefer"] as? [String] { r.prefer = x }
        return r
    }
}

public struct Costs: Equatable {
    public var perDist = 0.0, extraMin = 0.0, deadheadPct = 0.0, tipPct = 0.0
    public init(perDist: Double = 0, extraMin: Double = 0, deadheadPct: Double = 0, tipPct: Double = 0) {
        self.perDist = perDist; self.extraMin = extraMin; self.deadheadPct = deadheadPct; self.tipPct = tipPct
    }
    init(_ d: [String: Any]) {
        perDist = (d["perDist"] as? NSNumber)?.doubleValue ?? 0
        extraMin = (d["extraMin"] as? NSNumber)?.doubleValue ?? 0
        deadheadPct = (d["deadheadPct"] as? NSNumber)?.doubleValue ?? 0
        tipPct = (d["tipPct"] as? NSNumber)?.doubleValue ?? 0
    }
}

public struct Evaluation: Equatable {
    public var verdict = "unsure"
    public var reasons: [String] = []
    public var profile = ""
    public var tip = 0.0, cost = 0.0, net = 0.0
    public var grossHour: Double?, grossDist: Double?, netHour: Double?, netDist: Double?
}

/// Flutter tarafının yazdığı ayar dosyası.
public struct Config {
    public var raw: [String: Any]
    public init(_ raw: [String: Any]) { self.raw = raw }
    public init?(json: Data) {
        guard let o = try? JSONSerialization.jsonObject(with: json) as? [String: Any] else { return nil }
        raw = o
    }
    public var miles: Bool { (raw["unit"] as? String ?? "mi") == "mi" }
    public var costs: Costs { Costs(raw["costs"] as? [String: Any] ?? [:]) }
    public var disabled: [String] { raw["disabledPlatforms"] as? [String] ?? [] }
    public var hud: [String: Any] { raw["hud"] as? [String: Any] ?? [:] }
    public var voice: [String: Any] { raw["voice"] as? [String: Any] ?? [:] }
    /// Karar nasıl duyulur: "chime" kısa ses, "voice" konuşma, "off" sessiz.
    public var soundMode: String { voice["mode"] as? String ?? "chime" }
    public var strings: [String: String] { raw["strings"] as? [String: String] ?? [:] }

    /// Saate bağlı profil açıksa o anın profili, değilse seçili profil.
    /// weekday: 1 = pazartesi … 7 = pazar; minute: gece yarısından beri geçen dakika.
    public func profile(weekday: Int, minute: Int) -> (name: String, rules: [String: Any]) {
        let all = raw["profiles"] as? [[String: Any]] ?? []
        if (raw["autoProfile"] as? NSNumber)?.boolValue ?? false {
            for p in all {
                guard let s = p["schedule"] as? [String: Any], let days = s["days"] as? [Int],
                      let from = (s["from"] as? NSNumber)?.intValue, let to = (s["to"] as? NSNumber)?.intValue else { continue }
                let prev = weekday == 1 ? 7 : weekday - 1
                let hit = from < to
                    ? days.contains(weekday) && minute >= from && minute < to
                    : (days.contains(weekday) && minute >= from) || (days.contains(prev) && minute < to)
                if hit { return (p["name"] as? String ?? "", p["rules"] as? [String: Any] ?? [:]) }
            }
        }
        let id = raw["activeProfile"] as? String
        let p = all.first { ($0["id"] as? String) == id } ?? all.first ?? [:]
        return (p["name"] as? String ?? "", p["rules"] as? [String: Any] ?? [:])
    }
}
