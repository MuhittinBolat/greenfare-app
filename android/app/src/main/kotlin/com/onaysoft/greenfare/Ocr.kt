package com.onaysoft.greenfare

import android.graphics.Bitmap
import android.graphics.Rect
import android.os.SystemClock
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import com.onaysoft.greenfare.engine.FrameGate
import com.onaysoft.greenfare.engine.TextLine

/** Cihaz içi metin tanıma. */
class Ocr {
    private val client = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
    private val gate = FrameGate()
    @Volatile var busy = false; private set

    fun gate(b: Bitmap, watching: Boolean): FrameGate.Verdict {
        val w = 24; val h = 48
        // Doğrudan küçültme noktaların çoğunu atlar ve değişen yazıyı kaçırır; yarılaya yarılaya küçültmek ortalama alır.
        var s = b
        while (s.width >= w * 4 && s.height >= h * 4) s = Bitmap.createScaledBitmap(s, s.width / 2, s.height / 2, true)
        s = Bitmap.createScaledBitmap(s, w, h, true)
        val px = IntArray(w * h); s.getPixels(px, 0, w, 0, 0, w, h)
        for (i in px.indices) { val c = px[i]; px[i] = ((c shr 16 and 255) * 3 + (c shr 8 and 255) * 6 + (c and 255)) / 10 }
        return gate.decide(px, SystemClock.uptimeMillis(), watching)
    }
    fun reset() = gate.reset()

    /** `scale`: görüntünün ekrana oranı. `skip`: kendi kartımızın ekrandaki yeri. */
    fun read(b: Bitmap, scale: Float, skip: Rect?, done: (List<TextLine>) -> Unit) {
        busy = true
        val mask = skip?.let { Rect((it.left * scale).toInt() - 4, (it.top * scale).toInt() - 4, (it.right * scale).toInt() + 4, (it.bottom * scale).toInt() + 4) }
        client.process(InputImage.fromBitmap(b, 0))
            .addOnSuccessListener(Pipeline.executor) { t ->
                val lines = t.textBlocks.flatMap { it.lines }.filter { l -> l.boundingBox.let { r -> r != null && (mask == null || !Rect.intersects(mask, r)) } }
                done(order(lines.map { Pair(it.text, it.boundingBox!!) }))
            }
            .addOnCompleteListener { busy = false }
    }

    companion object {
        /** Yukarıdan aşağı, aynı satırdakiler soldan sağa. */
        fun order(items: List<Pair<String, Rect>>): List<TextLine> {
            val sorted = items.sortedBy { it.second.centerY() }
            val out = ArrayList<TextLine>(); val row = ArrayList<Pair<String, Rect>>()
            fun flush() { row.sortedBy { it.second.left }.forEach { out.add(TextLine(it.first, it.second.height().toDouble())) }; row.clear() }
            for (i in sorted) {
                if (row.isNotEmpty() && i.second.centerY() - row[0].second.centerY() > row[0].second.height() / 2) flush()
                row.add(i)
            }
            flush()
            return out
        }
    }
}
