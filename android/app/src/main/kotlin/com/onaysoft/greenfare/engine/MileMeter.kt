package com.onaysoft.greenfare.engine

import kotlin.math.*

/** Vardiya boyunca kat edilen yol. Kaba konumları, park halindeki titremeyi ve sıçramaları saymaz. Swift'teki MileMeter ile aynı. */
class MileMeter(var meters: Double = 0.0) {
    private var lat = 0.0; private var lon = 0.0; private var at = 0L; private var has = false

    /** Yol eklendiyse true. */
    fun feed(la: Double, lo: Double, accuracy: Double, ts: Long): Boolean {
        if (accuracy < 0 || accuracy > 40) return false
        if (!has) { set(la, lo, ts); return false }
        val d = distance(lat, lon, la, lo)
        val dt = (ts - at) / 1000.0
        if (dt <= 0) return false
        if (d / dt > 60) { set(la, lo, ts); return false }          // 216 km/sa üstü: konum sıçraması
        if (d < max(10.0, accuracy)) return false                    // Eski nokta kalır; yavaş ilerleyiş birikince sayılır.
        meters += d; set(la, lo, ts)
        return true
    }

    private fun set(la: Double, lo: Double, ts: Long) { lat = la; lon = lo; at = ts; has = true }

    companion object {
        fun distance(a1: Double, o1: Double, a2: Double, o2: Double): Double {
            val r = PI / 180
            val h = sin((a2 - a1) * r / 2).pow(2) + cos(a1 * r) * cos(a2 * r) * sin((o2 - o1) * r / 2).pow(2)
            return 2 * 6371000.0 * asin(min(1.0, sqrt(h)))
        }
    }
}
