package com.onaysoft.greenfare

import android.app.Activity
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.Image
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.IBinder
import android.os.SystemClock
import android.view.WindowManager
import com.onaysoft.greenfare.engine.FrameGate
import com.onaysoft.greenfare.engine.TextLine
import java.nio.ByteBuffer

/**
 * Erişilebilirlik kullanılamadığında (ör. Android 17 Gelişmiş Koruma) ekranı yakalayıp metin tanımayla okur.
 * Görüntü yalnız bellekte işlenir, kaydedilmez.
 */
class CaptureService : Service() {
    private var projection: MediaProjection? = null
    private var display: VirtualDisplay? = null
    private var reader: ImageReader? = null
    private val ocr by lazy { Ocr() }
    private var lastAt = 0L
    private var pending: Image? = null
    private var scale = 1f
    private var size = Pair(0, 0)
    private var lastLines: List<TextLine> = emptyList()

    override fun onBind(i: Intent?): IBinder? = null

    override fun onStartCommand(i: Intent?, flags: Int, startId: Int): Int {
        Pipeline.init(this)
        val n = Pipeline.shiftNotification()
        if (Build.VERSION.SDK_INT >= 29) startForeground(Pipeline.CAPTURE_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION) else startForeground(Pipeline.CAPTURE_ID, n)
        val code = i?.getIntExtra("code", Activity.RESULT_CANCELED) ?: Activity.RESULT_CANCELED
        @Suppress("DEPRECATION") val data = i?.getParcelableExtra<Intent>("data")
        if (code != Activity.RESULT_OK || data == null) { stopSelf(); return START_NOT_STICKY }
        Pipeline.handler.post { begin(code, data) }
        return START_NOT_STICKY
    }

    /** Kareler ve boyut bildirimi de aynı iş parçacığında gelir; kurulum bitmeden araya giremezler. */
    private fun begin(code: Int, data: Intent) {
        val p = try { getSystemService(MediaProjectionManager::class.java).getMediaProjection(code, data) } catch (_: Exception) { null }
        if (p == null) { stopSelf(); return }
        close()
        projection = p
        p.registerCallback(object : MediaProjection.Callback() {
            override fun onStop() { if (projection !== p) return; running = false; Pipeline.alertStopped(); stopSelf() }
            override fun onCapturedContentResize(w: Int, h: Int) { resize(w, h) }
        }, Pipeline.handler)
        val (w, h) = screen()
        val r = makeReader(w, h)
        try {
            display = p.createVirtualDisplay("greenfare", r.width, r.height, resources.displayMetrics.densityDpi,
                DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, r.surface, null, Pipeline.handler)
        } catch (_: Exception) { stopSelf(); return }
        getSystemService(DisplayManager::class.java).registerDisplayListener(rotation, Pipeline.handler)
        running = true
        Pipeline.handler.removeCallbacks(poll); Pipeline.handler.postDelayed(poll, POLL_MS)
        Pipeline.onChange?.invoke()
    }

    /** Android 14 öncesinde telefon yan çevrilince boyut bildirimi gelmez. */
    private val rotation = object : DisplayManager.DisplayListener {
        override fun onDisplayAdded(id: Int) {}
        override fun onDisplayRemoved(id: Int) {}
        override fun onDisplayChanged(id: Int) { if (Build.VERSION.SDK_INT < 34) screen().let { (w, h) -> resize(w, h) } }
    }

    private fun screen(): Pair<Int, Int> {
        val wm = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        if (Build.VERSION.SDK_INT >= 30) return wm.maximumWindowMetrics.bounds.let { Pair(it.width(), it.height()) }
        val m = android.util.DisplayMetrics()
        @Suppress("DEPRECATION") wm.defaultDisplay.getRealMetrics(m)
        return Pair(m.widthPixels, m.heightPixels)
    }

