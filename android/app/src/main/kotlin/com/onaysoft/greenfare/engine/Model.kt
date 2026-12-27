package com.onaysoft.greenfare.engine

import org.json.JSONArray
import org.json.JSONObject

/** Ekrandan okunan tek satır. `height` yalnız metin tanımada bilinir (kartın en büyük yazısı ücrettir). */
data class TextLine(val text: String, val height: Double = 0.0)

data class Offer(
    var platform: String = "other",
    var product: String? = null,
    var kind: String = "ride",
    var currency: String = "$",
    var fare: Double = 0.0,
    var pickupMin: Double? = null,
    var pickupKm: Double? = null,
    var tripMin: Double? = null,
    var tripKm: Double? = null,
    var totalMin: Double? = null,
    var totalKm: Double? = null,
    var rating: Double? = null,
    var stops: Int = 0,
    var orders: Int = 1,
    var multiStop: Boolean = false,
    var shared: Boolean = false,
    var reserved: Boolean = false,
    var tipIncluded: Boolean = false,
    var pickup: String? = null,
    var drop: String? = null,
    /** Yalnız alış mesafesi okunabildi; yolculuğun kendisi bilinmiyor. */
    var partial: Boolean = false,
    /** Karta ait bütün metin: istenmeyen/istenen bölge kelimeleri burada aranır. */
    var cardText: String = "",
    /** Geçmişe yazılan metin: yalnız teklif kartı. Ekranın geri kalanı (mesajlar, harita) saklanmaz. */
    var ownText: String = "",
) {
    val completeness: Int
        get() = (if (totalMin != null) 2 else 0) + (if (totalKm != null) 2 else 0) + (if (!partial) 1 else 0) +
            (if (rating != null) 1 else 0) + (if (pickup != null) 1 else 0) + (if (drop != null) 1 else 0) + (if (platform != "other") 1 else 0)
}

data class Rules(
    val hourGood: Double = 25.0, val hourOk: Double = 18.0, val distGood: Double = 1.5, val distOk: Double = 1.0,
    val useHour: Boolean = true, val useDist: Boolean = true, val net: Boolean = true, val matchAll: Boolean = true,
    val minFare: Double = 0.0, val maxPickupDist: Double = 0.0, val maxPickupMin: Double = 0.0,
    val maxTotalMin: Double = 0.0, val minRating: Double = 0.0, val rejectMultiStop: Boolean = false,
    val avoid: List<String> = emptyList(), val prefer: List<String> = emptyList(),
) {
    /** Sözlükteki alanları mevcut değerlerin üstüne yazar (uygulama başına farklı hedef de böyle uygulanır). */
    fun applying(d: JSONObject) = Rules(
        d.optDouble("hourGood", hourGood), d.optDouble("hourOk", hourOk),
        d.optDouble("distGood", distGood), d.optDouble("distOk", distOk),
        d.optBoolean("useHour", useHour), d.optBoolean("useDist", useDist),
        d.optBoolean("net", net), d.optBoolean("matchAll", matchAll),
        d.optDouble("minFare", minFare), d.optDouble("maxPickupDist", maxPickupDist), d.optDouble("maxPickupMin", maxPickupMin),
        d.optDouble("maxTotalMin", maxTotalMin), d.optDouble("minRating", minRating), d.optBoolean("rejectMultiStop", rejectMultiStop),
        d.optJSONArray("avoid")?.strings() ?: avoid, d.optJSONArray("prefer")?.strings() ?: prefer,
    )
}

data class Costs(val perDist: Double = 0.0, val extraMin: Double = 0.0, val deadheadPct: Double = 0.0, val tipPct: Double = 0.0) {
    constructor(d: JSONObject) : this(
        d.optDouble("perDist", 0.0), d.optDouble("extraMin", 0.0), d.optDouble("deadheadPct", 0.0), d.optDouble("tipPct", 0.0),
    )
}

data class Evaluation(
    var verdict: String = "unsure",
    var reasons: List<String> = emptyList(),
    var profile: String = "",
    var tip: Double = 0.0, var cost: Double = 0.0, var net: Double = 0.0,
    var grossHour: Double? = null, var grossDist: Double? = null, var netHour: Double? = null, var netDist: Double? = null,
)

internal fun JSONArray.strings(): List<String> = (0 until length()).map { getString(it) }
internal fun JSONArray.objects(): List<JSONObject> = (0 until length()).map { getJSONObject(it) }

/** Flutter tarafının yazdığı ayar dosyası. */
class Config(val raw: JSONObject) {
    val miles get() = raw.optString("unit", "mi") == "mi"
    val costs get() = Costs(raw.optJSONObject("costs") ?: JSONObject())
    val disabled get() = raw.optJSONArray("disabledPlatforms")?.strings() ?: emptyList()
    val hud get() = raw.optJSONObject("hud") ?: JSONObject()
    val voice get() = raw.optJSONObject("voice") ?: JSONObject()
    /** Karar nasıl duyulur: "chime" kısa ses, "voice" konuşma, "off" sessiz. */
    val soundMode: String get() = voice.optString("mode", "chime")
    val strings get() = raw.optJSONObject("strings") ?: JSONObject()

    /**
     * Saate bağlı profil açıksa o anın profili, değilse seçili profil.
     * weekday: 1 = pazartesi … 7 = pazar; minute: gece yarısından beri geçen dakika.
     */
    fun profile(weekday: Int, minute: Int): Pair<String, JSONObject> {
        val all = raw.optJSONArray("profiles")?.objects() ?: emptyList()
        fun out(p: JSONObject?) = Pair(p?.optString("name") ?: "", p?.optJSONObject("rules") ?: JSONObject())
        if (raw.optBoolean("autoProfile", false)) {
            for (p in all) {
                val s = p.optJSONObject("schedule") ?: continue
                val days = s.optJSONArray("days") ?: continue
                val d = (0 until days.length()).map { days.getInt(it) }
                val from = s.optInt("from", -1); val to = s.optInt("to", -1)
                if (from < 0 || to < 0) continue
                val prev = if (weekday == 1) 7 else weekday - 1
                val hit = if (from < to) weekday in d && minute >= from && minute < to
                else (weekday in d && minute >= from) || (prev in d && minute < to)
                if (hit) return out(p)
            }
        }
        val id = raw.optString("activeProfile")
        return out(all.firstOrNull { it.optString("id") == id } ?: all.firstOrNull())
    }
}
