package com.onaysoft.greenfare.engine

import org.json.JSONObject
import java.util.regex.Matcher
import java.util.regex.Pattern
import kotlin.math.max
import kotlin.math.min

/**
 * Ekran metninden teklif çıkarır. Swift'teki OfferParser ile birebir aynı mantık:
 * ikisi de engine/patterns.json'u kullanır ve engine/fixtures'taki kartlarla denenir.
 */
class OfferParser(patterns: String) {
    private class Tag(val re: Pattern, val platform: String, val kind: String)
    private class Leg(val min: Double, val km: Double, val role: String, val line: Int, val paren: Boolean)
    private class Fare(val line: Int, val value: Double, val currency: String, val height: Double)

    private val re = HashMap<String, Pattern>()
    private val products: List<Tag>
    private val hints: List<Tag>
    private val packages = HashMap<String, String>()
    private val labels = HashMap<String, String>()
    private val deliveryPlatforms: Set<String>
    private val leg: Pattern
    private val legRev: Pattern

    init {
        val o = JSONObject(patterns)
        for (k in o.keys()) (o.get(k) as? String)?.let { re[k] = rx(it) }
        fun tags(k: String) = o.getJSONArray(k).objects().map { Tag(rx(it.getString("re")), it.getString("platform"), it.getString("kind")) }
        products = tags("products"); hints = tags("hints")
        val p = o.getJSONObject("packages")
        for (k in p.keys()) packages[k] = p.getString(k)
        val n = o.getJSONObject("labels")
        for (k in n.keys()) labels[k] = n.getString(k)
        deliveryPlatforms = o.getJSONArray("deliveryPlatforms").strings().toSet()
        val du = o.getString("duration"); val di = o.getString("distance")
        leg = rx(du + o.getString("legSeparator") + di)
        legRev = rx(di + o.getString("legSeparatorReversed") + du)
    }

    val supportedPackages: Set<String> get() = packages.keys

    private fun find(p: Pattern, s: String): Matcher? = p.matcher(s).takeIf { it.find() }
    private fun find(key: String, s: String): Matcher? = find(re.getValue(key), s)
    private fun has(key: String, s: String) = find(key, s) != null
    private fun full(key: String, s: String): Boolean = find(key, s)?.let { it.start() == 0 && it.end() == s.length } ?: false

    /** Ayrı düşmüş parçaları birleştirir: "5.7" + "miles", "4 min" + "(0.5 mi)". */
    private fun merge(input: List<TextLine>): List<TextLine> {
        val out = ArrayList<TextLine>()
        var i = 0
        while (i < input.size) {
            var l = input[i]
            if (i + 1 < input.size) {
                val n = input[i + 1].text
                if (full("numberOnly", l.text) && full("unitOnly", n)) {
                    l = l.copy(text = l.text + " " + n); i++
                } else if (full("duration", l.text.trim('(', ')', ' ')) && (find("distance", n)?.start() ?: 99) <= 1) {
                    l = l.copy(text = l.text + " " + n); i++
                }
            }
            out.add(l); i++
        }
        return out
    }

    private fun minutes(h: String?, m1: String?, m2: String?) = (h?.toDoubleOrNull() ?: 0.0) * 60 + ((m1 ?: m2)?.toDoubleOrNull() ?: 0.0)

    private fun km(n: String?, unit: String?): Double? {
        val u = unit?.lowercase() ?: return null
        n ?: return null
        val small = u == "m" || u.startsWith("met") || u == "ft" || u == "feet"
        val v = (if (small) number(n) else n.replace(',', '.').toDoubleOrNull()) ?: return null
        if (u.startsWith("mi")) return v * 1.609344
        if (u == "ft" || u == "feet") return v * 0.0003048
        return if (small) v / 1000 else v
    }

    private fun findLeg(s: String): Pair<Double, Double>? {
        // "2.6 mi"nin noktası okunamazsa "26 mi" olur; bu süreye sığmayan yol onda birine iner.
        fun fit(t: Double, n: String?, d: Double) = Pair(t, if ((n ?: "").length >= 2 && n!!.all { it.isDigit() } && t > 0 && d / t * 60 > 145) d / 10 else d)
        find(leg, s)?.let { m -> km(m.group(4), m.group(5))?.let { return fit(minutes(m.group(1), m.group(2), m.group(3)), m.group(4), it) } }
        find(legRev, s)?.let { m -> km(m.group(1), m.group(2))?.let { return fit(minutes(m.group(3), m.group(4), m.group(5)), m.group(1), it) } }
        // Empower ikinci yolu "+48 min • 14.3 mi" diye yazar.
        return if ('+' in s) findLeg(s.replace('+', ' ')) else null
    }

