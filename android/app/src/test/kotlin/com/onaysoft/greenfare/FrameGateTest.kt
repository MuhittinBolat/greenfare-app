package com.onaysoft.greenfare

import com.onaysoft.greenfare.engine.FrameGate
import com.onaysoft.greenfare.engine.FrameGate.Verdict.*
import org.junit.Assert.assertEquals
import org.junit.Test

class FrameGateTest {
    private val a = IntArray(1152) { 100 }
    private fun change(n: Int, d: Int) = a.copyOf().also { for (i in 0 until n) it[i] += d }

    @Test fun kurallar() {
        val g = FrameGate()
        assertEquals(READ, g.decide(a, 10_000, false))
        assertEquals(SAME, g.decide(a, 20_000, false))
        assertEquals("kart açıldı: hemen", READ, g.decide(change(400, 90), 10_300, false))
        assertEquals(READ, g.decide(a, 10_600, false))
        assertEquals("harita kaydı: saniyede bir", LATER, g.decide(change(100, 40), 11_000, false))
        assertEquals(READ, g.decide(change(100, 40), 11_700, false))
        assertEquals(LATER, g.decide(change(100, 48), 12_000, true))
        assertEquals("teklif açıkken yazı değişti", READ, g.decide(change(100, 48), 12_200, true))
        assertEquals("teklif açıkken en küçük değişiklik", READ, g.decide(change(101, 48), 13_000, true))
        assertEquals("teklif yokken küçük kıpırtı", SAME, g.decide(change(102, 48), 20_000, false))
    }
}
