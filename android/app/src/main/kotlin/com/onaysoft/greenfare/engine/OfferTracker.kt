package com.onaysoft.greenfare.engine

import java.util.UUID
import kotlin.math.abs
import kotlin.math.max

sealed class TrackerEvent {
    abstract val id: String
    /** İlk kez görülen teklif: kart göster, seslendir, kaydet. */
    data class New(override val id: String) : TrackerEvent()
    /** Aynı teklifin eksik bilgisi tamamlandı: kartı ve kaydı güncelle, yeniden seslendirme. */
    data class Update(override val id: String) : TrackerEvent()
    /** Kısa süre önce kapanan aynı teklif geri geldi: yalnız kartı göster. */
    data class Again(override val id: String) : TrackerEvent()
    data class Gone(override val id: String) : TrackerEvent()
    data class Accepted(override val id: String) : TrackerEvent()
}

/** Kareler arasında aynı teklifi tek teklif olarak izler; titreme, çift kayıt ve hayalet uyarıyı önler. */
class OfferTracker(private val makeId: () -> String = { UUID.randomUUID().toString() }) {
    private class Seen(var offer: Offer, val id: String, val first: Long, var last: Long, val onTripBefore: Boolean, var accepted: Boolean = false, var newFare: Double = 0.0, var newKm: Double? = null)

    private var current: Seen? = null
    private val recent = ArrayList<Seen>()
    private var lastCue = -1_000_000L
    val currentOffer: Offer? get() = current?.offer
    /** Teklif açıkken ya da yeni kapandıysa ekrana bakmayı sürdürmek gerekir: kapanış ve kabul, ekran hiç kıpırdamasa da yakalanır. */
    fun needsMore(now: Long): Boolean = current != null || recent.firstOrNull()?.let { !it.accepted && now - it.last < 6000 } ?: false

    private fun close(a: Double?, b: Double?) = a == null || b == null || abs(a - b) <= max(a, b) * 0.1 + 0.05
    private fun same(a: Offer, b: Offer) =
        abs(a.fare - b.fare) < 0.005 && (a.partial || b.partial || (close(a.totalMin, b.totalMin) && close(a.totalKm, b.totalKm)))

    private fun retire() {
        current?.let { recent.add(0, it); while (recent.size > 8) recent.removeAt(recent.size - 1) }
        current = null
    }

    /** Teklif okunamadı ama hâlâ ekranda. */
    fun touch(now: Long) { current?.last = now }

    fun feed(o: Offer?, onTrip: Boolean, now: Long): TrackerEvent? {
        if (o == null) {
            val c = current
            if (c != null && now - c.last > GONE_MS) { retire(); if (onTrip) lastCue = now; return TrackerEvent.Gone(c.id) }
            if (onTrip) {
                lastCue = now
                val r = recent.firstOrNull()
                if (current == null && r != null && !r.accepted && !r.onTripBefore && now - r.last <= ACCEPT_MS) {
                    r.accepted = true
                    return TrackerEvent.Accepted(r.id)
                }
            }
            return null
        }
        current?.let { c ->
            // Süre ve mesafe birebir aynıysa aynı yolculuktur. Değişen ücret kart açılırken hemen, sonrasında iki kez üst üste okununca kabul edilir.
            val trip = o.totalMin != null && o.totalMin == c.offer.totalMin && o.totalKm == c.offer.totalKm
            // Aynı uygulama, aynı ücret, ara vermeden: yolu yanlış okunan aynı karttır. Düzgün okunan yazılır, yeni teklif sayılmaz.
            if (!same(c.offer, o) && abs(o.fare - c.offer.fare) < 0.005 && o.platform == c.offer.platform) {
                c.last = now
                val sure = o.completeness > c.offer.completeness || (o.completeness == c.offer.completeness && o.totalKm == c.newKm)
                c.newKm = o.totalKm
                if (sure) c.offer = o
                return if (sure) TrackerEvent.Update(c.id) else null
            }
            if (same(c.offer, o) || trip) {
                c.last = now
                val other = abs(o.fare - c.offer.fare) >= 0.005
                val sure = now - c.first < 2500 || abs(o.fare - c.newFare) < 0.005
                c.newFare = if (other) o.fare else 0.0
                val better = if (other) sure else o.completeness > c.offer.completeness
                if (better) c.offer = o
                return if (better) TrackerEvent.Update(c.id) else null
            }
            retire()
        }
        val i = recent.indexOfFirst { same(it.offer, o) && now - it.last <= REOPEN_MS }
        if (i >= 0) {
            val r = recent.removeAt(i)
            r.last = now
            if (o.completeness > r.offer.completeness) r.offer = o
            current = r
            return TrackerEvent.Again(r.id)
        }
        // Uygulama adı bu kez okunamadı ama az önce aynı yol başka bir ücretle gelmişti: teklif o uygulamanındır.
        if (o.platform == "other" && o.totalMin != null) recent.firstOrNull { it.offer.platform != "other" && it.offer.totalMin == o.totalMin && it.offer.totalKm == o.totalKm }?.let {
            o.platform = it.offer.platform; o.product = it.offer.product; o.kind = it.offer.kind
        }
        val s = Seen(o, makeId(), now, now, now - lastCue < 60_000)
        current = s
        return TrackerEvent.New(s.id)
    }

    companion object {
        const val GONE_MS = 1200L
        const val REOPEN_MS = 90_000L
        const val ACCEPT_MS = 30_000L
    }
}
