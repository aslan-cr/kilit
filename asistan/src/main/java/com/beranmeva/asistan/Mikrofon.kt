package com.beranmeva.asistan

import android.annotation.SuppressLint
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import java.io.ByteArrayOutputStream
import kotlin.math.log10
import kotlin.math.sqrt

/**
 * Kullanıcının söylediği: ya yazı (klavyeden) ya ses kaydı (WAV). takip: cevaptan sonra uyandırma sözü
 * olmadan duyuldu. kelimeler: telefonun kendi (kaba) yazıya dökümü, kelime ve güven; "YouTube'u aç"
 * gibi kısa komutları Gemini'siz yapmak için.
 */
class Soz(
    val metin: String? = null,
    val wav: ByteArray? = null,
    val takip: Boolean = false,
    val kelimeler: List<Pair<String, Double>>? = null,
    /**
     * Telefon kilitliyken kilidi sesle açmak için şifre söylendiyse aday şifreler (telefonun içinde tanındı).
     * Böyle bir sözde ses kaydı taşınmaz ve hiçbir şey Gemini'ye gitmez.
     */
    val sifreAdaylari: List<String>? = null,
) {
    val bos: Boolean get() = metin.isNullOrBlank() && wav == null
}

/**
 * Uygulamanın kendi mikrofonu (Android'in ses tanıma servisi kullanılmaz).
 * 16 kHz, tek kanal, 16 bit. Bir kare 20 ms = 320 örnek.
 */
class Mikrofon {
    companion object {
        const val HIZ = 16000
        const val KARE = 320
        const val KARE_MS = 20
    }

    private var kayit: AudioRecord? = null

    @SuppressLint("MissingPermission")
    fun ac(): Boolean {
        if (kayit != null) return true
        val en = AudioRecord.getMinBufferSize(HIZ, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
        if (en <= 0) return false
        val r = try {
            AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION, HIZ, AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT, maxOf(en, HIZ * 2))
        } catch (_: Exception) { return false }
        if (r.state != AudioRecord.STATE_INITIALIZED) { r.release(); return false }
        try { r.startRecording() } catch (_: Exception) { r.release(); return false }
        kayit = r
        return true
    }

    /** Bir kareyi doldurur. Mikrofon kapandıysa ya da hata olursa false. */
    fun oku(k: ShortArray): Boolean {
        val r = kayit ?: return false
        var n = 0
        while (n < k.size) {
            val m = try { r.read(k, n, k.size - n) } catch (_: Exception) { -1 }
            if (m <= 0) return false
            n += m
        }
        return true
    }

    fun kapat() {
        val r = kayit ?: return
        kayit = null
        try { r.stop() } catch (_: Exception) { }
        r.release()
    }
}

/** Ses etkinliği algılayıcı: ortam gürültüsünün seviyesini izler, konuşmayı ondan belirgin yüksek sesle ayırır. */
class Vad {
    /** Ortam gürültüsü (dBFS). */
    var taban = -55.0
        private set
    private var ogrenilen = 0

    fun db(k: ShortArray): Double {
        var t = 0.0
        for (s in k) t += s.toDouble() * s
        val rms = sqrt(t / k.size)
        return if (rms < 1.0) -96.0 else 20 * log10(rms / 32768.0)
    }

    /** Konuşma yokken çağrılır: tabanı ortama uydurur (inişte hızlı, çıkışta yavaş). */
    fun ogren(db: Double) {
        ogrenilen++
        taban = when {
            ogrenilen <= 8 -> if (ogrenilen == 1) db else taban * 0.7 + db * 0.3
            db < taban -> taban * 0.8 + db * 0.2
            else -> taban * 0.995 + db * 0.005
        }
        taban = taban.coerceIn(-75.0, -25.0)
    }

    val hazir: Boolean get() = ogrenilen >= 8
    fun konusma(db: Double) = hazir && db > taban + 12 && db > -52
    fun sessiz(db: Double) = db < taban + 7 || db < -55
}

object Cumle {
    /** Konuşma bu kadar susunca söz bitti sayılır (kısa tutuldu: komut hemen gitsin). */
    const val SOZ_SONU = 800L

