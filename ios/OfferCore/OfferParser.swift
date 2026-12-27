import Foundation

/// Ekran metninden teklif çıkarır. Kotlin'deki OfferParser ile birebir aynı mantık:
/// ikisi de engine/patterns.json'u kullanır ve engine/fixtures'taki kartlarla denenir.
public final class OfferParser {
    struct Tag { let re: NSRegularExpression; let platform: String; let kind: String }
    private var re: [String: NSRegularExpression] = [:]
    private let products: [Tag], hints: [Tag]
    private let packages: [String: String], labels: [String: String]
    private let deliveryPlatforms: Set<String>
    private let leg: NSRegularExpression, legRev: NSRegularExpression

    public init?(patterns: Data) {
        guard let o = try? JSONSerialization.jsonObject(with: patterns) as? [String: Any] else { return nil }
        func rx(_ s: String) -> NSRegularExpression? { try? NSRegularExpression(pattern: s, options: [.caseInsensitive]) }
        for (k, v) in o { if let s = v as? String { guard let r = rx(s) else { return nil }; re[k] = r } }
        func tags(_ k: String) -> [Tag] {
            (o[k] as? [[String: String]] ?? []).compactMap { d in
                rx(d["re"] ?? "").map { Tag(re: $0, platform: d["platform"] ?? "other", kind: d["kind"] ?? "ride") }
            }
        }
        products = tags("products"); hints = tags("hints")
        packages = o["packages"] as? [String: String] ?? [:]
        labels = o["labels"] as? [String: String] ?? [:]
        deliveryPlatforms = Set(o["deliveryPlatforms"] as? [String] ?? [])
        guard let du = o["duration"] as? String, let di = o["distance"] as? String,
              let s1 = o["legSeparator"] as? String, let s2 = o["legSeparatorReversed"] as? String,
              let a = rx(du + s1 + di), let b = rx(di + s2 + du) else { return nil }
        leg = a; legRev = b
    }

    // MARK: Yardımcılar

