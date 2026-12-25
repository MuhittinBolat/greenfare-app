import Foundation

/// Okunan ekran metninden karara giden tek yol; yayın uzantısı ve uygulama içi deneme aynı kapıdan girer.
public final class OfferPipeline {
    public let parser: OfferParser
    private var tracker = OfferTracker()
    public var config: Config
    private var evaluated: [String: Any]?
    private var spoken = ""

    public init?(patterns: Data, config: Config) {
        guard let p = OfferParser(patterns: patterns) else { return nil }
        parser = p; self.config = config
    }

    public var watching: Bool { tracker.needsMore(now: Int64(Date().timeIntervalSince1970 * 1000)) }

    /// Değişen bir şey varsa mesaj döner: type = offer | update | again | gone | accepted.
    public func feed(_ screen: [TextLine], source: String, package: String? = nil, date: Date = Date()) -> [String: Any]? {
        let cal = Calendar(identifier: .gregorian)
        let c = cal.dateComponents([.hour, .minute, .weekday], from: date)
        let minute = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        let weekday = ((c.weekday ?? 1) + 5) % 7 + 1
        let now = Int64(date.timeIntervalSince1970 * 1000)
        // Yüzen kart teklifin üstünde durabilir; üstündeki "Kötü" gibi sözler adrese karışmasın.
        let own = Set(["good", "fair", "bad", "unsure"].compactMap { config.strings["v." + $0] })
        let lines = screen.filter { !own.contains($0.text.trimmingCharacters(in: .whitespaces)) }
        var offer = parser.parse(lines, source: package, minuteOfDay: minute)
        if let o = offer, config.disabled.contains(o.platform) { offer = nil }
        if offer == nil, let open = tracker.currentOffer, parser.isStill(lines, open) { tracker.touch(now: now); return nil }
        guard let ev = tracker.feed(offer, onTrip: offer == nil && parser.isOnTrip(lines, source: package), now: now) else { return nil }
        switch ev {
        case .new(let id), .update(let id):
            guard let o = tracker.currentOffer else { return nil }
            let e = OfferEvaluator.evaluate(o, config: config, weekday: weekday, minute: minute)
            var m = OfferRecord.json(id: id, ts: now, offer: o, eval: e, miles: config.miles, source: source, text: lines.map(\.text).joined(separator: "\n"))
            if case .new = ev { m["type"] = "offer" } else { m["type"] = "update" }
            m["card"] = Phrases.card(o, e, config)
            // Kart açılırken eksik okunan teklifin kararı sonradan değişebilir; sürücü yalnız ilk sözü duymuş olmasın.
            if case .update = ev, e.verdict != spoken { m["changed"] = true }
            spoken = e.verdict
            evaluated = m
            return m
        case .again:
            guard var m = evaluated else { return nil }
            m["type"] = "again"; m["changed"] = nil
            return m
        case .gone(let id): return ["type": "gone", "id": id]
        case .accepted(let id): return ["type": "accepted", "id": id]
        }
    }
}

/// Kart, bildirim ve ses metinleri. Sözcükler Flutter'dan, seçili dilde gelir. Kotlin'deki Phrases ve Hud.metrics ile aynı kurallar.
public enum Phrases {
    static func money(_ v: Double, _ currency: String, _ digits: Int, _ dec: String = ".") -> String {
        (v < 0 ? "-" : "") + currency + String(format: "%.\(digits)f", abs(v)).replacingOccurrences(of: ".", with: dec)
    }

    public static func reason(_ code: String, _ config: Config) -> String {
        let parts = code.split(separator: ":", maxSplits: 1).map(String.init)
        return (config.strings["r." + parts[0]] ?? "").replacingOccurrences(of: "{w}", with: parts.count > 1 ? parts[1] : "")
    }

    /// Kartta ve seste söylenen nedenler: kararı belirleyen ilk neden ve varsa birden çok durak uyarısı.
    static func reasons(_ e: Evaluation, _ config: Config) -> [String] {
        var codes = e.reasons.first.map { e.verdict == "good" && $0.hasPrefix("no") ? [] : [$0] } ?? []
        if e.reasons.contains("stopsInfo"), !codes.contains("stopsInfo") { codes.append("stopsInfo") }
        return codes.map { reason($0, config) }.filter { !$0.isEmpty }
    }

