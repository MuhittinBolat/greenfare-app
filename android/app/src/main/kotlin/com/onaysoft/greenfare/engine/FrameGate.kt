package com.onaysoft.greenfare.engine

import kotlin.math.abs

/**
 * Metin tanıma ne zaman çalışsın? Ekranın 24×48'lik gri özetini son okunanla karşılaştırır. Swift'teki FrameGate ile aynı kurallar.
 * Açılan teklif kartı ekranın büyük bölümünü değiştirir ve hemen okunur; kayan harita saniyede en çok bir kez.
 * Teklif açıkken her değişikliğe hemen bakılır: aynı biçimde yeni bir teklif gelmişse eski karar ekranda kalmamalı. Isınma ve pil şikâyetlerinin asıl nedeni gereksiz tanımadır.
 */
class FrameGate {
    enum class Verdict { SAME, LATER, READ }
    private var last: IntArray? = null
    private var readAt = 0L
    private var bigAt = -10_000L

    fun decide(px: IntArray, now: Long, watching: Boolean): Verdict {
        val old = last
        var opened = false
        val v = if (old == null || old.size != px.size) Verdict.READ else {
            val big = px.indices.count { abs(px[it] - old[it]) > 14 } * 100.0 / px.size
            val small = px.indices.count { abs(px[it] - old[it]) > 5 } * 100.0 / px.size
            opened = big >= 20
            // Dönen harita da ekranın çoğunu değiştirir: büyük değişiklik art arda geliyorsa aralık açılır.
            val wait = when { opened && now - bigAt >= 2000 -> 0L; opened && !watching -> 700L; watching && !px.contentEquals(old) -> 400L; small >= 0.4 -> 1000L; else -> return Verdict.SAME }
            if (now - readAt >= wait) Verdict.READ else Verdict.LATER
        }
        if (v == Verdict.READ) { last = px; readAt = now; if (opened) bigAt = now }
        return v
    }
    fun reset() { last = null; bigAt = -10_000L }
}
