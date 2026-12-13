package com.beranmeva.asistan

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import org.vosk.LibVosk
import org.vosk.LogLevel
import org.vosk.Model
import org.vosk.Recognizer
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.text.Normalizer
import java.util.Locale
import java.util.zip.ZipInputStream

/**
 * "Asistan" uyandırma sözünü telefonun içinde, internetsiz bekler (Vosk Türkçe modeli).
 * Bu sınıftan hiçbir ses dışarı gitmez.
 */
class Uyandirici(c: Context, soz: String) : AutoCloseable {

    private val model: Model
    private val tanima: Recognizer
    private val hedef: List<String> = soz.lowercase(TR).split(Regex("\\s+")).filter { it.isNotBlank() }.ifEmpty { listOf("asistan") }
    /** Model sözlüğünde varsa sadece o sözü arayan (çok daha isabetli) dar dilbilgisi kullanılır. */
    val dilbilgisi: Boolean
    private val biriken = StringBuilder()

    init {
        LibVosk.setLogLevel(LogLevel.WARNINGS)
        val klasor = modeliHazirla(c) ?: throw IOException("ses modeli yok")
        model = Model(klasor.path)
        val sozluk = sozluk(klasor)
        dilbilgisi = sozluk != null && hedef.all { it in sozluk }
        tanima = if (dilbilgisi) Recognizer(model, Mikrofon.HIZ.toFloat(), JSONArray(listOf(hedef.joinToString(" "), "[unk]")).toString())
        else Recognizer(model, Mikrofon.HIZ.toFloat())
        tanima.setWords(true)
    }

    fun besle(k: ShortArray) {
        // Tanıyıcı kendi içinde cümleyi bitirdiyse o parçayı kaybetmeyelim.
        if (tanima.acceptWaveForm(k, k.size)) ekle(tanima.result)
    }

    /** Cümlenin sonu: duyulanları döndürür ve tanıyıcıyı sıfırlar. */
    fun bitir(): Duyulan {
        ekle(tanima.finalResult)
        val d = Duyulan(biriken.toString().trim(), sonGuven.toList())
        biriken.setLength(0)
        sonGuven.clear()
        return d
    }

    fun sifirla() {
        tanima.reset()
        biriken.setLength(0)
        sonGuven.clear()
    }

    private val sonGuven = ArrayList<Pair<String, Double>>()

    private fun ekle(json: String) {
        try {
            val j = JSONObject(json)
            val t = j.optString("text")
            if (t.isNotBlank()) biriken.append(' ').append(t)
            val r = j.optJSONArray("result")
            if (r != null) for (i in 0 until r.length()) {
                val w = r.getJSONObject(i)
                sonGuven.add(w.optString("word") to w.optDouble("conf", 1.0))
            }
        } catch (_: Exception) { }
    }

    class Duyulan(val metin: String, val kelimeler: List<Pair<String, Double>>)

    /** Duyulanda uyandırma sözü var mı? Varsa ardından kaç kelime geldiğini (komut var mı) döndürür, yoksa -1. */
    fun ara(d: Duyulan): Int = ara(hedef, dilbilgisi, d)

    /** Konuşma sürerken şimdiye kadar anlaşılan (sonu kesin olmayan) yazı. */
    fun kismi(): String {
        val p = try { JSONObject(tanima.partialResult).optString("partial") } catch (_: Exception) { "" }
        return (biriken.toString() + " " + p).trim()
    }

    /** Konuşma bitmeden uyandırma sözü duyuldu mu? (Balonu hemen kırmızı yapmak ve bağlantıyı hazırlamak için.) */
    fun kismiUyandi(): Boolean {
        val k = kismi()
        return k.isNotBlank() && ara(hedef, dilbilgisi, Duyulan(k, emptyList())) >= 0
    }

    /**
     * Uyandırma sözünden sonra söylenen kelimeler (güven değerleriyle), telefonda hemen yapılabilecek
     * komutları anlamak için. Dar dilbilgisinde kelimeler yazıya dökülmediği için null.
     */
    fun sonrasi(d: Duyulan): List<Pair<String, Double>>? {
        if (dilbilgisi || d.kelimeler.isEmpty()) return null
        val k = d.kelimeler.map { it.first }
        for (i in k.indices) {
            val uzun = eslesir(hedef, false, k, i)
            if (uzun > 0) return d.kelimeler.subList(i + uzun, k.size).toList()
        }
        return null
    }

    /** Uyandırma sözü olmadan söylenen komutun kelimeleri (bipten sonra). */
    fun kelimeler(d: Duyulan): List<Pair<String, Double>>? = if (dilbilgisi || d.kelimeler.isEmpty()) null else d.kelimeler

