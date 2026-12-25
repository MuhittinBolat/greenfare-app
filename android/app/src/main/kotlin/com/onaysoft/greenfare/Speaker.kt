package com.onaysoft.greenfare

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import com.onaysoft.greenfare.engine.Config
import com.onaysoft.greenfare.engine.Evaluation
import java.util.Locale
import kotlin.math.roundToInt

/** Kararı kısa sesle ya da konuşarak duyurur. Müzik ve navigasyon sesini durdurmaz, o sırada kısar. */
class Speaker(private val app: Context) {
    private var tts: TextToSpeech? = null
    @Volatile private var ready = false
    private var pending: Pair<String, Config>? = null
    private var player: MediaPlayer? = null
    private val audio = app.getSystemService(AudioManager::class.java)
    private val attrs = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ASSISTANCE_NAVIGATION_GUIDANCE)
        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build()
    private val focus = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK).setAudioAttributes(attrs).build()

    /** İlk teklif gecikmesin diye konuşma motoru vardiya başında hazırlanır. */
    fun prepare(config: Config) {
        if (tts != null || config.soundMode != "voice") return
        tts = TextToSpeech(app) { status ->
            ready = status == TextToSpeech.SUCCESS
            tts?.setAudioAttributes(attrs)
            tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                override fun onStart(id: String?) {}
                override fun onDone(id: String?) { audio.abandonAudioFocusRequest(focus) }
                @Deprecated("") override fun onError(id: String?) { audio.abandonAudioFocusRequest(focus) }
                override fun onStop(id: String?, interrupted: Boolean) { audio.abandonAudioFocusRequest(focus) }
            })
            if (tts != null) pending?.let { say(it.first, it.second) }
            pending = null
        }
    }

    fun offer(e: Evaluation, config: Config) {
        val only = config.voice.optString("only", "all")
        if (only == "good" && e.verdict != "good" || only == "notbad" && e.verdict == "bad") return
        when (config.soundMode) {
            "voice" -> say(Phrases.speech(e, config), config)
            "chime" -> chime(Phrases.sound(e.verdict))
        }
    }

    /** Okuma durdu. */
    fun stopped(config: Config) {
        when (config.soundMode) {
            "voice" -> say(config.strings.optString("stoppedVoice"), config)
            "chime" -> chime("stop")
        }
    }

    /** Kısa karar sesi. Dosyalar iki telefonda ortaktır: engine/shared. */
    private fun chime(name: String) {
        player?.release()
        player = try {
            MediaPlayer().apply {
                setAudioAttributes(attrs)
                app.assets.openFd("$name.wav").use { setDataSource(it) }
                setOnCompletionListener { it.release(); if (player === it) { player = null; audio.abandonAudioFocusRequest(focus) } }
                prepare()
                audio.requestAudioFocus(focus)
                start()
            }
        } catch (_: Exception) { audio.abandonAudioFocusRequest(focus); null }
    }

    private fun say(text: String, config: Config) {
        if (text.isEmpty()) return
        if (tts == null) prepare(config)
        if (!ready) { pending = Pair(text, config); return }
        val t = tts ?: return
        val lang = Locale.forLanguageTag(config.raw.optString("lang", "en"))
        t.language = if (t.isLanguageAvailable(lang) >= TextToSpeech.LANG_AVAILABLE) lang else Locale.US
        t.setSpeechRate(config.voice.optDouble("rate", 1.0).toFloat())
        audio.requestAudioFocus(focus)
        t.speak(text, TextToSpeech.QUEUE_FLUSH, null, "offer")
    }

    fun stop() {
        pending = null; ready = false
        tts?.stop(); tts?.shutdown(); tts = null
        player?.release(); player = null
        audio.abandonAudioFocusRequest(focus)   // Cümle yarıda kesilirse müzik kısık kalmasın.
    }
}

/** Kart ve ses metinleri. Sözcükler Flutter'dan, seçili dilde gelir. */
object Phrases {
    fun money(v: Double, currency: String, digits: Int, dec: String = ".") = (if (v < 0) "-" else "") + currency + String.format(Locale.US, "%.${digits}f", kotlin.math.abs(v)).replace(".", dec)

    fun reason(code: String, config: Config): String {
        val key = code.substringBefore(':'); val word = code.substringAfter(':', "")
        return config.strings.optString("r.$key").replace("{w}", word)
    }

    /** Kartta ve seste söylenen nedenler: kararı belirleyen ilk neden ve varsa birden çok durak uyarısı. */
    fun reasons(e: Evaluation, config: Config): List<String> {
        val codes = e.reasons.take(1).filterNot { e.verdict == "good" && it.startsWith("no") }.toMutableList()
        if ("stopsInfo" in e.reasons && "stopsInfo" !in codes) codes.add("stopsInfo")
        return codes.map { reason(it, config) }.filter { it.isNotEmpty() }
    }

    /** Kısa sesler: iyi yükselir, kötü alçalır; orta ve emin olunmayan tek notadır ("karta bak"). */
    fun sound(verdict: String) = if (verdict == "good" || verdict == "bad") verdict else "fair"

    fun speech(e: Evaluation, config: Config): String {
        val parts = arrayListOf(config.strings.optString("say.${e.verdict}"))
        val net = config.profileIsNet(e)
        val hour = if (net) e.netHour else e.grossHour
        if (e.verdict != "unsure" && config.voice.optBoolean("numbers", true) && hour != null) {
            parts.add(config.strings.optString("say.hour").replace("{n}", hour.roundToInt().toString()))
        }
        if (e.verdict != "unsure" && config.voice.optBoolean("reason", true)) parts.addAll(reasons(e, config))
        return parts.filter { it.isNotEmpty() }.joinToString(", ")
    }

    private fun Config.profileIsNet(e: Evaluation): Boolean {
        val all = raw.optJSONArray("profiles") ?: return true
        for (i in 0 until all.length()) { val p = all.getJSONObject(i); if (p.optString("name") == e.profile) return p.optJSONObject("rules")?.optBoolean("net", true) ?: true }
        return true
    }
}