    /** Uber bildirimi yolu "9 min (3.1 mi)", kartlar "9 min • 3.1 mi" diye yazar. İkisi aynı ekrandaysa iki ayrı teklif vardır. */
    private fun paren(s: String): Boolean = find(leg, s)?.group()?.contains('(') ?: false

    /** Ürün adı her karede biraz farklı okunur: "ii UberX", "uberx" → "UberX". */
    private fun label(s: String): String {
        val t = rxPrefix.matcher(s).replaceFirst("")
        val k = t.lowercase().filter { !it.isWhitespace() }
        return labels[k] ?: if ("rydayriderequest" in k) "Everyday Ride Request" else t
    }

    private fun money(s: String): Pair<Double, String>? {
        fun check(m: Matcher, num: String?, cur: String?): Pair<Double, String>? {
            if (!has("farePrefix", s.substring(0, m.start())) || has("fareSuffixBad", s.substring(m.end()))) return null
            val v = num?.let { number(it) } ?: return null
            return if (v > 0) Pair(v, symbol(cur ?: "$")) else null
        }
        find("money", s)?.let { return check(it, it.group(2), it.group(1)) }
        find("moneySuffix", s)?.let { return check(it, it.group(1), it.group(2)) }
        return null
    }

    /** Ücret okunamadı ama aynı teklifin yolu ve kabul düğmesi hâlâ ekranda mı? (Ör. kendi kartımız ücretin üstüne sürüklenmiş.) */
    fun isStill(raw: List<TextLine>, o: Offer): Boolean {
        val lines = merge(raw.map { TextLine(normalize(it.text), it.height) })
        if (lines.none { has("action", it.text) }) return false
        return lines.any { l ->
            val (m, d) = findLeg(l.text) ?: return@any false
            listOf(o.pickupMin to o.pickupKm, o.tripMin to o.tripKm, o.totalMin to o.totalKm).any { (a, b) -> a == m && b != null && kotlin.math.abs(b - d) < 0.01 }
        }
    }

    /** Teklif çıkmadı ama ekranda teklife benzer bir parça var: metin yolu eksik kalmış olabilir. */
    fun looksHalf(raw: List<TextLine>): Boolean = raw.any { val s = normalize(it.text); has("action", s) || (!has("legIgnore", s) && findLeg(s) != null) }

    /** Sürücü yolda mı? Ekranın sahibi bilinmiyorsa "Yol tarifi" gibi her uygulamada geçen sözler sayılmaz. */
    fun isOnTrip(lines: List<TextLine>, source: String? = null): Boolean {
        val known = source != null && source in packages
        return lines.any { val s = normalize(it.text); has("onTrip", s) || (known && has("onTripApp", s)) }
    }

    /** `source`: ön plandaki uygulamanın paket adı; bilinmiyorsa null. `minuteOfDay`: "Deliver by 6:45 PM" için. */
    fun parse(raw: List<TextLine>, source: String? = null, minuteOfDay: Int = 0): Offer? {
        val lines = merge(raw.map { TextLine(normalize(it.text), it.height) }.filter { it.text.isNotEmpty() })
        if (lines.any { has("notOffer", it.text) }) return null
        // Uber'in üstten inen bildirimi Empower kartının üstüne gelebilir: iki kart ayrı okunur, önce üstteki (yeni) olan.
        val h = lines.indexOfLast { has("cardHeader", it.text) }
        if (h > 0) {
            read(lines.subList(0, h), source, minuteOfDay)?.let { if (it.tripKm != null) return it }
            return read(lines.subList(h, lines.size), source, minuteOfDay)
        }
        return read(lines, source, minuteOfDay)
    }