    override fun close() {
        try { tanima.close() } catch (_: Exception) { }
        try { model.close() } catch (_: Exception) { }
    }

    companion object {
        private val TR = Locale("tr", "TR")
        private const val ZIP = "vosk-tr.zip"

        /**
         * Uyandırma sözü araması. Dar dilbilgisinde sözcüğün güveni de aranır (TV, sohbet gibi seslerde
         * yanlış uyanmasın); geniş tanımada "asistanım", "a sistan" gibi yakın duyulanlar da kabul edilir.
         */
        fun ara(hedef: List<String>, dilbilgisi: Boolean, d: Duyulan): Int {
            val k = d.metin.split(' ').filter { it.isNotBlank() }
            if (k.isEmpty()) return -1
            for (i in k.indices) {
                val uzun = eslesir(hedef, dilbilgisi, k, i)
                if (uzun == 0) continue
                if (dilbilgisi) {
                    val guven = d.kelimeler.firstOrNull { it.first == k[i] }?.second ?: 1.0
                    if (guven < 0.6) continue
                }
                return k.size - i - uzun
            }
            return -1
        }

        /** k[i]'den başlayan sözcükler uyandırma sözüne uyuyorsa kaç sözcük tuttuğu, uymuyorsa 0. */
        fun eslesir(hedef: List<String>, dilbilgisi: Boolean, k: List<String>, i: Int): Int {
            if (hedef.size == 1) {
                if (benzer(k[i], hedef[0], dilbilgisi)) return 1
                if (!dilbilgisi && i + 1 < k.size && benzer(k[i] + k[i + 1], hedef[0], false)) return 2
                return 0
            }
            if (i + hedef.size > k.size) return 0
            for (j in hedef.indices) if (!benzer(k[i + j], hedef[j], dilbilgisi)) return 0
            return hedef.size
        }

        private fun benzer(a: String, b: String, dilbilgisi: Boolean): Boolean {
            val x = sade(a)
            val y = sade(b)
            if (x.isEmpty()) return false
            if (x == y) return true
            if (dilbilgisi) return false
            if (y.length >= 5 && x.startsWith(y)) return true // "asistanım"
            return y.length >= 5 && mesafe(x, y) <= 1
        }

        fun sade(t: String): String {
            val k = t.lowercase(TR).replace('ı', 'i')
            return Normalizer.normalize(k, Normalizer.Form.NFD).replace(Regex("\\p{Mn}+"), "").replace(Regex("[^a-z0-9]"), "")
        }

        private fun mesafe(a: String, b: String): Int {
            val d = IntArray(b.length + 1) { it }
            for (i in 1..a.length) {
                var once = d[0]
                d[0] = i
                for (j in 1..b.length) {
                    val t = d[j]
                    d[j] = minOf(d[j] + 1, d[j - 1] + 1, once + if (a[i - 1] == b[j - 1]) 0 else 1)
                    once = t
                }
            }
            return d[b.length]
        }

        /** Uygulamada ses modeli var mı (derleme sırasında eklenir). */
        fun modelVar(c: Context): Boolean =
            File(c.filesDir, "vosk/.tamam").exists() || (try { c.assets.list("")?.contains(ZIP) } catch (_: Exception) { false } == true)

        /** Modeli ilk seferde uygulamanın içinden açar; açılmış klasörü döndürür. */
        @Synchronized
        fun modeliHazirla(c: Context): File? {
            val kok = File(c.filesDir, "vosk")
            val tamam = File(kok, ".tamam")
            if (!tamam.exists()) {
                kok.deleteRecursively()
                kok.mkdirs()
                try {
                    ZipInputStream(c.assets.open(ZIP).buffered()).use { z ->
                        while (true) {
                            val e = z.nextEntry ?: break
                            val hedef = File(kok, e.name)
                            if (!hedef.canonicalPath.startsWith(kok.canonicalPath + File.separator)) continue
                            if (e.isDirectory) hedef.mkdirs()
                            else {
                                hedef.parentFile?.mkdirs()
                                FileOutputStream(hedef).use { z.copyTo(it) }
                            }
                        }
                    }
                    tamam.writeText("1")
                } catch (_: Exception) {
                    kok.deleteRecursively()
                    return null
                }
            }
            // Zip'in içindeki tek klasör (vosk-model-small-tr-...) ya da doğrudan kök
            return kok.listFiles()?.firstOrNull { it.isDirectory && File(it, "am").exists() }
                ?: kok.takeIf { File(it, "am").exists() }
        }

        private fun sozluk(klasor: File): Set<String>? {
            val f = File(klasor, "graph/words.txt")
            if (!f.exists()) return null
            return try { f.useLines { s -> s.map { it.substringBefore(' ') }.toHashSet() } } catch (_: Exception) { null }
        }
    }
}
