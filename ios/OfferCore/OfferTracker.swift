import Foundation

public enum TrackerEvent: Equatable {
    /// İlk kez görülen teklif: kart göster, seslendir, kaydet.
    case new(String)
    /// Aynı teklifin eksik bilgisi tamamlandı: kartı ve kaydı güncelle, yeniden seslendirme.
    case update(String)
    /// Kısa süre önce kapanan aynı teklif geri geldi: yalnız kartı göster.
    case again(String)
    case gone(String)
    case accepted(String)
}

/// Kareler arasında aynı teklifi tek teklif olarak izler; titreme, çift kayıt ve hayalet uyarıyı önler.
public final class OfferTracker {
    struct Seen { var offer: Offer; let id: String; let first: Int64; var last: Int64; var onTripBefore: Bool; var accepted = false; var newFare = 0.0; var newKm: Double? }
    private(set) var current: Seen?
    private var recent: [Seen] = []
    private var lastCue: Int64 = -1_000_000
    private let makeId: () -> String
    static let goneMs: Int64 = 1200, reopenMs: Int64 = 90_000, acceptMs: Int64 = 30_000

    public init(makeId: @escaping () -> String = { UUID().uuidString.lowercased() }) { self.makeId = makeId }
    public var currentOffer: Offer? { current?.offer }
    /// Teklif açıkken ya da yeni kapandıysa ekrana bakmayı sürdürmek gerekir: kapanış ve kabul, ekran hiç kıpırdamasa da yakalanır.
    public func needsMore(now: Int64) -> Bool { current != nil || recent.first.map { !$0.accepted && now - $0.last < 6000 } ?? false }

    private func close(_ a: Double?, _ b: Double?) -> Bool {
        guard let a, let b else { return true }
        return abs(a - b) <= max(a, b) * 0.1 + 0.05
    }
    private func same(_ a: Offer, _ b: Offer) -> Bool {
        abs(a.fare - b.fare) < 0.005 && (a.partial || b.partial || (close(a.totalMin, b.totalMin) && close(a.totalKm, b.totalKm)))
    }
    private func retire() { if let c = current { recent.insert(c, at: 0); recent = Array(recent.prefix(8)); current = nil } }

    /// Teklif okunamadı ama hâlâ ekranda.
    public func touch(now: Int64) { current?.last = now }

    public func feed(_ offer: Offer?, onTrip: Bool, now: Int64) -> TrackerEvent? {
        guard var o = offer else {
            if let c = current, now - c.last > Self.goneMs { retire(); if onTrip { lastCue = now }; return .gone(c.id) }
            if onTrip {
                defer { lastCue = now }
                if current == nil, var r = recent.first, !r.accepted, !r.onTripBefore, now - r.last <= Self.acceptMs {
                    r.accepted = true; recent[0] = r
                    return .accepted(r.id)
                }
            }
            return nil
        }
        if var c = current {
            // Süre ve mesafe birebir aynıysa aynı yolculuktur. Değişen ücret kart açılırken hemen, sonrasında iki kez üst üste okununca kabul edilir.
            let trip = o.totalMin != nil && o.totalMin == c.offer.totalMin && o.totalKm == c.offer.totalKm
            // Aynı uygulama, aynı ücret, ara vermeden: yolu yanlış okunan aynı karttır. Düzgün okunan yazılır, yeni teklif sayılmaz.
            let reread = !same(c.offer, o) && abs(o.fare - c.offer.fare) < 0.005 && o.platform == c.offer.platform
            if reread {
                c.last = now
                let sure = o.completeness > c.offer.completeness || (o.completeness == c.offer.completeness && o.totalKm == c.newKm)
                c.newKm = o.totalKm
                if sure { c.offer = o }
                current = c
                return sure ? .update(c.id) : nil
            }
            if same(c.offer, o) || trip {
                c.last = now
                let other = abs(o.fare - c.offer.fare) >= 0.005
                let sure = now - c.first < 2500 || abs(o.fare - c.newFare) < 0.005
                c.newFare = other ? o.fare : 0
                let better = other ? sure : o.completeness > c.offer.completeness
                if better { c.offer = o }
                current = c
                return better ? .update(c.id) : nil
            }
            retire()
        }
        if let i = recent.firstIndex(where: { same($0.offer, o) && now - $0.last <= Self.reopenMs }) {
            var r = recent.remove(at: i)
            r.last = now
            if o.completeness > r.offer.completeness { r.offer = o }
            current = r
            return .again(r.id)
        }
        // Uygulama adı bu kez okunamadı ama az önce aynı yol başka bir ücretle gelmişti: teklif o uygulamanındır.
        if o.platform == "other", o.totalMin != nil, let r = recent.first(where: { $0.offer.platform != "other" && $0.offer.totalMin == o.totalMin && $0.offer.totalKm == o.totalKm }) {
            o.platform = r.offer.platform; o.product = r.offer.product; o.kind = r.offer.kind
        }
        let s = Seen(offer: o, id: makeId(), first: now, last: now, onTripBefore: now - lastCue < 60_000)
        current = s
        return .new(s.id)
    }
}
