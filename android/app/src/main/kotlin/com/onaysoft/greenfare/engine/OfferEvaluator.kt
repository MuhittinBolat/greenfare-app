package com.onaysoft.greenfare.engine

import org.json.JSONArray
import org.json.JSONObject
import java.text.Normalizer

/** Teklifi sürücünün hedefleriyle karşılaştırır. Swift'teki OfferEvaluator ile aynı mantık. */
object OfferEvaluator {
    const val KM_PER_MILE = 1.609344

    fun evaluate(o: Offer, config: Config, weekday: Int, minute: Int): Evaluation {
        val (name, raw) = config.profile(weekday, minute)
        var rules = Rules().applying(raw)
        raw.optJSONObject("platforms")?.optJSONObject(o.platform)?.let { rules = rules.applying(it) }
        return evaluate(o, rules, config.costs, config.miles).also { it.profile = name }
    }

    fun evaluate(o: Offer, r: Rules, c: Costs, miles: Boolean): Evaluation {
        val e = Evaluation()
        val unit = if (miles) KM_PER_MILE else 1.0
        val dist = o.totalKm?.let { it / unit }
        val back = (o.tripKm ?: o.totalKm ?: 0.0) / unit * c.deadheadPct / 100
        val backMin = (o.tripMin ?: o.totalMin ?: 0.0) * c.deadheadPct / 100
        val effDist = dist?.let { it + back }
        val effMin = o.totalMin?.let { it + c.extraMin + backMin }
        e.tip = if (o.tipIncluded) 0.0 else o.fare * c.tipPct / 100
        e.cost = (effDist ?: 0.0) * c.perDist
        e.net = o.fare + e.tip - e.cost
        val gross = o.fare + e.tip
        if (effMin != null && effMin > 0) { e.grossHour = gross / effMin * 60; e.netHour = e.net / effMin * 60 }
        if (effDist != null && effDist > 0) { e.grossDist = gross / effDist; e.netDist = e.net / effDist }

        // Okuma şüpheli mi? Yanlış sayı göstermektense sürücüye "kontrol et" demek yeğdir.
        var doubt = o.partial
        val km = o.totalKm; val mins = o.totalMin
        if (km != null && mins != null && km / mins * 60 > 160) doubt = true
        e.grossHour?.let { if (r.hourGood > 0 && it > r.hourGood * 12) doubt = true }
        e.grossDist?.let { if (dist != null && r.distGood > 0 && dist > 1 && it > r.distGood * 12) doubt = true }
        if (doubt) {
            e.verdict = "unsure"; e.reasons = listOf("doubt")
            e.grossHour = null; e.grossDist = null; e.netHour = null; e.netDist = null   // Uçuk sayı kartta da geçmişte de görünmesin.
            return e
        }

        val hard = ArrayList<String>()
        val text = fold(o.cardText)
        if (r.minFare > 0 && gross < r.minFare) hard.add("lowFare")
        r.avoid.firstOrNull { it.isNotEmpty() && containsWord(text, fold(it)) }?.let { hard.add("avoid:$it") }
        o.pickupKm?.let { if (r.maxPickupDist > 0 && it / unit > r.maxPickupDist) hard.add("farPickup") }
        o.pickupMin?.let { if (r.maxPickupMin > 0 && it > r.maxPickupMin) hard.add("longPickup") }
        o.rating?.let { if (r.minRating > 0 && it < r.minRating) hard.add("lowRating") }
        mins?.let { if (r.maxTotalMin > 0 && it > r.maxTotalMin) hard.add("tooLong") }
        if (r.rejectMultiStop && o.multiStop) hard.add("multiStop")

        val levels = ArrayList<Int>(); val soft = ArrayList<String>()
        fun grade(v: Double?, good: Double, ok: Double, name: String) {
            if (v == null) { soft.add(if (name == "Hour") "noTime" else "noDist"); return }
            val l = if (v >= good - 1e-9) 2 else if (v >= ok - 1e-9) 1 else 0
            levels.add(l)
            if (l < 2) soft.add((if (l == 0) "low" else "mid") + name)
        }
        if (r.useHour) grade(if (r.net) e.netHour else e.grossHour, r.hourGood, r.hourOk, "Hour")
        if (r.useDist) grade(if (r.net) e.netDist else e.grossDist, r.distGood, r.distOk, "Dist")

        e.verdict = when {
            hard.isNotEmpty() -> "bad"
            levels.isEmpty() -> if (r.useHour || r.useDist) "unsure" else "good"
            else -> listOf("bad", "fair", "good")[if (r.matchAll) levels.min() else levels.max()]
        }
        val reasons = ArrayList(hard + if (e.verdict == "good") soft.filter { it.startsWith("no") } else soft)
        r.prefer.firstOrNull { it.isNotEmpty() && containsWord(text, fold(it)) }?.let { reasons.add("prefer:$it") }
        if (o.multiStop && "multiStop" !in reasons) reasons.add("stopsInfo")
        e.reasons = reasons
        return e
    }

    /** Büyük/küçük harf, aksan ve Türkçe İ/ı farkını yok sayar: "KADIKÖY" ile "Kadıköy", "Málaga" ile "malaga" aynıdır. */
    internal fun fold(s: String): String = Normalizer.normalize(s.lowercase(), Normalizer.Form.NFD).filter { Character.getType(it) != Character.NON_SPACING_MARK.toInt() }.replace('ı', 'i')

    /** "Oak" kelimesi "Oakland" içinde sayılmaz. */
    internal fun containsWord(text: String, word: String): Boolean {
        var i = text.indexOf(word)
        while (i >= 0) {
            val end = i + word.length
            if ((i == 0 || !text[i - 1].isLetter()) && (end == text.length || !text[end].isLetter())) return true
            i = text.indexOf(word, i + 1)
        }
        return false
    }

    private fun r(v: Double?): Any = v?.let { Math.round(it * 100) / 100.0 } ?: JSONObject.NULL

    /** Uygulamanın geçmişe yazdığı kayıt. Mesafeler ayarlardaki birimdedir. Swift'tekiyle aynı alanlar. */
    fun record(id: String, ts: Long, o: Offer, e: Evaluation, miles: Boolean, source: String, text: String): JSONObject {
        val u = if (miles) KM_PER_MILE else 1.0
        return JSONObject()
            .put("id", id).put("ts", ts).put("platform", o.platform).put("product", o.product ?: JSONObject.NULL).put("kind", o.kind)
            .put("currency", o.currency).put("fare", r(o.fare)).put("tip", r(e.tip))
            .put("pickupMin", r(o.pickupMin)).put("pickupDist", r(o.pickupKm?.let { it / u }))
            .put("tripMin", r(o.tripMin)).put("tripDist", r(o.tripKm?.let { it / u }))
            .put("totalMin", r(o.totalMin)).put("totalDist", r(o.totalKm?.let { it / u })).put("unit", if (miles) "mi" else "km")
            .put("rating", r(o.rating)).put("multiStop", o.multiStop)
            .put("pickup", o.pickup ?: JSONObject.NULL).put("drop", o.drop ?: JSONObject.NULL)
            .put("cost", r(e.cost)).put("net", r(e.net)).put("grossHour", r(e.grossHour)).put("grossDist", r(e.grossDist))
            .put("netHour", r(e.netHour)).put("netDist", r(e.netDist)).put("verdict", e.verdict)
            .put("reasons", JSONArray(e.reasons)).put("profile", e.profile).put("source", source).put("text", text.take(1500))
    }
}
