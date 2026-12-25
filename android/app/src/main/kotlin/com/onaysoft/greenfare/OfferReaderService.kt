package com.onaysoft.greenfare

import android.accessibilityservice.AccessibilityService
import android.graphics.Bitmap
import android.graphics.Rect
import android.os.Build
import android.os.SystemClock
import android.view.Display
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import com.onaysoft.greenfare.engine.FrameGate
import com.onaysoft.greenfare.engine.TextLine

/**
 * Sürücü uygulamalarının ekran metnini okur. Yalnız res/xml/offer_reader.xml'deki uygulamalardan olay alır,
 * yalnız vardiya açıkken bakar ve hiçbir eylem yapmaz (performAction ve hareket gönderme kullanılmaz).
 */
class OfferReaderService : AccessibilityService() {
    private val ocr by lazy { Ocr() }
    private var lastPkg: String? = null
    private var lastShotAt = 0L
    private var scheduled = false
    private var lastLines: List<TextLine> = emptyList()
    /** Teklifi metin olarak veren uygulamalar. Bir kez görüldüyse o uygulamada görüntüye yalnız yarım kalan kartta bakılır. */
    private val textWorks = HashSet<String>()
    /** Sürücü uygulamasının pencerelerinin kapladığı alan; görüntünün yalnız bu parçası okunur ve saklanır. */
    private var area: Rect? = null

    override fun onServiceConnected() {
        Pipeline.init(this)
        instance = this
        Pipeline.screenshot = { id -> grab { b, _, _ -> Pipeline.saveShot(id, b) } }
    }

    override fun onAccessibilityEvent(e: AccessibilityEvent) {
        if (!on) return
        lastPkg = e.packageName?.toString() ?: lastPkg
        schedule(READ_MS)
    }

    /** Vardiya açık, bu okuma yolu seçili ve açıklama ekranında onay verilmiş. */
    private val on get() = Pipeline.active && !Pipeline.usesCapture && Pipeline.consented

    /** Olaylar saniyede onlarca gelebilir; okuma en çok 150 ms'de bir yapılır. */
    private fun schedule(delay: Long) {
        if (scheduled) return
        scheduled = true
        Pipeline.handler.postDelayed({ scheduled = false; read() }, delay)
    }

    private fun read() {
        if (!on || instance == null) return
        val seen = ArrayList<Triple<String, List<Pair<String, Rect>>, Rect>>()   // En üstteki pencere önce gelir.
        try {
            for (w in windows) {
                val root = w.root ?: continue
                val p = root.packageName?.toString() ?: continue
                if (p !in Pipeline.supported) continue
                val items = ArrayList<Pair<String, Rect>>(); collect(root, items, 0)
                seen.add(Triple(p, items, Rect().also { w.getBoundsInScreen(it) }))
            }
        } catch (_: Exception) { /* Ekran okurken değişti; bir sonraki olayda yeniden bakılır. */ }
        area = seen.map { it.third }.filter { !it.isEmpty }.reduceOrNull { a, b -> Rect(a).apply { union(b) } }
        // Kutu yüksekliği yazı boyu değildir, ücret seçiminde kullanılmaz.
        fun lines(items: List<Pair<String, Rect>>) = Ocr.order(items).map { TextLine(it.text) }

        // Pencereler ayrı ayrı okunur: bir uygulamanın teklifi başka uygulamanın ekranındaki tutarla karışmasın.
        val hit = seen.firstNotNullOfOrNull { (p, items, _) -> lines(items).takeIf { Pipeline.sees(it, p) }?.let { Pair(p, it) } }
        if (hit != null) {
            textWorks.add(hit.first)
            Pipeline.onScreen(hit.second, hit.first, "text")
        } else {
            val pkg = seen.firstOrNull { it.first == lastPkg }?.first ?: seen.firstOrNull()?.first
            val text = lines(seen.filter { it.first == pkg }.flatMap { it.second })
            if (pkg != null && Pipeline.sees(text, pkg)) { textWorks.add(pkg); Pipeline.onScreen(text, pkg, "text") }
            else fallback(pkg, text)
        }
        if (Pipeline.watching) schedule(POLL_MS)   // Kart kapanınca olay gelmeyebilir; teklif ekrandayken bakmayı sürdür.
    }

