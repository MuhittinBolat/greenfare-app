package com.onaysoft.greenfare

import android.accessibilityservice.AccessibilityService
import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Rect
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.provider.Settings
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.TextView
import com.onaysoft.greenfare.engine.*
import java.util.Locale
import kotlin.math.abs

/** Sürücü uygulamasının üstünde duran karar kartı. Sürüklenir, yeri hatırlanır; kart dışındaki dokunuşlar alttaki uygulamaya geçer. */
class Hud(private val app: Context) {
    private val prefs = app.getSharedPreferences("hud", Context.MODE_PRIVATE)
    private var view: View? = null
    private var manager: WindowManager? = null
    @Volatile var bounds: Rect? = null; private set

    fun show(o: Offer, e: Evaluation, config: Config, service: AccessibilityService?) {
        hide()
        if (service == null && !Settings.canDrawOverlays(app)) return
        val ctx: Context = service ?: app
        val wm = ctx.getSystemService(WindowManager::class.java)
        val type = if (service != null) WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY else WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        val p = WindowManager.LayoutParams(WindowManager.LayoutParams.WRAP_CONTENT, WindowManager.LayoutParams.WRAP_CONTENT, type,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT)
        val d = app.resources.displayMetrics
        p.gravity = Gravity.TOP or Gravity.START
        // Varsayılan yer ekranın üstü: kabul ve ret düğmeleri altta olduğu için kart onları örtmez.
        p.x = prefs.getInt("x", (12 * d.density).toInt()).coerceIn(0, d.widthPixels * 3 / 4)
        p.y = prefs.getInt("y", (64 * d.density).toInt()).coerceIn(0, d.heightPixels * 3 / 4)
        val v = build(ctx, o, e, config)
        drag(v, p, wm)
        try { wm.addView(v, p) } catch (_: Exception) { return }   // İzin tam bu sırada kapatılmış olabilir.
        view = v; manager = wm
        v.addOnLayoutChangeListener { _, l, t, r, b, _, _, _, _ -> bounds = Rect(p.x, p.y, p.x + r - l, p.y + b - t) }
    }

    fun hide() {
        view?.let { try { manager?.removeView(it) } catch (_: Exception) {} }
        view = null; bounds = null
    }

