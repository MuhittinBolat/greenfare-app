package com.onaysoft.greenfare

import android.content.Context
import com.onaysoft.greenfare.engine.Config
import org.json.JSONObject
import java.io.File

/**
 * Yerel taraf ile Flutter arasındaki dosyalar. Flutter kapalıyken de teklif gelir: kayıtlar inbox.jsonl'e eklenir,
 * uygulama açılınca oradan kendi veritabanına alır.
 */
class Store(context: Context) {
    private val dir: File = context.filesDir
    private val configFile = File(dir, "config.json")
    private val inbox = File(dir, "inbox.jsonl")
    private val work = File(dir, "inbox.work")
    private val shiftFile = File(dir, "shift.json")
    val shots = File(dir, "shots")
    private val lock = Any()

    @Volatile var config: Config = Config(read(configFile))
        private set

    private fun read(f: File) = try { JSONObject(f.readText()) } catch (_: Exception) { JSONObject() }

    /** Yarım yazılmış dosya kalmasın diye önce geçici dosyaya yazılır. */
    private fun write(f: File, s: String) {
        val t = File(dir, f.name + ".tmp")
        t.writeText(s)
        if (!t.renameTo(f)) { f.delete(); t.renameTo(f) }
    }

    fun saveConfig(json: String) { config = Config(JSONObject(json)); write(configFile, json) }

    fun append(type: String, o: JSONObject) = synchronized(lock) { inbox.appendText(o.put("type", type).toString() + "\n") }

    /** Bekleyen kayıtları verir. `ack` çağrılana kadar silinmez: uygulama tam alırken kapanırsa kayıt kaybolmaz. */
    fun drain(): String = synchronized(lock) {
        if (inbox.exists()) { work.appendText(inbox.readText()); inbox.delete() }
        if (work.exists()) work.readText() else ""
    }
    fun ack() = synchronized(lock) { work.delete() }

    var shift: JSONObject?
        get() = synchronized(lock) { if (shiftFile.exists()) read(shiftFile).takeIf { it.has("start") } else null }
        set(v) = synchronized(lock) { if (v == null) { shiftFile.delete(); Unit } else write(shiftFile, v.toString()) }
}