    private fun read(lines: List<TextLine>, source: String?, minuteOfDay: Int): Offer? {
        val hasAction = lines.any { has("action", it.text) }

        val legs: List<Leg?> = lines.mapIndexed { i, l ->
            if (has("legIgnore", l.text)) return@mapIndexed null
            val (m, d) = findLeg(l.text) ?: return@mapIndexed null
            // "17 min - 12 mi" ve altında "Arrive by 12:08 AM": alttaki yol tarifidir.
            if (i + 1 < lines.size && has("arrival", lines[i + 1].text)) return@mapIndexed null
            val role = if (has("legTotal", l.text)) "total" else if (has("legPickup", l.text)) "pickup" else if (has("legTrip", l.text)) "trip" else ""
            Leg(m, d, role, i, paren(l.text))
        }

        val fares = lines.mapIndexedNotNull { i, l -> money(l.text)?.let { Fare(i, it.first, it.second, l.height) } }
        if (fares.isEmpty()) return null
        fun anyLeg(from: Int, to: Int) = (from until to).any { legs[it] != null }
        // Bu ücretten bir sonraki ücrete kadar olan satırlar bu karta aittir.
        fun blockEnd(k: Int): Int {
            for (n in fares.drop(k + 1)) {
                val nextEnd = fares.firstOrNull { it.line > n.line }?.line ?: lines.size
                if (anyLeg(n.line, nextEnd) && anyLeg(fares[k].line, n.line)) return n.line
            }
            return lines.size
        }
        var pick = max(0, fares.indexOfFirst { anyLeg(it.line, lines.size) })
        val tallest = fares.maxOf { it.height }
        val firstLeg = legs.indexOfFirst { it != null }
        val button = fares.indexOfFirst { has("action", lines[it.line].text) }
        val above = if (firstLeg >= 0) fares.indexOfLast { it.line <= firstLeg } else -1
        if (button >= 0) {
            pick = button   // "Accept $30.60": tutar düğmenin üstünde yazıyor.
        } else if (above >= 0) {
            // Ücret, ilk yolun hemen üstündeki tutardır; daha yukarıdaki günlük kazanç rozetidir. Kartın içinde birden çok tutar varsa ücret en iri yazılandır.
            pick = above
            for (k in fares.indices) if (fares[k].line < fares[above].line && fares[k].line >= fares[above].line - 3 && fares[k].height > fares[pick].height * 1.05) pick = k
        } else if (tallest > 0 && fares[pick].height < tallest * 0.95) {
            pick = fares.indexOfFirst { it.height >= tallest * 0.95 }
        }
        val f = fares[pick]
        var end = blockEnd(pick)
        var from = f.line; var to = end
        if (!anyLeg(from, to)) { from = 0; to = lines.size }   // Grubhub: mesafe ücretten önce yazılır.
        var cardLegs = legs.subList(from, to).filterNotNull()
        if (cardLegs.firstOrNull()?.paren == true) cardLegs = cardLegs.filter { it.paren }
        // Kart, son yoldan sonraki kabul düğmesinde biter; altındaki harita ve başka uygulamanın yazıları karta karışmaz.
        val after = max(cardLegs.lastOrNull()?.line ?: 0, f.line)
        (after until to).firstOrNull { has("action", lines[it].text) }?.let { to = it + 1; end = max(it + 1, f.line + 1) }
        val block = lines.subList(from, to)

        val o = Offer(fare = f.value, currency = f.currency)
        val cardText = block.joinToString("\n") { it.text }
        o.cardText = cardText

        // Uygulama ve ürün
        var tag: Tag? = null
        // Küçük harfli "lyft", ekranda duran Lyft balonudur; kartın kendi adı değildir.
        val near = ((if (from < f.line) 0 else max(0, f.line - 4)) until end).filter { it >= f.line || lines[it].text != "lyft" }.map { lines[it] }
        for (l in near) {
            val t = products.firstOrNull { find(it.re, l.text) != null } ?: continue
            tag = t; o.product = label(l.text)
            break
        }
        val whole = near.joinToString("\n") { it.text }
        val hint = hints.firstOrNull { find(it.re, whole) != null }
        val pkg = source?.let { packages[it] }
        if (pkg != null) {
            o.platform = if (pkg == "uber" && (tag?.kind ?: "ride") != "ride") "uber_eats" else pkg
            if (tag?.platform == "uber" && pkg != "uber") tag = null   // "Comfort", "Black" başka uygulamalarda da var.
        } else {
            o.platform = tag?.platform ?: hint?.platform ?: "other"
        }
        o.kind = tag?.kind ?: (if (hint?.platform == o.platform) hint?.kind else null)
            ?: if (o.platform in deliveryPlatforms) "delivery" else "ride"

        // Uber, Lyft ve Empower yolculuk kartında hep iki yol yazar: müşteriye gidiş ve yolculuk. Hiçbiri yoksa kart henüz yerine oturmamıştır.
        if (o.kind == "ride" && o.platform in setOf("uber", "lyft", "empower")) {
            if (cardLegs.isEmpty()) return null
            if (o.platform == "uber") cardLegs = cardLegs.take(2)
        }
        cardLegs.lastOrNull()?.let { l -> if (block.none { has("action", it.text) }) to = min(to, max(l.line + (if (cardLegs[0].paren) 2 else 5), f.line + 1)) }
        val first = (max(0, f.line - 4) until f.line).firstOrNull { label(lines[it].text) == o.product } ?: f.line
        // Ücret düğmedeyse kart ilk yolun birkaç satır üstünde başlar; ekranın tepesinden değil.
        val top = if (from < f.line) max(from, (cardLegs.firstOrNull()?.line ?: (f.line - 6)) - 4) else first
        o.ownText = lines.subList(top, to).joinToString("\n") { it.text }

        // Süre ve mesafe
        val total = cardLegs.firstOrNull { it.role == "total" }
        if (total != null) {
            o.totalMin = total.min; o.totalKm = total.km
        } else if (cardLegs.size >= 2) {
            val p = max(0, cardLegs.indexOfFirst { it.role == "pickup" })
            val rest = cardLegs.filterIndexed { i, _ -> i != p }
            o.pickupMin = cardLegs[p].min; o.pickupKm = cardLegs[p].km
            o.tripMin = rest.sumOf { it.min }; o.tripKm = rest.sumOf { it.km }
            o.totalMin = o.pickupMin!! + o.tripMin!!; o.totalKm = o.pickupKm!! + o.tripKm!!
        } else if (cardLegs.size == 1) {
            val l = cardLegs[0]
            if (l.role == "pickup") { o.pickupMin = l.min; o.pickupKm = l.km }
            // Lyft'in bildirimi yalnız yolculuğu yazar; aynı ekranda tam okunan başka teklif varsa o gösterilir.
            if (l.role == "trip" && o.kind == "ride" && end < lines.size) read(lines.subList(l.line + 1, lines.size), source, minuteOfDay)?.let { if (!it.partial) return it }
            o.partial = l.role == "pickup" || o.kind == "ride"   // Yolculuk kartında iki yol yazar; biri okunamadıysa hesap eksiktir.
            o.totalMin = l.min; o.totalKm = l.km
        } else {
            for (l in block) {
                if (has("legIgnore", l.text)) continue
                if (o.totalKm == null) find("distance", l.text)?.let { if (it.group(2)?.lowercase() != "m") o.totalKm = km(it.group(1), it.group(2)) }
                if (o.totalMin == null) find("duration", l.text)?.let { o.totalMin = minutes(it.group(1), it.group(2), it.group(3)) }
            }
        }
        if (o.totalMin == null) find("deliverBy", cardText)?.let { m ->
            val h = m.group(1)!!.toInt(); val mi = m.group(2)!!.toInt()
            var t = h * 60 + mi
            m.group(3)?.lowercase()?.let { t = (h % 12) * 60 + mi + (if (it.startsWith("p")) 720 else 0) }
            var diff = t - minuteOfDay
            if (diff < 0) diff += 1440
            if (diff in 1..180) o.totalMin = diff.toDouble()
        }
        if (o.totalMin == 0.0) o.totalMin = null
        if (o.totalKm == 0.0) o.totalKm = null
        if (o.totalMin == null && o.totalKm == null) return null
        // Kabul düğmesi okunamadıysa ancak kart başka her yönüyle belliyse kabul et; geçmiş ve özet ekranları böyle elenir.
        if (!hasAction && !(cardLegs.size >= 2 && o.product != null)) return null

        // Puan, durak, bayraklar
        if (o.kind == "ride") for (l in near) {
            val m = find("rating", l.text)
            if (m != null) { o.rating = number(m.group(1) ?: m.group(2)!!); break }
            val n = find("ratingLine", l.text)
            if (n != null) { o.rating = number(n.group(1)!!); break }
        }
        find("stopsCount", cardText)?.let { o.stops = it.group(1)?.toIntOrNull() ?: 0 }
        find("ordersCount", whole)?.let { o.orders = max(1, (it.group(1) ?: it.group(2))?.toIntOrNull() ?: 1) }
        o.multiStop = has("stopsMultiple", cardText) || o.orders > 1 || o.stops >= (if (o.kind == "ride") 1 else 3)
        o.shared = has("shared", whole); o.reserved = has("reserved", whole)
        o.tipIncluded = has("tipIncluded", whole)

        // Adresler
        /** Empower adresin başını yolun soluna yazar; metin tanıma ikisini tek satırda da ayrı satırlarda da verebilir. */
        fun head(i: Int): String? = find("addressInline", lines[i].text)?.group(1)
            ?: if (i >= 2 && has("stopHeader", lines[i - 2].text) && legs[i - 1] == null) lines[i - 1].text else null
        fun address(i: Int, e: Int): String? {
            val parts = arrayListOf<String>()
            head(i)?.let { parts.add(it) }
            for (l in lines.subList(min(i + 1, e), e)) {
                if (has("meta", l.text) || has("action", l.text) || money(l.text) != null || l.text.none { it.isLetter() }) {
                    if (parts.isEmpty()) continue else break
                }
                parts.add(l.text)
                if (parts.size == 2) break
            }
            return if (parts.isEmpty()) null else parts.joinToString(" ")
        }
        if (cardLegs.size >= 2) {
            o.pickup = address(cardLegs[0].line, cardLegs[1].line)
            o.drop = address(cardLegs.last().line, max(cardLegs.last().line + 1, to))
        } else if (cardLegs.size == 1) {
            o.pickup = address(cardLegs[0].line, max(cardLegs[0].line + 1, to))
        }
        return o
    }

