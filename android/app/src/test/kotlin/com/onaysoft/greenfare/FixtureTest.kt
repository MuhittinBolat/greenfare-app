package com.onaysoft.greenfare

import com.onaysoft.greenfare.engine.*
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.io.File

/** iPhone motoruyla aynı kartlar (engine/fixtures): iki motor ayrışırsa biri burada kırılır. */
class FixtureTest {
    private val engine = File("../../engine")
    private val parser = OfferParser(File(engine, "shared/patterns.json").readText())
    private fun load(n: String) = JSONArray(File(engine, "fixtures/$n.json").readText()).let { a -> (0 until a.length()).map { a.getJSONObject(it) } }
    private fun JSONObject.lines(hs: JSONArray? = null) = getJSONArray("lines").let { a -> (0 until a.length()).map { TextLine(a.getString(it), hs?.getDouble(it) ?: 0.0) } }

    @Test fun cards() {
        for (c in load("cards")) {
            val name = c.getString("name")
            val o = parser.parse(c.lines(c.optJSONArray("heights")), if (c.isNull("source")) null else c.getString("source"), c.getInt("minuteOfDay"))
            if (c.isNull("expect")) { assertNull("$name: $o", o); continue }
            assertNotNull("$name: teklif okunamadı", o); o!!
            val x = c.getJSONObject("expect")
            for (k in x.keys()) {
                if (k == "hides") { assertTrue("$name · kart dışı yazı saklandı: ${o.ownText}", x.getString(k) !in o.ownText); continue }
                val got: Any? = when (k) {
                    "platform" -> o.platform; "product" -> o.product; "kind" -> o.kind; "currency" -> o.currency
                    "pickup" -> o.pickup; "drop" -> o.drop; "multiStop" -> o.multiStop; "tipIncluded" -> o.tipIncluded
                    "partial" -> o.partial; "fare" -> o.fare; "rating" -> o.rating; "pickupMin" -> o.pickupMin; "totalMin" -> o.totalMin
                    "pickupKm" -> o.pickupKm; "totalKm" -> o.totalKm
                    "pickupMi" -> o.pickupKm?.div(1.609344); "totalMi" -> o.totalKm?.div(1.609344)
                    else -> throw AssertionError("bilinmeyen alan $k")
                }
                if (x.isNull(k)) assertNull("$name · $k", got)
                else if (got is Double) assertEquals("$name · $k", x.getDouble(k), got, 0.01)
                else assertEquals("$name · $k", x.get(k), got)
            }
        }
    }

    @Test fun verdicts() {
        for (c in load("verdicts")) {
            val name = c.getString("name")
            val o = parser.parse(c.lines()) ?: throw AssertionError(name)
            val e = OfferEvaluator.evaluate(o, Config(c.getJSONObject("config")), c.getInt("weekday"), c.getInt("minute"))
            assertEquals(name, c.getString("verdict"), e.verdict)
            assertEquals(name, c.getJSONArray("reasons").let { a -> (0 until a.length()).map { a.getString(it) } }, e.reasons)
            mapOf("net" to e.net, "netHour" to e.netHour, "netDist" to e.netDist, "cost" to e.cost, "tip" to e.tip, "grossDist" to e.grossDist)
                .forEach { (k, v) -> if (c.has(k)) assertEquals("$name · $k", c.getDouble(k), v ?: -1.0, 0.01) }
            if (c.has("profile")) assertEquals(name, c.getString("profile"), e.profile)
        }
    }

    @Test fun sequences() {
        for (c in load("sequences")) {
            val t = OfferTracker()
            val steps = c.getJSONArray("steps")
            for (i in 0 until steps.length()) {
                val s = steps.getJSONObject(i); val lines = s.lines()
                val n = when (t.feed(parser.parse(lines), parser.isOnTrip(lines, s.optString("source").ifEmpty { null }), s.getLong("t"))) {
                    is TrackerEvent.New -> "new"; is TrackerEvent.Update -> "update"; is TrackerEvent.Again -> "again"
                    is TrackerEvent.Gone -> "gone"; is TrackerEvent.Accepted -> "accepted"; null -> null
                }
                assertEquals("${c.getString("name")} @${s.getLong("t")}", if (s.isNull("event")) null else s.getString("event"), n)
            }
        }
    }

    /** Uygulamadaki örnek teklifler (Flutter üretir) kullanıcının hedefine göre gerçekten iyi ve kötü çıkmalı. */
    @Test fun practice() {
        for (c in load("practice")) {
            val o = parser.parse(c.lines(), "com.ubercab.driver") ?: throw AssertionError(c.getString("name"))
            val e = OfferEvaluator.evaluate(o, Config(c.getJSONObject("config")), 5, 720)
            assertEquals("${c.getString("name")} ${c.getJSONArray("lines")} ${e.reasons}", c.getString("verdict"), e.verdict)
        }
    }

    /** Kart ücretin üstünü kapatsa da aynı yol ve kabul düğmesi duruyorsa teklif sürüyor sayılır. */
    @Test fun still() {
        fun l(vararg s: String) = s.map { TextLine(it) }
        val o = parser.parse(l("UberX", "$20.00", "4 min (1.0 mi)", "Oak Ave", "20 min (9.0 mi)", "Airport Rd", "Accept"))!!
        assertTrue(parser.isStill(l("UberX", "4 min (1.0 mi)", "Oak Ave", "20 min (9.0 mi)", "Accept"), o))
        assertFalse("düğme yok", parser.isStill(l("4 min (1.0 mi)", "Oak Ave"), o))
        assertFalse("başka teklif", parser.isStill(l("UberX", "7 min (2.0 mi)", "Elm St", "11 min (3.0 mi)", "Accept"), o))
    }

    @Test fun words() {
        for ((a, b) in listOf("KADIKÖY İSTASYON" to "kadıköy", "Kadıköy istasyonu Istasyon" to "İSTASYON", "Calle Málaga" to "malaga", "Łódź" to "łódź"))
            assertTrue("$a · $b", OfferEvaluator.containsWord(OfferEvaluator.fold(a), OfferEvaluator.fold(b)))
        assertFalse(OfferEvaluator.containsWord(OfferEvaluator.fold("Oakland Ave"), OfferEvaluator.fold("Oak")))
    }

    @Test fun mileage() {
        val m = MileMeter()
        var lat = 40.0
        for (i in 0..100) { m.feed(lat, -75.0, 5.0, i * 1000L); lat += 0.0001 }   // ~11,1 m/sn düz yol
        assertEquals(1112.0, m.meters, 25.0)
        val still = MileMeter()
        for (i in 0..200) still.feed(40.0 + (i % 3) * 0.00002, -75.0, 12.0, i * 1000L)   // Park halinde titreme mil yazmaz
        assertEquals(0.0, still.meters, 1.0)
        val jump = MileMeter()
        jump.feed(40.0, -75.0, 5.0, 0); jump.feed(41.0, -75.0, 5.0, 1000)   // Işınlanma sayılmaz
        assertEquals(0.0, jump.meters, 1.0)
    }
}
