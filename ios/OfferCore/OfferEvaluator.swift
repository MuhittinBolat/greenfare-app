import Foundation

/// Teklifi sürücünün hedefleriyle karşılaştırır. Kotlin'deki OfferEvaluator ile aynı mantık.
public enum OfferEvaluator {
    static let kmPerMile = 1.609344

    public static func evaluate(_ o: Offer, config: Config, weekday: Int, minute: Int) -> Evaluation {
        let p = config.profile(weekday: weekday, minute: minute)
        var rules = Rules().applying(p.rules)
        if let per = (p.rules["platforms"] as? [String: Any])?[o.platform] as? [String: Any] { rules = rules.applying(per) }
        var e = evaluate(o, rules: rules, costs: config.costs, miles: config.miles)
        e.profile = p.name
        return e
    }

    public static func evaluate(_ o: Offer, rules r: Rules, costs c: Costs, miles: Bool) -> Evaluation {
        var e = Evaluation()
        let unit = miles ? kmPerMile : 1
        let dist = o.totalKm.map { $0 / unit }
        let back = (o.tripKm ?? o.totalKm ?? 0) / unit * c.deadheadPct / 100
        let backMin = (o.tripMin ?? o.totalMin ?? 0) * c.deadheadPct / 100
        let effDist = dist.map { $0 + back }
        let effMin = o.totalMin.map { $0 + c.extraMin + backMin }
        e.tip = o.tipIncluded ? 0 : o.fare * c.tipPct / 100
        e.cost = (effDist ?? 0) * c.perDist
        e.net = o.fare + e.tip - e.cost
        let gross = o.fare + e.tip
        if let m = effMin, m > 0 { e.grossHour = gross / m * 60; e.netHour = e.net / m * 60 }
        if let d = effDist, d > 0 { e.grossDist = gross / d; e.netDist = e.net / d }

        // Okuma şüpheli mi? Yanlış sayı göstermektense sürücüye "kontrol et" demek yeğdir.
        var doubt = o.partial
        if let k = o.totalKm, let m = o.totalMin, k / m * 60 > 160 { doubt = true }
        if let h = e.grossHour, r.hourGood > 0, h > r.hourGood * 12 { doubt = true }
        if let g = e.grossDist, let d = dist, r.distGood > 0, d > 1, g > r.distGood * 12 { doubt = true }
        if doubt {
            e.verdict = "unsure"; e.reasons = ["doubt"]
            e.grossHour = nil; e.grossDist = nil; e.netHour = nil; e.netDist = nil   // Uçuk sayı kartta da geçmişte de görünmesin.
            return e
        }

        var hard: [String] = []
        let text = fold(o.cardText)
        if r.minFare > 0, gross < r.minFare { hard.append("lowFare") }
        if let w = r.avoid.first(where: { !$0.isEmpty && containsWord(text, fold($0)) }) { hard.append("avoid:" + w) }
        if r.maxPickupDist > 0, let k = o.pickupKm, k / unit > r.maxPickupDist { hard.append("farPickup") }
        if r.maxPickupMin > 0, let m = o.pickupMin, m > r.maxPickupMin { hard.append("longPickup") }
        if r.minRating > 0, let s = o.rating, s < r.minRating { hard.append("lowRating") }
        if r.maxTotalMin > 0, let m = o.totalMin, m > r.maxTotalMin { hard.append("tooLong") }
        if r.rejectMultiStop, o.multiStop { hard.append("multiStop") }

        var levels: [Int] = [], soft: [String] = []
        func grade(_ v: Double?, _ good: Double, _ ok: Double, _ name: String) {
            guard let v else { soft.append(name == "Hour" ? "noTime" : "noDist"); return }
            let l = v >= good - 1e-9 ? 2 : v >= ok - 1e-9 ? 1 : 0
            levels.append(l)
            if l < 2 { soft.append((l == 0 ? "low" : "mid") + name) }
        }
        if r.useHour { grade(r.net ? e.netHour : e.grossHour, r.hourGood, r.hourOk, "Hour") }
        if r.useDist { grade(r.net ? e.netDist : e.grossDist, r.distGood, r.distOk, "Dist") }

        if !hard.isEmpty { e.verdict = "bad" }
        else if levels.isEmpty { e.verdict = r.useHour || r.useDist ? "unsure" : "good" }
        else { e.verdict = ["bad", "fair", "good"][r.matchAll ? levels.min()! : levels.max()!] }

        e.reasons = hard + (e.verdict == "good" ? soft.filter { $0.hasPrefix("no") } : soft)
        if let w = r.prefer.first(where: { !$0.isEmpty && containsWord(text, fold($0)) }) { e.reasons.append("prefer:" + w) }
        if o.multiStop, !e.reasons.contains("multiStop") { e.reasons.append("stopsInfo") }
        return e
    }

    /// Büyük/küçük harf, aksan ve Türkçe İ/ı farkını yok sayar: "KADIKÖY" ile "Kadıköy", "Málaga" ile "malaga" aynıdır.
    static func fold(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for u in s.lowercased().decomposedStringWithCanonicalMapping.unicodeScalars where u.properties.generalCategory != .nonspacingMark { out.append(u == "ı" ? "i" : u) }
        return String(out)
    }

    /// "Oak" kelimesi "Oakland" içinde sayılmaz.
    static func containsWord(_ text: String, _ word: String) -> Bool {
        var from = text.startIndex
        while let r = text.range(of: word, range: from..<text.endIndex) {
            let before = r.lowerBound == text.startIndex || !text[text.index(before: r.lowerBound)].isLetter
            let after = r.upperBound == text.endIndex || !text[r.upperBound].isLetter
            if before && after { return true }
            from = text.index(after: r.lowerBound)
        }
        return false
    }
}
