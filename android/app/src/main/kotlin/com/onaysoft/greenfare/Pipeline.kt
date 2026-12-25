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
        nm.createNotificationChannel(NotificationChannel("offer", app.getString(R.string.channel_offer), NotificationManager.IMPORTANCE_HIGH).apply { setSound(null, null) })
        if (store.shift != null) {
            // Kısa süre önce kapatılmışsa kaldığı yerden sürer. Telefon saatlerce kapalı kaldıysa vardiya son çalıştığı anda bitmiş sayılır.
            val last = store.alive
            if (last == 0L || System.currentTimeMillis() - last < RESUME_MS) resume() else closeShift(last)
        }
    }

    val usesCapture get() = store.config.raw.optString("reader") == "capture"
    /** Erişilebilirlikle okumaya kullanıcı açıklama ekranında onay verdi mi? */
    val consented get() = store.config.raw.optBoolean("consent", false)
    /** GreenFare'in kendi ekranı önde: yakalama yolunda geçmişteki teklifler yeniden okunmasın. */
    @Volatile var ownScreen = false
    private var movedAt = 0L
    private var reminded = false
    private var locationOn = false
    private fun s(key: String) = store.config.strings.optString(key)

    // Vardiya

    fun startShift() {
        if (store.shift == null) {
            store.shift = JSONObject().put("id", UUID.randomUUID().toString()).put("start", System.currentTimeMillis()).put("meters", 0.0)
        }
        resume()
    }

    private fun resume() {
        active = true; readerLost = false; misses = 0; reminded = false; movedAt = System.currentTimeMillis()
        store.alive = System.currentTimeMillis()
        handler.post { tracker = OfferTracker(); speaker.prepare(store.config) }
        locationOn = false
        applyConfig()
        if (!locationOn) showShift()
        handler.removeCallbacks(watchdog); handler.postDelayed(watchdog, WATCH_MS)
    }

    /** Vardiya içinde değişen ayarı ya da izni hemen uygular: konum açılıp kapanır, bırakılan okuma yolu durur. */
    fun applyConfig() {
        if (!active) return
        val want = store.config.raw.optBoolean("mileage", true) &&
            app.checkSelfPermission(android.Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
        if (want && !locationOn) {
            locationOn = try { app.startForegroundService(Intent(app, ShiftService::class.java)); true } catch (_: Exception) { false }
        } else if (!want && locationOn) {
            locationOn = false; app.stopService(Intent(app, ShiftService::class.java)); showShift()
        }
        if (!usesCapture && CaptureService.running) app.stopService(Intent(app, CaptureService::class.java))
    }

    /** Konum hizmeti yoksa ya da başlatılamadıysa kilometre sayılmaz ama okuma sürer; vardiya bildirimi yine görünür. */
    private fun showShift() = app.getSystemService(NotificationManager::class.java).notify(SHIFT_ID, shiftNotification())
    fun locationFailed() { locationOn = false; if (active) showShift() }

    @Synchronized fun stopShift(end: Long = System.currentTimeMillis()) {
        active = false; locationOn = false
        handler.removeCallbacks(watchdog)
        app.stopService(Intent(app, ShiftService::class.java))
        app.stopService(Intent(app, CaptureService::class.java))
        closeShift(end)
        main.post { hud.hide() }
        speaker.stop()
        app.getSystemService(NotificationManager::class.java).apply { cancel(SHIFT_ID); cancel(ALERT_ID); cancel(OFFER_ID) }
        onChange?.invoke()
    }

    private fun closeShift(end: Long) {
        store.shift?.let { store.append("shift", it.put("end", maxOf(end, it.optLong("start")))) }
        store.shift = null
    }

    @Synchronized fun addMeters(total: Double) {
        if (!active) return
        movedAt = System.currentTimeMillis(); reminded = false
        store.shift?.let { store.shift = it.put("meters", total) }
    }

    fun shiftNotification(): Notification = Notification.Builder(app, "shift")
        .setSmallIcon(R.drawable.ic_stat).setContentTitle(s("shiftOn").ifEmpty { app.getString(R.string.shift_on) }).setOngoing(true)
        .setContentIntent(openApp())
        .addAction(Notification.Action.Builder(null, s("endShift").ifEmpty { app.getString(R.string.end_shift) },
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
            val now = System.currentTimeMillis()
            if (now - store.alive > 60_000) store.alive = now
            if (forgotten(now)) return
            if (alive && readerLost) { readerLost = false; app.getSystemService(NotificationManager::class.java).cancel(ALERT_ID) }
            handler.postDelayed(this, WATCH_MS)
        }
    }

    /** Saatlerdir ne teklif ne hareket var: önce sorulur, sürerse vardiya son hareket anında kapatılır. */
    private fun forgotten(now: Long): Boolean {
        val last = maxOf(lastOfferAt, movedAt)
        if (now - last > IDLE_END_MS) { stopShift(last); return true }
        if (now - last > IDLE_MS && !reminded) {
            reminded = true
            alert(s("idleTitle"), s("idleBody"))
        }
        return false
    }

    private fun alert(title: String, body: String) {
        val b = Notification.Builder(app, "alert").setSmallIcon(R.drawable.ic_stat).setContentTitle(title).setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body)).setContentIntent(openApp()).setAutoCancel(true)
        app.getSystemService(NotificationManager::class.java).notify(ALERT_ID, b.build())
    }

    fun alertStopped() {
        if (!active || readerLost) return
        readerLost = true
        alert(s("stoppedTitle"), s("stoppedBody"))
        speaker.stopped(store.config)
        onChange?.invoke()
    }

    // Okuma

    /** `package`: ekranın sahibi biliniyorsa paket adı. `heightsKnown` olmayan satırlarda ücret ilk tutardır. */
    @Synchronized fun onScreen(lines: List<TextLine>, pkg: String?, source: String, tracker: OfferTracker = this.tracker, shot: (() -> Bitmap?)? = null) {
        val practice = source == "practice"
        if (!active && !practice) return
        val now = System.currentTimeMillis()
        lastReadAt = now
        val cal = Calendar.getInstance()
        val minute = cal.get(Calendar.HOUR_OF_DAY) * 60 + cal.get(Calendar.MINUTE)
        var offer = parser.parse(lines, pkg, minute)
        val config = store.config
        if (offer != null && offer.platform in config.disabled) offer = null
        val open = tracker.currentOffer
        if (offer == null && open != null && parser.isStill(lines, open)) { tracker.touch(now); return }
        val ev = tracker.feed(offer, offer == null && parser.isOnTrip(lines, pkg), now)
        when (ev) {
            is TrackerEvent.New, is TrackerEvent.Update -> {
                val o = tracker.currentOffer ?: return
                val weekday = (cal.get(Calendar.DAY_OF_WEEK) + 5) % 7 + 1
                val e = OfferEvaluator.evaluate(o, config, weekday, minute)
                // Kart açılırken eksik okunan teklifin kararı sonradan değişebilir; sürücü yalnız ilk sözü duymuş olmasın.
                val isNew = ev is TrackerEvent.New
                val changed = !isNew && evaluated?.second?.verdict != e.verdict
                evaluated = Pair(o, e)
                if (!practice) { lastOfferAt = now; reminded = false }
                store.append(if (isNew) "offer" else "update", OfferEvaluator.record(ev.id, now, o, e, config.miles, source, lines.joinToString("\n") { it.text }))
                showHud(o, e, config, now)
                if (isNew || changed) { speaker.offer(e, config); if (config.hud.optBoolean("notify", false)) notifyOffer(o, e, config) }
                if (isNew && !practice && config.raw.optBoolean("screenshots", false)) {
                    // Metin, kart ekrana kayarken de okunabilir; görüntü için kartın yerine oturması beklenir.
                    if (shot != null) saveShot(ev.id, shot()) else handler.postDelayed({ screenshot?.invoke(ev.id) }, 700)
                }
                onChange?.invoke()
            }
            is TrackerEvent.Again -> evaluated?.let { (o, e) -> showHud(o, e, config, now) }
            is TrackerEvent.Gone -> { hudShownAt = 0; main.post { hud.hide() } }
            is TrackerEvent.Accepted -> { store.append("accepted", JSONObject().put("id", ev.id)); onChange?.invoke() }
            null -> {}
        }
    }

    private fun showHud(o: Offer, e: Evaluation, config: Config, now: Long) {
        hudShownAt = now
        val capture = usesCapture
        main.post { hud.show(o, e, config, if (capture) null else OfferReaderService.instance) }
        val seconds = config.hud.optInt("seconds", 0)
        handler.postDelayed({ closeHud(now, seconds == 0) }, (if (seconds > 0) seconds else 60) * 1000L)
    }

    /** Süre seçilmemişse kart teklifle birlikte kapanır; dakikada bir bakılır ki okuma koparsa ekranda takılı kalmasın. */
    private fun closeHud(shown: Long, follow: Boolean) {
        if (hudShownAt != shown) return
        if (follow && active && tracker.currentOffer != null && System.currentTimeMillis() - lastReadAt < 5000) handler.postDelayed({ closeHud(shown, true) }, 10_000L)
        else main.post { hud.hide() }
    }

    /** Kart yerine ya da yanında bildirim: saat ve araç ekranında da görünür. */
    private fun notifyOffer(o: Offer, e: Evaluation, config: Config) {
        val word = config.strings.optString("v.${e.verdict}", e.verdict)
        val n = Notification.Builder(app, "offer").setSmallIcon(R.drawable.ic_stat).setColor(Hud.color(e.verdict)).setContentIntent(openApp()).setAutoCancel(true)
            .setContentTitle((listOf(word) + Phrases.reasons(e, config)).joinToString(" · "))
            .setContentText(Hud.metrics(o, e, config).joinToString("   ") { it.first }).setTimeoutAfter(60_000).build()
        app.getSystemService(NotificationManager::class.java).notify(OFFER_ID, n)
    }

    /** Örnek teklif gerçek yoldan geçer (ayrıştırma, karar, kart, ses) ama vardiya açmaz; her basışta baştan başlar. */
    fun practice(lines: List<TextLine>) {
        handler.removeCallbacksAndMessages(PRACTICE)
        val t = OfferTracker()
        val from = android.os.SystemClock.uptimeMillis()
        for (i in 0..16) handler.postAtTime({ onScreen(if (i < 12) lines else emptyList(), "com.ubercab.driver", "practice", t) }, PRACTICE, from + i * 500L)
        handler.postAtTime({ if (!active) speaker.stop() }, PRACTICE, from + 12_000)
    }

    /** Bu satırlarda teklif var mı? Okuma yolu seçmek içindir; kayıt ve kart üretmez. */
    fun sees(lines: List<TextLine>, pkg: String?) = parser.parse(lines, pkg) != null
    fun looksHalf(lines: List<TextLine>) = parser.looksHalf(lines)
    fun onTrip(lines: List<TextLine>, pkg: String?) = parser.isOnTrip(lines, pkg)
    val offerOpen get() = tracker.currentOffer != null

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
    private const val OFFER_ID = 4
    private val PRACTICE = Any()
    private const val WATCH_MS = 6_000L
    private const val RESUME_MS = 30 * 60_000L
    private const val IDLE_MS = 3 * 3_600_000L
    private const val IDLE_END_MS = 6 * 3_600_000L
}
