import Foundation

public enum OfferRecord {
    static func r(_ v: Double?, _ digits: Double = 100) -> Any { v.map { ($0 * digits).rounded() / digits as Any } ?? NSNull() }

    /// Uygulamanın geçmişe yazdığı kayıt. Mesafeler ayarlardaki birimdedir. Kotlin'dekiyle aynı alanlar.
    public static func json(id: String, ts: Int64, offer o: Offer, eval e: Evaluation, miles: Bool, source: String, text: String) -> [String: Any] {
        let u = miles ? OfferEvaluator.kmPerMile : 1
        return ["id": id, "ts": ts, "platform": o.platform, "product": o.product ?? NSNull(), "kind": o.kind,
                "currency": o.currency, "fare": r(o.fare), "tip": r(e.tip),
                "pickupMin": r(o.pickupMin), "pickupDist": r(o.pickupKm.map { $0 / u }),
                "tripMin": r(o.tripMin), "tripDist": r(o.tripKm.map { $0 / u }),
                "totalMin": r(o.totalMin), "totalDist": r(o.totalKm.map { $0 / u }), "unit": miles ? "mi" : "km",
                "rating": r(o.rating), "multiStop": o.multiStop, "pickup": o.pickup ?? NSNull(), "drop": o.drop ?? NSNull(),
                "cost": r(e.cost), "net": r(e.net), "grossHour": r(e.grossHour), "grossDist": r(e.grossDist),
                "netHour": r(e.netHour), "netDist": r(e.netDist), "verdict": e.verdict, "reasons": e.reasons,
                "profile": e.profile, "source": source, "text": String(text.prefix(1500))]
    }
}