    private fun build(ctx: Context, o: Offer, e: Evaluation, config: Config): View {
        val scale = config.hud.optDouble("scale", 1.0).toFloat()
        val dp = app.resources.displayMetrics.density * scale
        val night = app.resources.configuration.uiMode and 0x30 == 0x20
        val color = color(e.verdict)
        val ink = if (night) Color.WHITE else Color.parseColor("#10202F")
        fun text(s: String, size: Float, c: Int, bold: Boolean = false) = TextView(ctx).apply {
            text = s; textSize = size * scale; setTextColor(c); maxLines = 1
            if (bold) typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
        }
        val head = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL
            setPadding((14 * dp).toInt(), (6 * dp).toInt(), (14 * dp).toInt(), (6 * dp).toInt())
            background = GradientDrawable().apply { setColor(color); val r = 16 * dp; cornerRadii = floatArrayOf(r, r, r, r, 0f, 0f, 0f, 0f) }
            addView(text(config.strings.optString("v.${e.verdict}", e.verdict), 20f, Color.WHITE, true))
            val why = Phrases.reasons(e, config)
            if (why.isNotEmpty() && config.hud.optBoolean("reason", true)) addView(text("  " + why.joinToString(" · "), 13f, Color.WHITE))
        }
        val body = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL
            setPadding((14 * dp).toInt(), (6 * dp).toInt(), (14 * dp).toInt(), (8 * dp).toInt())
            for (m in metrics(o, e, config)) addView(text(m.first, if (m.second) 19f else 15f, ink, m.second).apply { setPadding(0, 0, (12 * dp).toInt(), 0) })
            val target = o.drop ?: o.pickup
            if (target != null && config.hud.optBoolean("map", true)) addView(text(app.getString(R.string.map), 14f, color, true).apply {
                setPadding((8 * dp).toInt(), (6 * dp).toInt(), (4 * dp).toInt(), (6 * dp).toInt())
                setOnClickListener {
                    try { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("geo:0,0?q=" + Uri.encode(target))).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) } catch (_: Exception) {}
                }
            })
        }
        return LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            background = GradientDrawable().apply { setColor(if (night) Color.parseColor("#16222E") else Color.WHITE); cornerRadius = 16 * dp; setStroke((1.5f * dp).toInt(), color) }
            elevation = 8 * dp
            contentDescription = Phrases.speech(e, config)
            addView(head, LinearLayout.LayoutParams(-1, -2)); addView(body)
        }
    }

    companion object {
        fun color(verdict: String) = Color.parseColor(when (verdict) { "good" -> "#0B9F5B"; "fair" -> "#C26A00"; "bad" -> "#D9363E"; else -> "#6A5AE0" })

    /** Kullanıcının seçtiği sırayla sayılar; ilk ikisi büyük yazılır. Kesirli yazım metin tanımanın kartı teklif sanmasını önler. */
    fun metrics(o: Offer, e: Evaluation, config: Config): List<Pair<String, Boolean>> {
        val u = if (config.miles) "mi" else "km"; val k = if (config.miles) OfferEvaluator.KM_PER_MILE else 1.0
        fun span(min: Double?, km: Double?) = listOfNotNull(min?.let { "${it.toInt()}m" }, km?.let { String.format(Locale.US, "%.1f%s", it / k, u) }).joinToString(" | ")
        val list = config.hud.optJSONArray("metrics")?.let { a -> (0 until a.length()).map { a.getString(it) } } ?: listOf("netHour", "netDist", "total")
        val doubt = e.reasons.firstOrNull() == "doubt"
        return list.mapNotNull { m ->
            when (m) {
                "netHour" -> e.netHour?.let { Phrases.money(it, o.currency, 0) + "/h" }
                "netDist" -> e.netDist?.let { Phrases.money(it, o.currency, 2) + "/$u" }
                "grossHour" -> e.grossHour?.let { Phrases.money(it, o.currency, 0) + "/h" }
                "grossDist" -> e.grossDist?.let { Phrases.money(it, o.currency, 2) + "/$u" }
                "net" -> if (doubt) null else "net " + Phrases.money(e.net, o.currency, 2)
                "total" -> if (o.partial) null else span(o.totalMin, o.totalKm).ifEmpty { null }
                "pickup" -> span(o.pickupMin, o.pickupKm).ifEmpty { null }?.let { "↗ $it" }
                "rating" -> o.rating?.let { "★" + String.format(Locale.US, "%.2f", it) }
                else -> null
            }
        }.mapIndexed { i, s -> Pair(s, i < 2) }
    }
    }

    @SuppressLint("ClickableViewAccessibility")
    private fun drag(v: View, p: WindowManager.LayoutParams, wm: WindowManager) {
        var dx = 0f; var dy = 0f; var moved = false
        val slop = ViewConfiguration.get(app).scaledTouchSlop
        v.setOnTouchListener { _, ev ->
            when (ev.action) {
                MotionEvent.ACTION_DOWN -> { dx = p.x - ev.rawX; dy = p.y - ev.rawY; moved = false }
                MotionEvent.ACTION_MOVE -> {
                    val nx = (ev.rawX + dx).toInt(); val ny = (ev.rawY + dy).toInt()
                    if (moved || abs(nx - p.x) > slop || abs(ny - p.y) > slop) {
                        moved = true; p.x = maxOf(0, nx); p.y = maxOf(0, ny)
                        try { wm.updateViewLayout(v, p) } catch (_: Exception) {}
                        bounds = Rect(p.x, p.y, p.x + v.width, p.y + v.height)
                    }
                }
                MotionEvent.ACTION_UP -> if (moved) prefs.edit().putInt("x", p.x).putInt("y", p.y).apply() else hide()   // Dokununca kapanır.
            }
            true
        }
    }

    fun resetPosition() = prefs.edit().clear().apply()
}