    /**
     * Mikrofondan bir cümle yakalar.
     * baslamaBekle: konuşma başlamazsa kaç ms sonra vazgeçilsin.
     * dur(): true ise iptal (null döner). erken(): true ise o ana kadar söyleneni döndürür.
     * seviye: 0-1 arası anlık ses seviyesi (ekrandaki halka için).
     */
    fun yakala(
        kareOku: (ShortArray) -> Boolean,
        vad: Vad,
        baslamaBekle: Long,
        dur: () -> Boolean,
        erken: () -> Boolean = { false },
        seviye: ((Float, Boolean) -> Unit)? = null,
        enUzun: Long = 15_000,
        sessizlik: Long = SOZ_SONU,
    ): ShortArray? {
        val kare = ShortArray(Mikrofon.KARE)
        val onceki = ArrayDeque<ShortArray>()
        val parcalar = ArrayList<ShortArray>()
        var basladi = false
        var yuksek = 0
        var sessizKare = 0
        var gecen = 0
        val baslamaKare = baslamaBekle / Mikrofon.KARE_MS
        val enUzunKare = enUzun / Mikrofon.KARE_MS
        val sessizlikKare = sessizlik / Mikrofon.KARE_MS
        while (true) {
            if (dur()) return null
            if (erken()) break
            if (!kareOku(kare)) break
            gecen++
            val db = vad.db(kare)
            seviye?.invoke(((db + 60) / 45).toFloat().coerceIn(0f, 1f), basladi)
            val k = kare.copyOf()
            if (!basladi) {
                onceki.addLast(k)
                if (onceki.size > 15) onceki.removeFirst() // konuşmanın başı kesilmesin (300 ms)
                if (vad.konusma(db)) {
                    if (++yuksek >= 3) {
                        basladi = true
                        parcalar.addAll(onceki)
                        onceki.clear()
                    }
                } else {
                    yuksek = 0
                    vad.ogren(db)
                }
                if (!basladi && gecen > baslamaKare) return null
            } else {
                parcalar.add(k)
                sessizKare = if (vad.sessiz(db)) sessizKare + 1 else 0
                if (sessizKare >= sessizlikKare || parcalar.size >= enUzunKare) break
            }
        }
        if (!basladi || parcalar.isEmpty()) return null
        // Sondaki uzun sessizliği at (200 ms kalsın)
        val at = (sessizKare - 10).coerceIn(0, parcalar.size - 1)
        return birlestir(parcalar.subList(0, parcalar.size - at))
    }

    fun birlestir(p: List<ShortArray>): ShortArray {
        val out = ShortArray(p.sumOf { it.size })
        var i = 0
        for (k in p) { k.copyInto(out, i); i += k.size }
        return out
    }
}

object Wav {
    /** 16 kHz tek kanal 16 bit PCM'den WAV dosyası (Gemini'ye ses olarak gider). */
    fun yap(pcm: ShortArray): ByteArray {
        val veri = pcm.size * 2
        val o = ByteArrayOutputStream(44 + veri)
        fun s4(v: String) = o.write(v.toByteArray(Charsets.US_ASCII))
        fun i32(v: Int) { o.write(v and 0xFF); o.write(v shr 8 and 0xFF); o.write(v shr 16 and 0xFF); o.write(v shr 24 and 0xFF) }
        fun i16(v: Int) { o.write(v and 0xFF); o.write(v shr 8 and 0xFF) }
        s4("RIFF"); i32(36 + veri); s4("WAVE")
        s4("fmt "); i32(16); i16(1); i16(1); i32(Mikrofon.HIZ); i32(Mikrofon.HIZ * 2); i16(2); i16(16)
        s4("data"); i32(veri)
        val b = ByteArray(veri)
        for (i in pcm.indices) {
            b[2 * i] = (pcm[i].toInt() and 0xFF).toByte()
            b[2 * i + 1] = (pcm[i].toInt() shr 8 and 0xFF).toByte()
        }
        o.write(b)
        return o.toByteArray()
    }

    fun saniye(pcm: ShortArray): Double = pcm.size.toDouble() / Mikrofon.HIZ
}
