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
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.IBinder
import android.os.SystemClock
import android.view.WindowManager
import com.onaysoft.greenfare.engine.TextLine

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
    private var scale = 1f
    private var lastLines: List<TextLine> = emptyList()

    override fun onBind(i: Intent?): IBinder? = null

    override fun onStartCommand(i: Intent?, flags: Int, startId: Int): Int {
        Pipeline.init(this)
        val n = Pipeline.shiftNotification()
        if (Build.VERSION.SDK_INT >= 29) startForeground(Pipeline.CAPTURE_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION) else startForeground(Pipeline.CAPTURE_ID, n)
        val code = i?.getIntExtra("code", Activity.RESULT_CANCELED) ?: Activity.RESULT_CANCELED
        @Suppress("DEPRECATION") val data = i?.getParcelableExtra<Intent>("data")
        if (code != Activity.RESULT_OK || data == null) { stopSelf(); return START_NOT_STICKY }
        val p = getSystemService(MediaProjectionManager::class.java).getMediaProjection(code, data)
        if (p == null) { stopSelf(); return START_NOT_STICKY }
        projection = p
        p.registerCallback(object : MediaProjection.Callback() {
            override fun onStop() { running = false; Pipeline.alertStopped(); stopSelf() }
            override fun onCapturedContentResize(w: Int, h: Int) { resize(w, h) }
        }, Pipeline.handler)
        val (w, h) = screen()
        val r = makeReader(w, h)
        display = p.createVirtualDisplay("greenfare", r.width, r.height, resources.displayMetrics.densityDpi,
            DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, r.surface, null, Pipeline.handler)
        running = true
        Pipeline.handler.postDelayed(poll, POLL_MS)
        return START_NOT_STICKY
    }

    private fun screen(): Pair<Int, Int> {
        val wm = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        if (Build.VERSION.SDK_INT >= 30) return wm.maximumWindowMetrics.bounds.let { Pair(it.width(), it.height()) }
        val m = android.util.DisplayMetrics()
        @Suppress("DEPRECATION") wm.defaultDisplay.getRealMetrics(m)
        return Pair(m.widthPixels, m.heightPixels)
    }

    /** Uzun kenar 1600 noktayı geçmez: yazı okunur kalır, bellek ve pil harcaması düşer. */
    private fun makeReader(w: Int, h: Int): ImageReader {
        scale = minOf(1f, 1600f / maxOf(w, h))
        val r = ImageReader.newInstance((w * scale).toInt(), (h * scale).toInt(), PixelFormat.RGBA_8888, 2)
        r.setOnImageAvailableListener({ onFrame(it) }, Pipeline.handler)
        reader?.close(); reader = r
        return r
    }

    private fun resize(w: Int, h: Int) {
        if (w <= 0 || h <= 0) return
        val r = makeReader(w, h)
        display?.resize(r.width, r.height, resources.displayMetrics.densityDpi); display?.surface = r.surface
        ocr.reset()
    }

    private fun onFrame(r: ImageReader) {
        val img = try { r.acquireLatestImage() } catch (_: Exception) { null } ?: return
        try {
            val now = SystemClock.uptimeMillis()
            if (!Pipeline.active || ocr.busy || now - lastAt < FRAME_MS) return
            lastAt = now
            val plane = img.planes[0]
            val stride = plane.rowStride / plane.pixelStride
            val full = Bitmap.createBitmap(stride, img.height, Bitmap.Config.ARGB_8888)
            full.copyPixelsFromBuffer(plane.buffer)
            val b = if (stride == img.width) full else Bitmap.createBitmap(full, 0, 0, img.width, img.height)
            if (!ocr.changed(b)) return
            ocr.read(b, scale, Pipeline.hudBounds()) { lastLines = it; Pipeline.onScreen(it, null, "image") { b } }
        } finally { img.close() }
    }

    /** Ekran hiç değişmezse kare gelmez; son okunan metin yinelenir ki açık teklif "kapandı" sayılmasın. */
    private val poll = object : Runnable {
        override fun run() {
            if (!running) return
            if (!ocr.busy) Pipeline.onScreen(lastLines, null, "image")
            Pipeline.handler.postDelayed(this, POLL_MS)
        }
    }

    override fun onDestroy() {
        running = false
        Pipeline.handler.removeCallbacks(poll)
        display?.release(); reader?.close(); projection?.stop()
        super.onDestroy()
    }

    companion object {
        @Volatile var running = false; private set
        private const val FRAME_MS = 350L
        private const val POLL_MS = 500L
    }
}
