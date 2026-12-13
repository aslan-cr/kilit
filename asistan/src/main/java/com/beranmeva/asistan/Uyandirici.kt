package com.beranmeva.asistan

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import org.vosk.LibVosk
import org.vosk.LogLevel
import org.vosk.Model
import org.vosk.Recognizer
import java.io.BufferedInputStream
import java.io.DataInputStream
import java.io.File
import java.io.FileInputStream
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
    /**
     * Söz model sözlüğündeyse sadece o sözü arayan dar dilbilgisi kullanılır: test kayıtlarında "asistan"ı
     * her seferinde tam güvenle buldu (geniş tanıma aynı kayıtlarda "asıl" duyuyordu).
     */
    val dilbilgisi: Boolean
    private val biriken = StringBuilder()
    /** "YouTube'u aç" gibi kısa komutları anlayan ikinci tanıyıcı (ayrı iş parçacığında çalışır). */
    private val komut: KomutTanici?
    private val sozlukKume: Set<String>?

    init {
        LibVosk.setLogLevel(LogLevel.WARNINGS)
        val klasor = modeliHazirla(c) ?: throw IOException("ses modeli açılamadı")
        model = Model(klasor.path)
        val sozluk = sozluk(klasor)
        sozlukKume = sozluk
        dilbilgisi = sozluk != null && hedef.all { it in sozluk }
        tanima = if (dilbilgisi) Recognizer(model, Mikrofon.HIZ.toFloat(), JSONArray(listOf(hedef.joinToString(" "), "[unk]")).toString())
        else Recognizer(model, Mikrofon.HIZ.toFloat())
        tanima.setWords(true)
        komut = if (sozluk == null) null else try { KomutTanici(c, model, sozluk, hedef) } catch (_: Throwable) { null }
    }

    /** Tanıyıcıya verilen toplam örnek (Vosk sözcük zamanlarını tanıyıcı açıldığından beri bununla sayar). */
    private var beslenen = 0L

    fun besle(k: ShortArray) {
        beslenen += k.size
        // Tanıyıcı kendi içinde cümleyi bitirdiyse o parçayı kaybetmeyelim.
        if (tanima.acceptWaveForm(k, k.size)) ekle(tanima.result)
    }

    /** Cümlenin sonu: duyulanları döndürür ve tanıyıcıyı sıfırlar. */
    fun bitir(): Duyulan {
        ekle(tanima.finalResult)
        val toplam = beslenen.toDouble() / Mikrofon.HIZ
        val d = Duyulan(biriken.toString().trim(), sonGuven.toList(), sonBitis.map { if (it < 0) -1.0 else (toplam - it).coerceAtLeast(0.0) })
        biriken.setLength(0)
        sonGuven.clear()
        sonBitis.clear()
        return d
    }

    fun sifirla() {
        tanima.reset()
        biriken.setLength(0)
        sonGuven.clear()
        sonBitis.clear()
    }

    private val sonGuven = ArrayList<Pair<String, Double>>()
    /** Her sözcüğün bitiş zamanı (tanıyıcının saatine göre, saniye). */
    private val sonBitis = ArrayList<Double>()

    private fun ekle(json: String) {
        try {
            val j = JSONObject(json)
            val t = j.optString("text")
            if (t.isNotBlank()) biriken.append(' ').append(t)
            val r = j.optJSONArray("result")
            if (r != null) for (i in 0 until r.length()) {
                val w = r.getJSONObject(i)
                sonGuven.add(w.optString("word") to w.optDouble("conf", 1.0))
                sonBitis.add(w.optDouble("end", -1.0))
            }
        } catch (_: Exception) { }
    }

    /** kalan: her sözcüğün bitişinden cümlenin sonuna kadar geçen süre (saniye; bilinmiyorsa -1). */
    class Duyulan(val metin: String, val kelimeler: List<Pair<String, Double>>, val kalan: List<Double> = emptyList())

    /**
     * Dar dilbilgisinde sözden sonra gelenler yazılmaz ("Asistan, YouTube'u aç" yalnız "asistan" olarak çıkar).
     * Bu yüzden uyandırma sözünün bitişinden cümle sonuna kaç saniye kaldığı döndürülür; söz yoksa -1.
     */
    fun sozdenSonra(d: Duyulan): Double {
        val k = d.kelimeler.map { it.first }
        for (i in k.indices) {
            val uzun = eslesir(hedef, true, k, i)
            if (uzun == 0 || d.kelimeler[i].second < 0.6) continue
            return d.kalan.getOrNull(i + uzun - 1) ?: -1.0
        }
        return -1.0
    }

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

    // ---- Kısa komutlar: konuşma sesi komut tanıyıcıya da verilir ----

    /** Komut tanıyıcıyı sıfırlar ve şimdiye kadarki parçaları verir (uyandırma sözü konuşma bitmeden duyulunca). */
    fun komutBasla(onceki: List<ShortArray>) { komut?.basla(onceki) }

    fun komutBesle(k: ShortArray) { komut?.besle(k) }

    fun komutIptal() { komut?.iptal() }

    /**
     * Komut tanıyıcının duyduğu kelimeler (güvenleriyle). beslendi=false ise cümle şimdi baştan verilir.
     * Komut tanıyıcı yoksa ve uyandırma geniş tanımadaysa onun kelimeleri kullanılır.
     */
    fun komutKelimeleri(d: Duyulan?, beslendi: Boolean, parcalar: List<ShortArray>): List<Pair<String, Double>>? {
        val k = komut ?: return if (!dilbilgisi && d != null && d.kelimeler.isNotEmpty()) d.kelimeler else null
        if (!beslendi) k.basla(parcalar)
        return k.bitir()
    }

    /** Kelimelerde uyandırma sözü varsa ondan sonrakiler; yoksa null. */
    fun sonrasi(kelimeler: List<Pair<String, Double>>?): List<Pair<String, Double>>? {
        if (kelimeler.isNullOrEmpty()) return null
        val k = kelimeler.map { it.first }
        for (i in k.indices) {
            val uzun = eslesir(hedef, false, k, i)
            if (uzun > 0) return kelimeler.subList(i + uzun, k.size).toList()
        }
        return null
    }

    /** Bipten sonra söylenen komut: başta yine uyandırma sözü varsa atılır. */
    fun komutSozu(kelimeler: List<Pair<String, Double>>?): List<Pair<String, Double>>? {
        if (kelimeler.isNullOrEmpty()) return null
        val uzun = eslesir(hedef, false, kelimeler.map { it.first }, 0)
        return if (uzun > 0) kelimeler.drop(uzun) else kelimeler
    }

    /**
     * Kilit ekranındayken: kayıtta şifre söylendiyse aday şifreler (en olasıdan başlayarak), söylenmediyse null.
     * Tanıma telefonun içinde, yalnızca sayılardan oluşan dar listeyle yapılır.
     */
    fun sifreAdaylari(pcm: ShortArray): List<String>? {
        val s = sozlukKume ?: return null
        return try { SesliKilit.adaylar(SesliKilit.metinler(model, s, hedef, pcm), hedef) } catch (_: Throwable) { null }
    }

    override fun close() {
        try { komut?.close() } catch (_: Exception) { }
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
            return modelKlasoru(kok)
        }

        /**
         * Zip'in içindeki model klasörü (vosk-model-small-tr-...) ya da doğrudan kök. Türkçe küçük model eski
         * düzende: final.mdl, Gr.fst, HCLr.fst doğrudan klasörde (yeni modellerde am/final.mdl, graph/...).
         */
        fun modelKlasoru(kok: File): File? {
            fun model(d: File) = File(d, "am/final.mdl").exists() || File(d, "final.mdl").exists()
            if (model(kok)) return kok
            return kok.listFiles()?.firstOrNull { it.isDirectory && model(it) }
        }

        /** Modelin bildiği kelimeler: words.txt varsa ondan, yoksa Gr.fst'nin içindeki kelime tablosundan. */
        fun sozluk(klasor: File): Set<String>? {
            for (ad in listOf("graph/words.txt", "words.txt")) {
                val f = File(klasor, ad)
                if (f.exists()) return try { f.useLines { s -> s.map { it.substringBefore(' ') }.toHashSet() } } catch (_: Exception) { null }
            }
            for (ad in listOf("graph/Gr.fst", "Gr.fst")) {
                val f = File(klasor, ad)
                if (f.exists()) return try { fstSozlugu(f) } catch (_: Exception) { null }
            }
            return null
        }

        /** OpenFst ikili dosyasının başındaki giriş kelime tablosunu okur (küçük uçlu). */
        fun fstSozlugu(f: File): Set<String>? {
            DataInputStream(BufferedInputStream(FileInputStream(f), 1 shl 16)).use { g ->
                fun i32(): Int = Integer.reverseBytes(g.readInt())
                fun i64(): Long = java.lang.Long.reverseBytes(g.readLong())
                fun yazi(): String {
                    val n = i32()
                    if (n < 0 || n > 4096) throw IOException("bozuk kelime")
                    val b = ByteArray(n)
                    g.readFully(b)
                    return String(b, Charsets.UTF_8)
                }
                if (i32() != FST_IMZA) return null
                yazi(); yazi() // fst türü, ok türü
                i32() // sürüm
                val bayrak = i32()
                i64(); i64(); i64(); i64() // özellikler, başlangıç, durum ve ok sayısı
                if (bayrak and 1 == 0) return null // kelime tablosu yok
                if (i32() != TABLO_IMZA) return null
                yazi() // tablo adı
                i64() // ilk boş anahtar
                val n = i64()
                if (n <= 0 || n > 5_000_000) return null
                val s = HashSet<String>((n * 2).toInt())
                for (j in 0 until n) { s.add(yazi()); i64() }
                return s
            }
        }

        private const val FST_IMZA = 2125659606
        private const val TABLO_IMZA = 2125658996
    }
}