    private func groups(_ r: NSRegularExpression, _ s: String) -> (range: NSRange, g: [String?])? {
        guard let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (m.range, (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: s).map { String(s[$0]) } })
    }
    private func has(_ key: String, _ s: String) -> Bool { groups(re[key]!, s) != nil }

    static func number(_ s: String) -> Double? {
        // Son ayırıcıdan sonra 3 hane varsa binlik ayırıcıdır ("1.234"), yoksa ondalıktır ("12,45").
        guard let i = s.lastIndex(where: { $0 == "." || $0 == "," }) else { return Double(s) }
        let tail = s[s.index(after: i)...]
        let head = s[..<i].filter { $0.isNumber }
        return tail.count == 3 ? Double(head + tail) : Double(head + "." + tail)
    }

    /// "zł", "kr", "lei" küçük harfle, "US$" ve "CHF" büyük harfle yazılır.
    static func symbol(_ s: String) -> String {
        let l = s.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return ["zł", "kr", "lei"].contains(l) ? l : s.uppercased()
    }

    private static let lookalikes: [Character: Character] = [
        "А": "A", "В": "B", "С": "C", "Е": "E", "Н": "H", "К": "K", "М": "M", "О": "O", "Р": "P", "Т": "T", "Х": "X",
        "а": "a", "с": "c", "е": "e", "о": "o", "р": "p", "х": "x",
        "\u{00A0}": " ", "\u{202F}": " ", "\u{2009}": " ", "\u{2007}": " ", "\u{FFFE}": "•", "\u{FFFD}": "•", "·": "•", "●": "•", "∙": "•", "‧": "•", "⋅": "•"]
    private static let rxDollar = try! NSRegularExpression(pattern: "Ş(?=\\s?\\d)")
    private static let rxMile = try! NSRegularExpression(pattern: "(\\d)\\s*(?:ml|rni|mı|m1)(?![a-z])", options: [.caseInsensitive])
    /// Metre kesirli yazılmaz: "17.2 m", sonu okunamamış "17.2 mi"dir.
    private static let rxCutMile = try! NSRegularExpression(pattern: "(?<![\\d.,$€£])(\\d{1,3}[.,]\\d{1,2})\\s*m(?![\\p{L}\\d])", options: [.caseInsensitive])
    /// Baştaki ince "1" okunamaz ya da harf sanılır: "hr 7 min", "l hr 7 min" → "1 hr 7 min".
    private static let rxCutHour = try! NSRegularExpression(pattern: "^[^\\p{L}\\d]*(?:[il|]\\s*)?hr\\s+(?=\\d{1,2}\\s*min)", options: [.caseInsensitive])
    private static let rxJunk = try! NSRegularExpression(pattern: "^[^\\p{L}\\p{N}$£€₺₹+\\-−★⭐☆*(]+")
    private static let rxSpace = try! NSRegularExpression(pattern: "\\s+")

    static func normalize(_ s: String) -> String {
        var t = String(s.map { lookalikes[$0] ?? $0 })
        func rep(_ r: NSRegularExpression, _ w: String) {
            t = r.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: w)
        }
        rep(rxDollar, "\\$"); rep(rxMile, "$1 mi"); rep(rxCutMile, "$1 mi"); rep(rxCutHour, "1 hr "); rep(rxJunk, ""); rep(rxSpace, " ")
        return t.trimmingCharacters(in: .whitespaces)
    }

    private func full(_ key: String, _ s: String) -> Bool {
        guard let m = groups(re[key]!, s) else { return false }
        return m.range.length == (s as NSString).length
    }
    private func stripParens(_ s: String) -> String { s.trimmingCharacters(in: CharacterSet(charactersIn: "() ")) }

    /// Ayrı düşmüş parçaları birleştirir: "5.7" + "miles", "4 min" + "(0.5 mi)".
    private func merge(_ input: [TextLine]) -> [TextLine] {
        var out: [TextLine] = []
        var i = 0
        while i < input.count {
            var l = input[i]
            if i + 1 < input.count {
                let n = input[i + 1].text
                if full("numberOnly", l.text) && full("unitOnly", n) {
                    l.text += " " + n; i += 1
                } else if full("duration", stripParens(l.text)), let m = groups(re["distance"]!, n), m.range.location <= 1 {
                    l.text += " " + n; i += 1
                }
            }
            out.append(l); i += 1
        }
        return out
    }

    struct Leg { var min: Double; var km: Double; var role: String; var line: Int; var paren: Bool }

    private func minutes(_ h: String?, _ m1: String?, _ m2: String?) -> Double {
        (Double(h ?? "") ?? 0) * 60 + (Double(m1 ?? m2 ?? "") ?? 0)
    }
    private func km(_ n: String?, _ unit: String?) -> Double? {
        guard let n, let u = unit?.lowercased() else { return nil }
        let small = u == "m" || u.hasPrefix("met") || u == "ft" || u == "feet"
        guard let v = small ? Self.number(n) : Double(n.replacingOccurrences(of: ",", with: ".")) else { return nil }
        if u.hasPrefix("mi") { return v * 1.609344 }
        if u == "ft" || u == "feet" { return v * 0.0003048 }
        return small ? v / 1000 : v
    }

    private func findLeg(_ s: String) -> (Double, Double)? {
        /// "2.6 mi"nin noktası okunamazsa "26 mi" olur; bu süreye sığmayan yol onda birine iner.
        func fit(_ t: Double, _ n: String?, _ d: Double) -> (Double, Double) {
            (t, (n ?? "").count >= 2 && (n ?? "").allSatisfy(\.isNumber) && t > 0 && d / t * 60 > 145 ? d / 10 : d)
        }
        if let m = groups(leg, s), let d = km(m.g[4], m.g[5]) { return fit(minutes(m.g[1], m.g[2], m.g[3]), m.g[4], d) }
        if let m = groups(legRev, s), let d = km(m.g[1], m.g[2]) { return fit(minutes(m.g[3], m.g[4], m.g[5]), m.g[1], d) }
        // Empower ikinci yolu "+48 min • 14.3 mi" diye yazar.
        return s.contains("+") ? findLeg(s.replacingOccurrences(of: "+", with: " ")) : nil
    }

    /// Uber bildirimi yolu "9 min (3.1 mi)", kartlar "9 min • 3.1 mi" diye yazar. İkisi aynı ekrandaysa iki ayrı teklif vardır.
    private func paren(_ s: String) -> Bool { groups(leg, s).map { ($0.g[0] ?? "").contains("(") } ?? false }

    private func money(_ s: String) -> (value: Double, currency: String)? {
        func check(_ r: NSRange, _ num: String?, _ cur: String?) -> (Double, String)? {
            let ns = s as NSString
            let before = ns.substring(to: r.location), after = ns.substring(from: r.location + r.length)
            guard has("farePrefix", before), !has("fareSuffixBad", after), let n = num, let v = Self.number(n), v > 0 else { return nil }
            return (v, Self.symbol(cur ?? "$"))
        }
        if let m = groups(re["money"]!, s) { return check(m.range, m.g[2], m.g[1]) }
        if let m = groups(re["moneySuffix"]!, s) { return check(m.range, m.g[1], m.g[2]) }
        return nil
    }

    /// Ürün adı her karede biraz farklı okunur: "ii UberX", "uberx" → "UberX".
    private func label(_ s: String) -> String {
        let t = groups(try! NSRegularExpression(pattern: "^[il&+]{1,3}\\s"), s).map { (s as NSString).substring(from: $0.range.length) } ?? s
        let k = t.lowercased().filter { !$0.isWhitespace }
        return labels[k] ?? (k.contains("rydayriderequest") ? "Everyday Ride Request" : t)
    }

    // MARK: Ana iş

    /// Ücret okunamadı ama aynı teklifin yolu ve kabul düğmesi hâlâ ekranda mı? (Ör. yüzen kart ücretin üstünde duruyor.)
    public func isStill(_ raw: [TextLine], _ o: Offer) -> Bool {
        let lines = merge(raw.map { TextLine(Self.normalize($0.text), height: $0.height) })
        guard lines.contains(where: { has("action", $0.text) }) else { return false }
        return lines.contains { l in
            guard let (m, d) = findLeg(l.text) else { return false }
            return [(o.pickupMin, o.pickupKm), (o.tripMin, o.tripKm), (o.totalMin, o.totalKm)].contains { a, b in a == m && b.map { abs($0 - d) < 0.01 } ?? false }
        }
    }

    /// Sürücü yolda mı? Ekranın sahibi bilinmiyorsa "Yol tarifi" gibi her uygulamada geçen sözler sayılmaz.
    public func isOnTrip(_ lines: [TextLine], source: String? = nil) -> Bool {
        let known = source.map { packages[$0] != nil } ?? false
        return lines.contains { let s = Self.normalize($0.text); return has("onTrip", s) || (known && has("onTripApp", s)) }
    }

    /// `source`: Android'de ön plandaki uygulamanın paket adı; bilinmiyorsa nil. `minuteOfDay`: "Deliver by 6:45 PM" için.
    public func parse(_ raw: [TextLine], source: String? = nil, minuteOfDay: Int = 0) -> Offer? {
        let lines = merge(raw.map { TextLine(Self.normalize($0.text), height: $0.height) }.filter { !$0.text.isEmpty })
        if lines.contains(where: { has("notOffer", $0.text) }) { return nil }
        // Uber'in üstten inen bildirimi Empower kartının üstüne gelebilir: iki kart ayrı okunur, önce üstteki (yeni) olan.
        if let h = lines.lastIndex(where: { has("cardHeader", $0.text) }), h > 0 {
            if let o = read(Array(lines[..<h]), source, minuteOfDay), o.tripKm != nil { return o }
            return read(Array(lines[h...]), source, minuteOfDay)
        }
        return read(lines, source, minuteOfDay)
    }

    private func read(_ lines: [TextLine], _ source: String?, _ minuteOfDay: Int) -> Offer? {
        let hasAction = lines.contains { has("action", $0.text) }

        let legs: [Leg?] = lines.enumerated().map { i, l in
            // "17 min - 12 mi" ve altında "Arrive by 12:08 AM": alttaki yol tarifidir.
            guard !has("legIgnore", l.text), let (m, d) = findLeg(l.text), i + 1 == lines.count || !has("arrival", lines[i + 1].text) else { return nil }
            let role = has("legTotal", l.text) ? "total" : has("legPickup", l.text) ? "pickup" : has("legTrip", l.text) ? "trip" : ""
            return Leg(min: m, km: d, role: role, line: i, paren: paren(l.text))
        }

        let fares = lines.indices.compactMap { i in money(lines[i].text).map { (i, $0.value, $0.currency, lines[i].height) } }
        guard !fares.isEmpty else { return nil }
        /// Bu ücretten bir sonraki ücrete kadar olan satırlar bu karta aittir.
        func blockEnd(_ k: Int) -> Int {
            for n in fares.dropFirst(k + 1) {
                let nextEnd = fares.first { $0.0 > n.0 }?.0 ?? lines.count
                if legs[n.0..<nextEnd].contains(where: { $0 != nil }), legs[fares[k].0..<n.0].contains(where: { $0 != nil }) { return n.0 }
            }
            return lines.count
        }
        var pick = fares.firstIndex { f in legs[f.0...].contains { $0 != nil } } ?? 0
        let tallest = fares.map(\.3).max() ?? 0
        if let button = fares.firstIndex(where: { has("action", lines[$0.0].text) }) {
            pick = button   // "Accept $30.60": tutar düğmenin üstünde yazıyor.
        } else if let firstLeg = legs.firstIndex(where: { $0 != nil }), let near = fares.lastIndex(where: { $0.0 <= firstLeg }) {
            // Ücret, ilk yolun hemen üstündeki tutardır; daha yukarıdaki günlük kazanç rozetidir. Kartın içinde birden çok tutar varsa ücret en iri yazılandır.
            pick = near
            for k in fares.indices where fares[k].0 < fares[near].0 && fares[k].0 >= fares[near].0 - 3 && fares[k].3 > fares[pick].3 * 1.05 { pick = k }
        } else if tallest > 0, fares[pick].3 < tallest * 0.95 {
            pick = fares.firstIndex { $0.3 >= tallest * 0.95 } ?? pick
        }
        let (start, fare, currency, _) = fares[pick]
        var end = blockEnd(pick)
        var block = start..<end
        if legs[block].allSatisfy({ $0 == nil }) { block = 0..<lines.count }   // Grubhub: mesafe ücretten önce yazılır.
        var cardLegs = legs[block].compactMap { $0 }
        if cardLegs.first?.paren == true { cardLegs.removeAll { !$0.paren } }
        // Kart, son yoldan sonraki kabul düğmesinde biter; altındaki harita ve başka uygulamanın yazıları karta karışmaz.
        let after = max(cardLegs.last?.line ?? 0, start)
        if let button = (after..<block.upperBound).first(where: { has("action", lines[$0].text) }) { block = block.lowerBound..<(button + 1); end = max(button + 1, start + 1) }

        var o = Offer()
        o.fare = fare; o.currency = currency
        let cardText = lines[block].map(\.text).joined(separator: "\n")
        o.cardText = cardText

        // Uygulama ve ürün
        var tag: Tag?
        // Küçük harfli "lyft", ekranda duran Lyft balonudur; kartın kendi adı değildir.
        let near = lines.indices[(block.lowerBound < start ? 0 : max(0, start - 4))..<end].filter { $0 >= start || lines[$0].text != "lyft" }.map { lines[$0] }
        for l in near { if let t = products.first(where: { groups($0.re, l.text) != nil }) { tag = t; o.product = label(l.text); break } }
        let whole = near.map(\.text).joined(separator: "\n")
        let hint = hints.first { groups($0.re, whole) != nil }
        if let pkg = source.flatMap({ packages[$0] }) {
            o.platform = pkg == "uber" && (tag?.kind ?? "ride") != "ride" ? "uber_eats" : pkg
            if tag?.platform == "uber" && pkg != "uber" { tag = nil }
        } else {
            o.platform = tag?.platform ?? hint?.platform ?? "other"
        }
        o.kind = tag?.kind ?? (hint?.platform == o.platform ? hint?.kind : nil) ?? (deliveryPlatforms.contains(o.platform) ? "delivery" : "ride")

        // Uber, Lyft ve Empower yolculuk kartında hep iki yol yazar: müşteriye gidiş ve yolculuk. Hiçbiri yoksa kart henüz yerine oturmamıştır.
        if o.kind == "ride", ["uber", "lyft", "empower"].contains(o.platform) {
            if cardLegs.isEmpty { return nil }
            if o.platform == "uber" { cardLegs = Array(cardLegs.prefix(2)) }
        }
        if let last = cardLegs.last?.line, !lines[block].contains(where: { has("action", $0.text) }) { block = block.lowerBound..<min(block.upperBound, max(last + (cardLegs[0].paren ? 2 : 5), start + 1)) }
        let first = lines.indices.first { $0 >= max(0, start - 4) && $0 < start && label(lines[$0].text) == o.product } ?? start
        // Ücret düğmedeyse kart ilk yolun birkaç satır üstünde başlar; ekranın tepesinden değil.
        let top = block.lowerBound < start ? max(block.lowerBound, (cardLegs.first?.line ?? start - 6) - 4) : first
        o.ownText = lines[top..<block.upperBound].map(\.text).joined(separator: "\n")

        // Süre ve mesafe
        if let t = cardLegs.first(where: { $0.role == "total" }) {
            o.totalMin = t.min; o.totalKm = t.km
        } else if cardLegs.count >= 2 {
            let p = cardLegs.firstIndex { $0.role == "pickup" } ?? 0
            let rest = cardLegs.enumerated().filter { $0.offset != p }.map(\.element)
            o.pickupMin = cardLegs[p].min; o.pickupKm = cardLegs[p].km
            o.tripMin = rest.reduce(0) { $0 + $1.min }; o.tripKm = rest.reduce(0) { $0 + $1.km }
            o.totalMin = o.pickupMin! + o.tripMin!; o.totalKm = o.pickupKm! + o.tripKm!
        } else if let l = cardLegs.first {
            if l.role == "pickup" { o.pickupMin = l.min; o.pickupKm = l.km }
            // Lyft'in bildirimi yalnız yolculuğu yazar; aynı ekranda tam okunan başka teklif varsa o gösterilir.
            if l.role == "trip", o.kind == "ride", end < lines.count, let other = read(Array(lines[(l.line + 1)...]), source, minuteOfDay), !other.partial { return other }
            o.partial = l.role == "pickup" || o.kind == "ride"   // Yolculuk kartında iki yol yazar; biri okunamadıysa hesap eksiktir.
            o.totalMin = l.min; o.totalKm = l.km
        } else {
            for l in lines[block] where !has("legIgnore", l.text) {
                if o.totalKm == nil, let m = groups(re["distance"]!, l.text), m.g[2]?.lowercased() != "m" { o.totalKm = km(m.g[1], m.g[2]) }
                if o.totalMin == nil, let m = groups(re["duration"]!, l.text) { o.totalMin = minutes(m.g[1], m.g[2], m.g[3]) }
            }
        }
        if o.totalMin == nil, let m = groups(re["deliverBy"]!, cardText), let h = Int(m.g[1] ?? ""), let mi = Int(m.g[2] ?? "") {
            var t = h * 60 + mi
            if let ap = m.g[3]?.lowercased() { t = (h % 12) * 60 + mi + (ap.hasPrefix("p") ? 720 : 0) }
            var diff = t - minuteOfDay
            if diff < 0 { diff += 1440 }
            if (1...180).contains(diff) { o.totalMin = Double(diff) }
        }
        if o.totalMin == 0 { o.totalMin = nil }
        if o.totalKm == 0 { o.totalKm = nil }
        guard o.totalMin != nil || o.totalKm != nil else { return nil }
        // Kabul düğmesi okunamadıysa ancak kart başka her yönüyle belliyse kabul et; geçmiş ve özet ekranları böyle elenir.
        guard hasAction || (cardLegs.count >= 2 && o.product != nil) else { return nil }

        // Puan, durak, bayraklar
        if o.kind == "ride" {
            for l in near {
                if let m = groups(re["rating"]!, l.text) { o.rating = Self.number(m.g[1] ?? m.g[2] ?? ""); break }
                if let m = groups(re["ratingLine"]!, l.text) { o.rating = Self.number(m.g[1] ?? ""); break }
            }
        }
        if let m = groups(re["stopsCount"]!, cardText) { o.stops = Int(m.g[1] ?? "") ?? 0 }
        if let m = groups(re["ordersCount"]!, whole) { o.orders = max(1, Int(m.g[1] ?? m.g[2] ?? "") ?? 1) }
        o.multiStop = has("stopsMultiple", cardText) || o.orders > 1 || o.stops >= (o.kind == "ride" ? 1 : 3)
        o.shared = has("shared", whole); o.reserved = has("reserved", whole)
        o.tipIncluded = has("tipIncluded", whole)

        // Adresler
        /// Empower adresin başını yolun soluna yazar; metin tanıma ikisini tek satırda da ayrı satırlarda da verebilir.
        func head(_ i: Int) -> String? {
            if let m = groups(re["addressInline"]!, lines[i].text) { return m.g[1] }
            return i >= 2 && has("stopHeader", lines[i - 2].text) && legs[i - 1] == nil ? lines[i - 1].text : nil
        }
        func address(after i: Int, upTo e: Int) -> String? {
            var parts = head(i).map { [$0] } ?? []
            for l in lines[min(i + 1, e)..<e] {
                if has("meta", l.text) || has("action", l.text) || money(l.text) != nil || !l.text.contains(where: \.isLetter) {
                    if parts.isEmpty { continue } else { break }
                }
                parts.append(l.text)
                if parts.count == 2 { break }
            }
            return parts.isEmpty ? nil : parts.joined(separator: " ")
        }
        if cardLegs.count >= 2 {
            o.pickup = address(after: cardLegs[0].line, upTo: cardLegs[1].line)
            o.drop = address(after: cardLegs.last!.line, upTo: max(cardLegs.last!.line + 1, block.upperBound))
        } else if let l = cardLegs.first {
            o.pickup = address(after: l.line, upTo: max(l.line + 1, block.upperBound))
        }
        return o
    }
}
