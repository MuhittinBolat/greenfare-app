package com.onaysoft.greenfare

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Rect
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import com.onaysoft.greenfare.engine.*
import org.json.JSONObject
import java.io.File
import java.util.Calendar
import java.util.UUID
import java.util.concurrent.Executor

/**
 * Okunan ekran metninden karara giden tek yol. Erişilebilirlik ve ekran yakalama aynı kapıdan girer.
 * Her şey "engine" iş parçacığında sırayla çalışır; yalnız kart ana iş parçacığında çizilir.
 */
@SuppressLint("StaticFieldLeak") // Yalnız uygulama bağlamı tutulur.
object Pipeline {
    private lateinit var app: Context
    lateinit var store: Store private set
    private lateinit var parser: OfferParser
    private lateinit var speaker: Speaker
    lateinit var hud: Hud private set
    private var tracker = OfferTracker()
    private val thread = HandlerThread("engine").apply { start() }
    val handler = Handler(thread.looper)
    val executor = Executor { handler.post(it) }
    val main = Handler(Looper.getMainLooper())

    /** Flutter açıksa yeni kayıt olduğunu haber verir. */
    @Volatile var onChange: (() -> Unit)? = null
    @Volatile var active = false; private set
    @Volatile var lastReadAt = 0L; private set
    @Volatile var lastOfferAt = 0L; private set
    /** Kart açılınca, kaydı isteyen kullanıcı için ekran görüntüsü alan işlev (erişilebilirlik yolunda). */
    @Volatile var screenshot: ((id: String) -> Unit)? = null
    private var readerLost = false
    private var misses = 0
    private var hudShownAt = 0L
    private var evaluated: Pair<Offer, Evaluation>? = null

    val supported: Set<String> get() = parser.supportedPackages

