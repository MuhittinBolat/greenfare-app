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

    override fun onServiceConnected() {
        Pipeline.init(this)
        instance = this
        Pipeline.screenshot = { id -> grab { b -> Pipeline.saveShot(id, b) } }
    }

    override fun onAccessibilityEvent(e: AccessibilityEvent) {
        if (!Pipeline.active) return
        lastPkg = e.packageName?.toString() ?: lastPkg
        schedule(READ_MS)
    }

    /** Olaylar saniyede onlarca gelebilir; okuma en çok 150 ms'de bir yapılır. */
    private fun schedule(delay: Long) {
        if (scheduled) return
        scheduled = true
        Pipeline.handler.postDelayed({ scheduled = false; read() }, delay)
    }

    private fun read() {
        if (!Pipeline.active || instance == null) return
        var pkg: String? = null
        val items = ArrayList<Pair<String, Rect>>()
        try {
            for (w in windows) {
                val root = w.root ?: continue
                val p = root.packageName?.toString()
                if (p !in Pipeline.supported) continue
                if (pkg == null || p == lastPkg) pkg = p
                collect(root, items, 0)
            }
        } catch (_: Exception) { /* Ekran okurken değişti; bir sonraki olayda yeniden bakılır. */ }
        val lines = Ocr.order(items).map { TextLine(it.text) }   // Kutu yüksekliği yazı boyu değildir, ücret seçiminde kullanılmaz.
        val poor = pkg != null && lines.none { l -> l.text.any { it in "$£€₺" } }
        when {
            !poor || Build.VERSION.SDK_INT < 30 -> Pipeline.onScreen(lines, pkg, "text")
            canShoot() -> readImage(pkg)
            else -> schedule(POLL_MS)   // Görüntü sırası henüz gelmedi; boş metni "teklif kapandı" sayma.
        }
        if (Pipeline.watching) schedule(POLL_MS)   // Kart kapanınca olay gelmeyebilir; teklif ekrandayken bakmayı sürdür.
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

    private fun canShoot() = Build.VERSION.SDK_INT >= 30 && !ocr.busy && SystemClock.uptimeMillis() - lastShotAt > SHOT_MS

    private fun readImage(pkg: String?) = grab { b ->
        when (ocr.gate(b, Pipeline.watching)) {
            FrameGate.Verdict.SAME -> { Pipeline.onScreen(lastLines, pkg, "image"); return@grab }
            FrameGate.Verdict.LATER -> { Pipeline.onScreen(lastLines, pkg, "image"); schedule(POLL_MS); return@grab }
            FrameGate.Verdict.READ -> {}
        }
        ocr.read(b, 1f, Pipeline.hudBounds()) { lastLines = it; Pipeline.onScreen(it, pkg, "image") }
    }

    private fun grab(done: (Bitmap) -> Unit) {
        if (Build.VERSION.SDK_INT < 30) return
        lastShotAt = SystemClock.uptimeMillis()
        takeScreenshot(Display.DEFAULT_DISPLAY, Pipeline.executor, object : TakeScreenshotCallback {
            override fun onSuccess(r: ScreenshotResult) {
                val hw = Bitmap.wrapHardwareBuffer(r.hardwareBuffer, r.colorSpace)
                val b = hw?.copy(Bitmap.Config.ARGB_8888, false)
                r.hardwareBuffer.close()
                if (b != null) done(b)
            }
            override fun onFailure(code: Int) {}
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
        private const val SHOT_MS = 900L
    }
}