    /** Metinde teklif yok. Kart yarım okunduysa ya da bu uygulama teklifi hiç metin olarak vermediyse görüntüsüne bakılır. */
    private fun fallback(pkg: String?, text: List<TextLine>) {
        val half = Pipeline.looksHalf(text)
        if (pkg == null || Build.VERSION.SDK_INT < 30 || (pkg in textWorks && !half)) { Pipeline.onScreen(text, pkg, "text"); return }
        // Yoldayken ekran sürekli oynar; pil bitmesin diye seyrek bakılır.
        val gap = if (half || Pipeline.offerOpen) SHOT_MS else if (Pipeline.onTrip(text, pkg)) 5_000L else 2_000L
        if (canShoot(gap)) readImage(pkg) else schedule(POLL_MS)
        if (!Pipeline.offerOpen) Pipeline.onScreen(text, pkg, "text")   // Görüntüden okunan teklif açıkken eksik metin onu "kapandı" saymasın.
    }

    private fun collect(n: AccessibilityNodeInfo, out: ArrayList<Pair<String, Rect>>, depth: Int) {
        if (depth > 60 || out.size > 500 || !n.isVisibleToUser) return
        val kids = n.childCount
        val t = n.text?.toString()?.takeIf { it.isNotBlank() } ?: if (kids == 0) n.contentDescription?.toString() else null
        if (!t.isNullOrBlank()) {
            val r = Rect(); n.getBoundsInScreen(r)
            t.split('\n').filter { it.isNotBlank() }.forEachIndexed { i, s -> out.add(Pair(s, if (i == 0) r else Rect(r.left, r.top + i * 2, r.right, r.bottom + i * 2))) }
        }
        for (i in 0 until kids) n.getChild(i)?.let { collect(it, out, depth + 1) }
    }

    // Uygulama metnini erişilebilirliğe vermiyorsa ekran görüntüsünden okunur.

    private fun canShoot(gap: Long) = !ocr.busy && SystemClock.uptimeMillis() - lastShotAt >= gap

    private fun readImage(pkg: String?) = grab { b, scale, from ->
        when (ocr.gate(b, Pipeline.watching)) {
            FrameGate.Verdict.SAME -> { Pipeline.onScreen(lastLines, pkg, "image"); return@grab }
            FrameGate.Verdict.LATER -> { Pipeline.onScreen(lastLines, pkg, "image"); schedule(POLL_MS); return@grab }
            FrameGate.Verdict.READ -> {}
        }
        ocr.read(b, scale, Pipeline.hudBounds(), from) { lastLines = it; Pipeline.onScreen(it, pkg, "image"); if (Pipeline.watching) schedule(POLL_MS) }
    }

    /** Ekran görüntüsü alır; yalnız sürücü uygulamasının alanını, küçülterek verir. */
    private fun grab(done: (Bitmap, Float, Rect) -> Unit) {
        if (Build.VERSION.SDK_INT < 30) return
        lastShotAt = SystemClock.uptimeMillis()
        val want = area
        takeScreenshot(Display.DEFAULT_DISPLAY, Pipeline.executor, object : TakeScreenshotCallback {
            override fun onSuccess(r: ScreenshotResult) {
                val full = Bitmap.wrapHardwareBuffer(r.hardwareBuffer, r.colorSpace)?.copy(Bitmap.Config.ARGB_8888, false)
                r.hardwareBuffer.close()
                full ?: return
                val from = Rect(0, 0, full.width, full.height)
                if (want != null && !from.intersect(want)) return
                val part = if (from.width() == full.width && from.height() == full.height) full else Bitmap.createBitmap(full, from.left, from.top, from.width(), from.height())
                val scale = minOf(1f, Ocr.MAX_SIDE / maxOf(part.width, part.height))
                done(if (scale == 1f) part else Bitmap.createScaledBitmap(part, (part.width * scale).toInt(), (part.height * scale).toInt(), true), scale, from)
            }
            override fun onFailure(code: Int) { schedule(POLL_MS) }   // Sık istek ya da geçici hata: ekran kıpırdamasa da yeniden denenir.
        })
    }

    override fun onInterrupt() {}

    override fun onDestroy() {
        if (instance === this) { instance = null; Pipeline.screenshot = null }
        super.onDestroy()
    }

    companion object {
        @Volatile var instance: OfferReaderService? = null; private set
        val running get() = instance != null
        private const val READ_MS = 150L
        private const val POLL_MS = 500L
        private const val SHOT_MS = 1050L   // Android saniyede birden sık görüntüye izin vermez.
    }
}