    @Synchronized fun init(c: Context) {
        if (::app.isInitialized) return
        app = c.applicationContext
        store = Store(app)
        parser = OfferParser(app.assets.open("patterns.json").bufferedReader().use { it.readText() })
        speaker = Speaker(app)
        hud = Hud(app)
        val nm = app.getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel("shift", app.getString(R.string.channel_shift), NotificationManager.IMPORTANCE_LOW))
        nm.createNotificationChannel(NotificationChannel("alert", app.getString(R.string.channel_alert), NotificationManager.IMPORTANCE_HIGH))
        if (store.shift != null) resume()   // Uygulama vardiya ortasında kapatılmış: kaldığı yerden sürer.
    }

    private val usesCapture get() = store.config.raw.optString("reader") == "capture"
    private fun s(key: String) = store.config.strings.optString(key)

    // Vardiya

    fun startShift() {
        if (store.shift == null) {
            store.shift = JSONObject().put("id", UUID.randomUUID().toString()).put("start", System.currentTimeMillis()).put("meters", 0.0)
        }
        resume()
    }

    private fun resume() {
        active = true; readerLost = false
        handler.post { tracker = OfferTracker(); speaker.prepare(store.config) }
        val mileage = store.config.raw.optBoolean("mileage", true) &&
            app.checkSelfPermission(android.Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
        var foreground = false
        if (mileage) foreground = try { app.startForegroundService(Intent(app, ShiftService::class.java)); true } catch (_: Exception) { false }
        // Arka planda konum hizmeti başlatılamadıysa kilometre sayılmaz ama okuma sürer; vardiya bildirimi yine görünür.
        if (!foreground) app.getSystemService(NotificationManager::class.java).notify(SHIFT_ID, shiftNotification())
        handler.removeCallbacks(watchdog); handler.postDelayed(watchdog, WATCH_MS)
    }

    fun stopShift() {
        active = false
        handler.removeCallbacks(watchdog)
        app.stopService(Intent(app, ShiftService::class.java))
        app.stopService(Intent(app, CaptureService::class.java))
        store.shift?.let { store.append("shift", it.put("end", System.currentTimeMillis())) }
        store.shift = null
        main.post { hud.hide() }
        speaker.stop()
        app.getSystemService(NotificationManager::class.java).apply { cancel(SHIFT_ID); cancel(ALERT_ID) }
        onChange?.invoke()
    }

    fun addMeters(total: Double) { store.shift?.let { store.shift = it.put("meters", total) } }

    fun shiftNotification(): Notification = Notification.Builder(app, "shift")
        .setSmallIcon(R.drawable.ic_stat).setContentTitle(app.getString(R.string.shift_on)).setOngoing(true)
        .setContentIntent(openApp())
        .addAction(Notification.Action.Builder(null, app.getString(R.string.end_shift),
            PendingIntent.getBroadcast(app, 1, Intent(app, StopReceiver::class.java), PendingIntent.FLAG_IMMUTABLE)).build())
        .build()

    private fun openApp() = PendingIntent.getActivity(app, 0, Intent(app, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)

    // Okuyucu denetimi: durduysa sürücü bunu hemen öğrenmeli, akşam boş geçmişe bakınca değil.

    private val watchdog = object : Runnable {
        override fun run() {
            if (!active) return
            val alive = if (usesCapture) CaptureService.running else OfferReaderService.running
            // Tek kopma sayılmaz: Android erişilebilirlik hizmetini kısa süre ayırıp geri bağlayabilir.
            misses = if (alive) 0 else misses + 1
            if (misses >= 2 && !readerLost) alertStopped()
            if (alive && readerLost) { readerLost = false; app.getSystemService(NotificationManager::class.java).cancel(ALERT_ID) }
            handler.postDelayed(this, WATCH_MS)
        }
    }

    fun alertStopped() {
        if (!active || readerLost) return
        readerLost = true
        val n = Notification.Builder(app, "alert").setSmallIcon(R.drawable.ic_stat).setContentTitle(s("stoppedTitle")).setContentText(s("stoppedBody"))
            .setContentIntent(openApp()).setAutoCancel(true).build()
        app.getSystemService(NotificationManager::class.java).notify(ALERT_ID, n)
        speaker.say(s("stoppedVoice"), store.config)
        onChange?.invoke()
    }

    // Okuma

    /** `package`: ekranın sahibi biliniyorsa paket adı. `heightsKnown` olmayan satırlarda ücret ilk tutardır. */
    fun onScreen(lines: List<TextLine>, pkg: String?, source: String, shot: (() -> Bitmap?)? = null) {
        if (!active) return
        val now = System.currentTimeMillis()
        lastReadAt = now
        val cal = Calendar.getInstance()
        val minute = cal.get(Calendar.HOUR_OF_DAY) * 60 + cal.get(Calendar.MINUTE)
        var offer = parser.parse(lines, pkg, minute)
        val config = store.config
        if (offer != null && offer.platform in config.disabled) offer = null
        val ev = tracker.feed(offer, offer == null && parser.isOnTrip(lines), now)
        when (ev) {
            is TrackerEvent.New, is TrackerEvent.Update -> {
                val o = tracker.currentOffer ?: return
                val weekday = (cal.get(Calendar.DAY_OF_WEEK) + 5) % 7 + 1
                val e = OfferEvaluator.evaluate(o, config, weekday, minute)
                evaluated = Pair(o, e)
                lastOfferAt = now
                val isNew = ev is TrackerEvent.New
                store.append(if (isNew) "offer" else "update", OfferEvaluator.record(ev.id, now, o, e, config.miles, source))
                showHud(o, e, config, now)
                if (isNew) { speaker.offer(e, config); if (config.raw.optBoolean("screenshots", false)) { 
                    // Metin, kart ekrana kayarken de okunabilir; görüntü için kartın yerine oturması beklenir.
                    if (shot != null) saveShot(ev.id, shot()) else handler.postDelayed({ screenshot?.invoke(ev.id) }, 700)
                } }
                onChange?.invoke()
            }
            is TrackerEvent.Again -> evaluated?.let { (o, e) -> showHud(o, e, config, now) }
            is TrackerEvent.Gone -> main.post { hud.hide() }
            is TrackerEvent.Accepted -> { store.append("accepted", JSONObject().put("id", ev.id)); onChange?.invoke() }
            null -> {}
        }
    }

    private fun showHud(o: Offer, e: Evaluation, config: Config, now: Long) {
        hudShownAt = now
        val capture = usesCapture
        main.post { hud.show(o, e, config, if (capture) null else OfferReaderService.instance) }
        val seconds = config.hud.optInt("seconds", 0)
        // Süre seçilmemişse kart teklifle birlikte kapanır; 60 saniye, okuma koparsa ekranda takılı kalmasın diyedir.
        handler.postDelayed({ if (hudShownAt == now) main.post { hud.hide() } }, (if (seconds > 0) seconds else 60) * 1000L)
    }

    /** Yeni ekran olayı gelmese de okuyucu yeniden bakmalı mı? */
    val watching: Boolean get() = tracker.needsMore(System.currentTimeMillis())

    /** Görüntüden okurken kendi kartımızın yazısı teklif sanılmasın. */
    fun hudBounds(): Rect? = hud.bounds

    fun saveShot(id: String, bmp: Bitmap?) {
        bmp ?: return
        try {
            store.shots.mkdirs()
            val f = File(store.shots, "$id.jpg")
            val w = 540; val scaled = Bitmap.createScaledBitmap(bmp, w, bmp.height * w / bmp.width, true)
            f.outputStream().use { scaled.compress(Bitmap.CompressFormat.JPEG, 70, it) }
            val max = store.config.raw.optInt("maxShots", 200)
            store.shots.listFiles()?.sortedByDescending { it.lastModified() }?.drop(max)?.forEach { it.delete() }
            store.append("shot", JSONObject().put("id", id).put("path", f.path)); onChange?.invoke()
        } catch (_: Exception) { /* Yer kalmadıysa görüntü kaydedilmez; teklif kaydı etkilenmez. */ }
    }

    const val SHIFT_ID = 1
    const val ALERT_ID = 2
    const val CAPTURE_ID = 3
    private const val WATCH_MS = 6_000L
}