    private fun makeReader(w: Int, h: Int): ImageReader {
        size = Pair(w, h)
        scale = minOf(1f, Ocr.MAX_SIDE / maxOf(w, h))
        val r = ImageReader.newInstance((w * scale).toInt(), (h * scale).toInt(), PixelFormat.RGBA_8888, 3)
        r.setOnImageAvailableListener({ onFrame(it) }, Pipeline.handler)
        pending?.close(); pending = null
        reader?.close(); reader = r
        return r
    }

    private fun resize(w: Int, h: Int) {
        val d = display ?: return
        if (w <= 0 || h <= 0 || size == Pair(w, h)) return
        val old = reader; reader = null
        val r = makeReader(w, h)
        d.resize(r.width, r.height, resources.displayMetrics.densityDpi); d.surface = r.surface
        old?.close()
        ocr.reset()
    }

    /** Gelen son kare işlenene kadar tutulur: ekran bir anda değişip durursa başka kare gelmez, atlanan kare teklifin kendisi olabilir. */
    private fun onFrame(r: ImageReader) {
        val img = try { r.acquireLatestImage() } catch (_: Exception) { null } ?: return
        pending?.close(); pending = img
        process()
    }

    private val retry = Runnable { process() }

    private fun process() {
        Pipeline.handler.removeCallbacks(retry)
        val img = pending ?: return
        val wait = if (!Pipeline.active) -1 else if (ocr.busy) 100 else lastAt + FRAME_MS - SystemClock.uptimeMillis()
        if (wait > 0) { Pipeline.handler.postDelayed(retry, wait); return }
        pending = null
        try {
            if (!Pipeline.active) return
            if (Pipeline.ownScreen) { lastLines = emptyList(); ocr.reset(); return }   // Geçmişteki teklifler yeniden okunmasın.
            lastAt = SystemClock.uptimeMillis()
            val plane = img.planes[0]
            val stride = plane.rowStride / plane.pixelStride
            val full = Bitmap.createBitmap(stride, img.height, Bitmap.Config.ARGB_8888)
            // Aynı kareye ikinci kez bakılabilir; bazı telefonlarda da son satırın dolgusu eksik gelir.
            val need = plane.rowStride * img.height
            val buf = plane.buffer.also { it.rewind() }
            full.copyPixelsFromBuffer(if (buf.remaining() >= need) buf else ByteBuffer.allocate(need).put(buf).also { it.rewind() })
            val b = if (stride == img.width) full else Bitmap.createBitmap(full, 0, 0, img.width, img.height)
            when (ocr.gate(b, Pipeline.watching)) {
                FrameGate.Verdict.READ -> ocr.read(b, scale, Pipeline.hudBounds()) { lastLines = it; Pipeline.onScreen(it, null, "image", shot = { b }) }
                FrameGate.Verdict.LATER -> { pending = img; Pipeline.handler.postDelayed(retry, 200) }
                FrameGate.Verdict.SAME -> {}
            }
        } finally { if (pending !== img) img.close() }
    }

    /** Ekran hiç değişmezse kare gelmez; son okunan metin yinelenir ki açık teklif "kapandı" sayılmasın. */
    private val poll = object : Runnable {
        override fun run() {
            if (!running) return
            if (!ocr.busy) Pipeline.onScreen(lastLines, null, "image")
            Pipeline.handler.postDelayed(this, POLL_MS)
        }
    }

    private fun close() {
        Pipeline.handler.removeCallbacks(poll); Pipeline.handler.removeCallbacks(retry)
        getSystemService(DisplayManager::class.java).unregisterDisplayListener(rotation)
        pending?.close(); pending = null
        display?.release(); display = null
        reader?.close(); reader = null
        projection.also { projection = null }?.stop()
    }

    override fun onDestroy() {
        running = false
        Pipeline.handler.post { close() }
        super.onDestroy()
    }

    companion object {
        @Volatile var running = false; private set
        private const val FRAME_MS = 200L
        private const val POLL_MS = 500L
    }
}