    companion object {
        private fun rx(s: String): Pattern = Pattern.compile(s, Pattern.CASE_INSENSITIVE or Pattern.UNICODE_CASE)

        /** Son ayırıcıdan sonra 3 hane varsa binlik ayırıcıdır ("1.234"), yoksa ondalıktır ("12,45"). */
        internal fun number(s: String): Double? {
            val i = s.indexOfLast { it == '.' || it == ',' }
            if (i < 0) return s.toDoubleOrNull()
            val tail = s.substring(i + 1); val head = s.substring(0, i).filter { it.isDigit() }
            return (if (tail.length == 3) head + tail else "$head.$tail").toDoubleOrNull()
        }

        /** "zł", "kr", "lei" küçük harfle, "US$" ve "CHF" büyük harfle yazılır. */
        internal fun symbol(s: String): String = s.lowercase().trimEnd('.').let { if (it in setOf("zł", "kr", "lei")) it else s.uppercase() }

        private const val ODD = "АВСЕНКМОРТХасеорх\u00A0\u202F\u2009\u2007·●∙‧⋅\uFFFE\uFFFD"
        private const val OK = "ABCEHKMOPTXaceopx    •••••••"
        private val rxDollar = Pattern.compile("Ş(?=\\s?\\d)")
        private val rxMile = rx("(\\d)\\s*(?:ml|rni|mı|m1)(?![a-z])")
        /** Metre kesirli yazılmaz: "17.2 m", sonu okunamamış "17.2 mi"dir. */
        private val rxCutMile = rx("(?<![\\d.,$€£])(\\d{1,3}[.,]\\d{1,2})\\s*m(?![\\p{L}\\d])")
        /** Baştaki ince "1" okunamaz ya da harf sanılır: "hr 7 min", "l hr 7 min" → "1 hr 7 min". */
        private val rxCutHour = rx("^[^\\p{L}\\d]*(?:[il|]\\s*)?hr\\s+(?=\\d{1,2}\\s*min)")
        private val rxPrefix = Pattern.compile("^[il&+]{1,3}\\s")
        private val rxJunk = Pattern.compile("^[^\\p{L}\\p{N}$£€₺₹+\\-−★⭐☆*(]+")
        private val rxSpace = Pattern.compile("\\s+")

        internal fun normalize(s: String): String {
            val sb = StringBuilder(s.length)
            for (c in s) { val i = ODD.indexOf(c); sb.append(if (i >= 0) OK[i] else c) }
            var t = rxDollar.matcher(sb).replaceAll("\\$")
            t = rxMile.matcher(t).replaceAll("$1 mi")
            t = rxCutMile.matcher(t).replaceAll("$1 mi")
            t = rxCutHour.matcher(t).replaceAll("1 hr ")
            t = rxJunk.matcher(t).replaceAll("")
            return rxSpace.matcher(t).replaceAll(" ").trim()
        }
    }
}