    static func usesNet(_ e: Evaluation, _ config: Config) -> Bool {
        let all = config.raw["profiles"] as? [[String: Any]] ?? []
        let rules = all.first { $0["name"] as? String == e.profile }?["rules"] as? [String: Any]
        return (rules?["net"] as? NSNumber)?.boolValue ?? true
    }

    public static func speech(_ e: Evaluation, _ config: Config) -> String {
        func on(_ k: String) -> Bool { (config.voice[k] as? NSNumber)?.boolValue ?? true }
        var parts = [config.strings["say." + e.verdict] ?? ""]
        if e.verdict != "unsure", on("numbers"), let h = usesNet(e, config) ? e.netHour : e.grossHour {
            parts.append((config.strings["say.hour"] ?? "").replacingOccurrences(of: "{n}", with: String(Int(h.rounded()))))
        }
        if e.verdict != "unsure", on("reason") { parts += reasons(e, config) }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// Bu karar duyurulmalı mı? Sürücü yalnız iyi teklifleri duymak isteyebilir.
    static func audible(_ e: Evaluation, _ config: Config) -> Bool {
        switch config.voice["only"] as? String {
        case "good": return e.verdict == "good"
        case "notbad": return e.verdict != "bad"
        default: return true
        }
    }

    /// Kısa sesler: iyi yükselir, kötü alçalır; orta ve emin olunmayan tek notadır ("karta bak").
    static func sound(_ verdict: String) -> String { ["good", "bad"].contains(verdict) ? verdict : "fair" }

    /// Kesirli ve "/" ile yazım, yüzen pencerenin yazısının yeniden okunduğunda teklif sanılmasını önler.
    public static func card(_ o: Offer, _ e: Evaluation, _ config: Config) -> [String: Any] {
        let u = config.miles ? "mi" : "km", k = config.miles ? OfferEvaluator.kmPerMile : 1
        let w = config.strings, h = w["u.h"] ?? "h", dec = w["u.dec"] ?? "."
        func cash(_ v: Double, _ digits: Int) -> String { money(v, o.currency, digits, dec) }
        func span(_ m: Double?, _ d: Double?) -> String? {
            let p = [m.map { "\(Int($0))" + (w["u.m"] ?? "m") }, d.map { String(format: "%.1f", $0 / k).replacingOccurrences(of: ".", with: dec) + u }].compactMap { $0 }
            return p.isEmpty ? nil : p.joined(separator: "/")
        }
        let doubt = e.reasons.first == "doubt"
        let wanted = config.hud["metrics"] as? [String] ?? ["netHour", "netDist", "total"]
        let values: [String] = wanted.compactMap { m in
            switch m {
            case "netHour": return e.netHour.map { cash($0, 0) + "/" + h }
            case "netDist": return e.netDist.map { cash($0, 2) + "/" + u }
            case "grossHour": return e.grossHour.map { cash($0, 0) + "/" + h }
            case "grossDist": return e.grossDist.map { cash($0, 2) + "/" + u }
            case "net": return doubt ? nil : (w["u.net"] ?? "net") + " " + cash(e.net, 2)
            case "total": return o.partial ? nil : span(o.totalMin, o.totalKm)
            case "pickup": return span(o.pickupMin, o.pickupKm).map { "↗ " + $0 }
            case "rating": return o.rating.map { "★" + String(format: "%.2f", $0).replacingOccurrences(of: ".", with: dec) }
            default: return nil
            }
        }
        let showReason = (config.hud["reason"] as? NSNumber)?.boolValue ?? true
        return ["verdict": e.verdict, "word": config.strings["v." + e.verdict] ?? e.verdict, "values": values,
                "reason": showReason ? reasons(e, config).joined(separator: " · ") : "",
                "speech": config.soundMode == "voice" && audible(e, config) ? speech(e, config) : "",
                "sound": config.soundMode == "chime" && audible(e, config) ? sound(e.verdict) : ""]
    }
}
