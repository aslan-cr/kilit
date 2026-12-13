package com.beranmeva.asistan

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import org.vosk.Model
import org.vosk.Recognizer
import java.util.concurrent.Callable
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlin.math.ceil
import kotlin.math.log10
import kotlin.math.sqrt

/**
 * Kısa komutları ("YouTube'u aç", "feneri kapat") telefonda anlayan Vosk tanıyıcısı. Sadece telefondaki
 * uygulama adlarından, komut sözlerinden ve "[unk]"tan (bilinmeyen söz) oluşan dar bir kelime listesiyle
 * çalışır; geniş tanımadan çok daha isabetli. Ses, uyandırma tanıyıcısını yavaşlatmasın diye ayrı bir iş
 * parçacığında işlenir. Hiçbir ses dışarı gitmez.
 *
 * Dar listede olmayan sözler sonuçta hiç görünmez ("YouTube'da kedi videosu aç" → "youtube"). Yanlış iş
 * yapılmasın diye tanınan sözlerin konuşmanın hepsini kapsayıp kapsamadığına bakılır; arada tanınmayan
 * konuşma kaldıysa sona "[unk]" eklenir ve komut Gemini'ye bırakılır.
 */
class KomutTanici(private val c: Context, model: Model, private val sozluk: Set<String>, private val uyandirma: List<String>) : AutoCloseable {

    private val is_ = Executors.newSingleThreadExecutor { Thread(it, "komut").apply { isDaemon = true } }
    private val tanima: Recognizer
    private var surum = -1
    private class Kelime(val ad: String, val guven: Double, val bas: Double, val son: Double)
    private val kelimeler = ArrayList<Kelime>()
    /** Bu söyleyişte verilen kareler (kapsama bakmak için) ve tanıyıcının saatinde başladığı an. */
    private val kareler = ArrayList<ShortArray>()
    private var beslenen = 0L
    private var bas = 0.0
    private val uyandirmaSozlukte = uyandirma.all { it in sozluk }

    init {
        val liste = HizliKomut.uygulamalar(c)
        surum = HizliKomut.surum
        tanima = Recognizer(model, Mikrofon.HIZ.toFloat(), dilbilgisi(liste))
        tanima.setWords(true)
    }

    private fun dilbilgisi(liste: List<HizliKomut.Uygulama>): String =
        JSONArray(HizliKomut.dilbilgisiKelimeleri(liste, sozluk, uyandirma)).toString()

    /** Uygulama listesi değiştiyse (yeni uygulama yüklendi) kelime listesini yenile. */
    private fun guncelle() {
        if (surum == HizliKomut.surum) return
        surum = HizliKomut.surum
        try { tanima.setGrammar(dilbilgisi(HizliKomut.uygulamalar(c))) } catch (_: Exception) { }
    }

    fun basla(onceki: List<ShortArray>) {
        val kopya = onceki.map { it.copyOf() }
        is_.execute {
            guncelle()
            tanima.reset()
            kelimeler.clear()
            kareler.clear()
            bas = beslenen.toDouble() / Mikrofon.HIZ
            for (p in kopya) besleIc(p)
        }
    }

    fun besle(k: ShortArray) {
        val x = k.copyOf()
        is_.execute { besleIc(x) }
    }

    fun iptal() {
        is_.execute { tanima.reset(); kelimeler.clear(); kareler.clear() }
    }

    /** Söylenenin sonu: kelimeler ve güvenleri (en çok 2 sn beklenir). */
    fun bitir(): List<Pair<String, Double>>? = try {
        is_.submit(Callable {
            ekle(tanima.finalResult)
            val l = kapsamaBak()
            kelimeler.clear()
            kareler.clear()
            l
        }).get(2, TimeUnit.SECONDS)
    } catch (_: Exception) { null }

    private fun besleIc(k: ShortArray) {
        beslenen += k.size
        if (kareler.size < EN_COK_KARE) kareler.add(k)
        if (tanima.acceptWaveForm(k, k.size)) ekle(tanima.result)
    }

    /** Tanınan sözler; uyandırma sözünden sonra tanınmayan konuşma kaldıysa sonuna "[unk]" eklenir. */
    private fun kapsamaBak(): List<Pair<String, Double>> {
        val l = kelimeler.map { it.ad to it.guven }
        if (kareler.isEmpty() || kelimeler.isEmpty()) return l
        fun kare(t: Double) = ((t - bas) * 1000 / Mikrofon.KARE_MS)
        val ses = DoubleArray(kareler.size) { db(kareler[it]) }
        val taban = ses.sorted()[ses.size / 5]
        // Uyandırma sözü (varsa) ve öncesi sayılmaz; sözün kuyruğu için biraz daha atlanır
        val n = uyandirma.size
        var u = -1
        for (i in 0..kelimeler.size - n) if ((0 until n).all { kelimeler[i + it].ad == uyandirma[it] }) { u = i + n - 1; break }
        val sonra = if (u >= 0) kelimeler.subList(u + 1, kelimeler.size) else kelimeler
        val ilk = when {
            u >= 0 -> ceil(kare(kelimeler[u].son)).toInt() + ATLA
            !uyandirmaSozlukte && sonra.isNotEmpty() -> kare(sonra[0].bas).toInt()
            else -> 0
        }
        var acik = 0
        for (f in maxOf(0, ilk) until kareler.size) {
            if (ses[f] <= taban + 12 || ses[f] <= -52) continue
            if (sonra.none { f >= kare(it.bas) - PAY && f <= kare(it.son) + PAY }) acik++
        }
        return if (acik > KAPSAM) l + ("[unk]" to 0.0) else l
    }

    private fun db(k: ShortArray): Double {
        var t = 0.0
        for (x in k) t += x.toDouble() * x
        val rms = sqrt(t / k.size)
        return if (rms < 1.0) -96.0 else 20 * log10(rms / 32768.0)
    }

    private fun ekle(json: String) {
        try {
            val r = JSONObject(json).optJSONArray("result") ?: return
            for (i in 0 until r.length()) {
                val w = r.getJSONObject(i)
                kelimeler.add(Kelime(w.optString("word"), w.optDouble("conf", 1.0), w.optDouble("start", 0.0), w.optDouble("end", 0.0)))
            }
        } catch (_: Exception) { }
    }

    companion object {
        /** Kapsama: uyandırma sözünün kuyruğu (0,3 sn), sözcük kenarı payı (0,14 sn), izin verilen tanınmayan konuşma (0,2 sn). */
        private const val ATLA = 15
        private const val PAY = 7
        private const val KAPSAM = 10
        private const val EN_COK_KARE = 1500 // 30 sn: 8 sn bekleme + 15 sn konuşma sığsın
    }

    override fun close() {
        is_.shutdownNow()
        try { is_.awaitTermination(1, TimeUnit.SECONDS) } catch (_: Exception) { }
        try { tanima.close() } catch (_: Exception) { }
    }
}
