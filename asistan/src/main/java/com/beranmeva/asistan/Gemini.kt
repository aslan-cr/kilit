package com.beranmeva.asistan

import android.os.SystemClock
import org.json.JSONArray
import org.json.JSONObject
import java.io.IOException
import java.net.HttpURLConnection
import java.net.SocketTimeoutException
import java.net.URL
import java.net.UnknownHostException
import java.util.concurrent.ConcurrentHashMap

/** Gemini'den gelen hata. kod: HTTP kodu; eksi değerler bizim koyduğumuz durumlar. */
class GeminiHata(val kod: Int, mesaj: String, val durum: String = "") : Exception(mesaj) {
    val anahtarHatasi: Boolean
        get() = kod == 401 || kod == 403 || (message ?: "").contains("API key", ignoreCase = true)

    /** Kullanıcıya sesli okunacak açıklama. */
    fun insanca(): String = when {
        anahtarHatasi -> "Gemini anahtarı geçersiz ya da izni yok. Sesli Asistan uygulamasını açıp anahtarı kontrol et."
        kod == 429 -> "Gemini kotası doldu. Biraz sonra tekrar dene."
        kod >= 500 -> "Gemini şu an cevap vermiyor. Biraz sonra tekrar dene."
        kod == KOD_INTERNET -> "İnternet bağlantısı yok gibi görünüyor."
        kod == KOD_ZAMAN -> "Gemini çok geç cevap verdi. Tekrar dene."
        kod == KOD_ENGEL -> "Gemini bu isteğe cevap vermedi."
        else -> "Gemini ile konuşurken bir sorun oldu."
    }

    companion object {
        const val KOD_INTERNET = -1
        const val KOD_ZAMAN = -2
        const val KOD_ENGEL = -3
        const val KOD_BOS = -4
    }
}

/**
 * Gemini API istemcisi (dış kitaplık yok). Model otomatik seçilir: önce son çalışan,
 * sonra sabit adlar, onlar da yoksa hesabın kullanabildiği flash modelleri listeden bulunur.
 */
class Gemini(private val ayar: Ayarlar) {

    @Volatile private var baglanti: HttpURLConnection? = null
    @Volatile var kesildi = false
        private set

    /** Süren isteği yarıda keser (kullanıcı "dur" dediğinde). */
    fun kes() {
        kesildi = true
        try { baglanti?.disconnect() } catch (_: Exception) { }
    }

    /** Hangi modelin cevap verdiği (ayarlar ekranında gösterilir). */
    @Volatile var sonModel = ""
        private set

    /** Model adı|hızlı -> kabul edilen düşünme ayarının sırası. */
    private val kabulEdilen = ConcurrentHashMap<String, Int>()
    @Volatile private var sonIstek = 0L
    @Volatile private var sonIsitma = 0L

    /**
     * İstek gönderir, cevabın düz metnini döndürür.
     * sema verilirse cevap JSON olur; araclar verilirse (ör. google_search) eklenir.
     * hizli: düşünmeyi en aza indir (ilk adım: çoğu zaman "şunu aç" gibi kolay bir karar).
     */
    fun uret(sistem: String?, icerik: JSONArray, sema: JSONObject? = null, araclar: JSONArray? = null, hizli: Boolean = false): String {
        kesildi = false
        val adaylar = modelAdaylari().toMutableList()
        var sonHata: Exception? = null
        var listelendi = false
        var i = 0
        while (i < adaylar.size) {
            val m = adaylar[i++]
            val secenek = dusunmeSecenekleri(m, hizli)
            val anahtar = "$m|$hizli"
            var s = kabulEdilen[anahtar] ?: 0
            var deneme = 0
            while (true) {
                if (kesildi) throw IOException("kesildi")
                try {
                    val govde = govde(sistem, icerik, sema, araclar, secenek[s])
                    val cevap = istek(m, govde, if (araclar != null) 30_000 else 20_000)
                    kabulEdilen[anahtar] = s
                    dinlenen.remove(m)
                    sonModel = m
                    sonIstek = SystemClock.elapsedRealtime()
                    if (ayar.model.isEmpty()) ayar.calisanModel = m
                    return cevap
                } catch (e: GeminiHata) {
                    sonHata = e
                    // Anahtar, internet ya da içerik sorunu: başka model denemek işe yaramaz.
                    if (e.anahtarHatasi || e.kod == GeminiHata.KOD_INTERNET || e.kod == GeminiHata.KOD_ENGEL) throw e
                    // Bu model bu düşünme ayarını tanımıyor: sıradaki ayarı dene (sonuncusu ayarsız).
                    if (e.kod == 400 && s < secenek.size - 1 && dusunmeHatasi(e)) { s++; continue }
                    // Bu isteği (ör. arama aracını) bu model kabul etmiyor: atlamadan sıradaki modele geç.
                    if (e.kod == 400) break
                    // Boş cevap: aynı modelle bir kez daha.
                    if (e.kod == GeminiHata.KOD_BOS && deneme < 1) { deneme++; continue }
                    // Yoğunluk / geç cevap: başka model varsa hiç beklemeden ona geç; yoksa kısa bekleyip bir kez daha dene.
                    if ((e.kod >= 500 || e.kod == GeminiHata.KOD_ZAMAN) && i >= adaylar.size && deneme < 1) {
                        deneme++
                        Thread.sleep(1500)
                        continue
                    }
                    // Kota doldu, model yok, yoğun ya da çok yavaş: bir süre bu modeli atla, sıradakine geç.
                    dinlendir(m, e.kod)
                    break
                }
            }
            // Bilinen adların hiçbiri çalışmadıysa hesabın gerçekten kullanabildiği modelleri bul.
            if (i >= adaylar.size && !listelendi) {
                listelendi = true
                try {
                    adaylar.addAll(modelleriListele(sadeceFlash = true).filter { it !in adaylar }.take(4))
                } catch (_: Exception) { }
            }
        }
        throw sonHata ?: GeminiHata(404, "Kullanılabilir model bulunamadı")
    }

    private fun dusunmeHatasi(e: GeminiHata): Boolean {
        val m = e.message ?: ""
        return m.contains("think", ignoreCase = true) || m.contains("budget", ignoreCase = true)
    }

    /** Hata veren modeli bir süre denemeyelim (her istekte aynı hatayı beklemek yavaşlatır). */
    private fun dinlendir(m: String, kod: Int) {
        val sure = when (kod) {
            404 -> 60 * 60_000L        // bu hesapta yok
            429 -> 60_000L             // dakikalık kota doldu
            else -> 2 * 60_000L        // yoğun ya da çok yavaş
        }
        dinlenen[m] = SystemClock.elapsedRealtime() + sure
    }

    /**
     * Bağlantıyı önceden kurar (DNS + şifreli el sıkışma). Kullanıcı konuşurken çağrılır;
     * asıl istek gelince hazır bağlantı kullanıldığı için ilk cevap yarım saniye kadar erken gelir.
     */
    fun isit() {
        if (ayar.anahtar.isEmpty()) return
        val simdi = SystemClock.elapsedRealtime()
        if (simdi - sonIstek < 45_000 || simdi - sonIsitma < 5_000) return
        sonIsitma = simdi
        try {
            val m = modelAdaylari().firstOrNull() ?: return
            val c = URL("$ADRES/$m").openConnection() as HttpURLConnection
            c.connectTimeout = 10000
            c.readTimeout = 10000
            c.setRequestProperty("x-goog-api-key", ayar.anahtar)
            val kod = c.responseCode
            // Cevabı sonuna kadar okuyup kapatınca bağlantı havuza döner (disconnect çağrılmaz).
            (if (kod in 200..299) c.inputStream else c.errorStream)?.use { it.readBytes() }
            if (kod in 200..299) sonIstek = SystemClock.elapsedRealtime()
        } catch (_: Exception) { }
    }

    /** Hesabın kullanabildiği metin modelleri (yeni ve kararlı olanlar önce). */
    fun modelleriListele(sadeceFlash: Boolean): List<String> {
        val c = URL("$ADRES?pageSize=200").openConnection() as HttpURLConnection
        try {
            c.connectTimeout = 15000
            c.readTimeout = 20000
            c.setRequestProperty("x-goog-api-key", ayar.anahtar)
            val kod = c.responseCode
            val txt = (if (kod in 200..299) c.inputStream else c.errorStream)?.bufferedReader(Charsets.UTF_8)?.readText() ?: ""
            if (kod !in 200..299) throw hataOku(kod, txt)
            val arr = JSONObject(txt).optJSONArray("models") ?: JSONArray()
            val bulunan = mutableListOf<String>()
            for (j in 0 until arr.length()) {
                val m = arr.getJSONObject(j)
                val ad = m.optString("name").removePrefix("models/")
                val yontem = m.optJSONArray("supportedGenerationMethods")
                var uretir = false
                if (yontem != null) for (q in 0 until yontem.length()) if (yontem.getString(q) == "generateContent") uretir = true
                if (!uretir || !ad.startsWith("gemini")) continue
                if (listOf("image", "tts", "live", "audio", "embedding", "robotics", "computer-use").any { ad.contains(it) }) continue
                if (sadeceFlash && (!ad.contains("flash") || ad.contains("exp") || ad.contains("thinking"))) continue
                bulunan.add(ad)
            }
            // Kararlı ve hızlı (lite) modeller önce
            bulunan.sortWith(compareBy<String>({ it.contains("preview") || it.contains("exp") }, { !it.contains("lite") }).thenByDescending { it })
            return bulunan
        } finally {
            c.disconnect()
        }
    }

    /**
     * Denenecek modeller: kullanıcının seçtiği (varsa), son çalışan hızlı model, sonra hızlı modeller.
     * Seçilen model hata verirse de hızlı modellere düşülür; kullanıcı bir şey söyleyip cevapsız kalmasın.
     */
    private fun modelAdaylari(): List<String> {
        val l = ArrayList<String>()
        if (ayar.model.isNotEmpty()) l.add(ayar.model)
        if (ayar.calisanModel in VARSAYILAN) l.add(ayar.calisanModel)
        l.addAll(VARSAYILAN)
        val simdi = SystemClock.elapsedRealtime()
        val hepsi = l.distinct()
        return hepsi.filter { (dinlenen[it] ?: 0L) < simdi }.ifEmpty { hepsi }
    }

    /**
     * Denenecek düşünme ayarları, sırayla (model birini tanımazsa sıradaki; sonuncusu ayarsız).
     * Hangisinin kabul edildiği model başına hatırlanır, yani deneme bir kez yaşanır.
     */
    private fun dusunmeSecenekleri(m: String, hizli: Boolean): List<JSONObject?> {
        fun butce(b: Int) = JSONObject().put("thinkingBudget", b)
        fun seviye(s: String) = JSONObject().put("thinkingLevel", s)
        return when {
            // Lite modellerde "low" da 1-1,5 sn sürüyor; "minimal" hızlandırmıyor ama yanlış karar verdiriyor.
            m.contains("lite") && (m.startsWith("gemini-3") || m.contains("latest")) -> listOf(seviye("low"), butce(512), null)
            m.startsWith("gemini-2.5") -> if (hizli) listOf(butce(0), butce(128), null) else listOf(butce(512), null)
            m.startsWith("gemini-3") || m.contains("latest") ->
                if (hizli) listOf(seviye("minimal"), seviye("low"), butce(0), null) else listOf(seviye("low"), butce(512), null)
            else -> listOf(null)
        }
    }

    private fun govde(sistem: String?, icerik: JSONArray, sema: JSONObject?, araclar: JSONArray?, dusun: JSONObject?): JSONObject {
        val gen = JSONObject()
        if (sema != null) {
            gen.put("responseMimeType", "application/json")
            gen.put("responseSchema", sema)
        }
        if (dusun != null) gen.put("thinkingConfig", dusun)
        val g = JSONObject().put("contents", icerik).put("generationConfig", gen)
        if (sistem != null) g.put("systemInstruction", JSONObject().put("parts", JSONArray().put(JSONObject().put("text", sistem))))
        if (araclar != null) g.put("tools", araclar)
        return g
    }

    private fun istek(model: String, govde: JSONObject, okumaSuresi: Int): String {
        val c: HttpURLConnection
        val txt: String
        val kod: Int
        try {
            c = URL("$ADRES/$model:generateContent").openConnection() as HttpURLConnection
            baglanti = c
            c.requestMethod = "POST"
            c.connectTimeout = 10000
            c.readTimeout = okumaSuresi
            c.doOutput = true
            c.setRequestProperty("Content-Type", "application/json; charset=utf-8")
            c.setRequestProperty("x-goog-api-key", ayar.anahtar)
            c.outputStream.use { it.write(govde.toString().toByteArray(Charsets.UTF_8)) }
            kod = c.responseCode
            // use{} akışı kapatır; disconnect çağrılmadığı için bağlantı sonraki istek için açık kalır.
            txt = (if (kod in 200..299) c.inputStream else c.errorStream)?.use { it.bufferedReader(Charsets.UTF_8).readText() } ?: ""
        } catch (e: UnknownHostException) {
            throw GeminiHata(GeminiHata.KOD_INTERNET, "internet yok")
        } catch (e: SocketTimeoutException) {
            if (kesildi) throw IOException("kesildi")
            throw GeminiHata(GeminiHata.KOD_ZAMAN, "zaman aşımı")
        } catch (e: IOException) {
            if (kesildi) throw e
            throw GeminiHata(GeminiHata.KOD_INTERNET, e.message ?: "bağlantı hatası")
        } finally {
            baglanti = null
        }
        if (kod !in 200..299) throw hataOku(kod, txt)

        val j = JSONObject(txt)
        val adaylar = j.optJSONArray("candidates")
        if (adaylar == null || adaylar.length() == 0) {
            val neden = j.optJSONObject("promptFeedback")?.optString("blockReason") ?: ""
            throw GeminiHata(GeminiHata.KOD_ENGEL, "cevap yok $neden")
        }
        val aday = adaylar.getJSONObject(0)
        val parcalar = aday.optJSONObject("content")?.optJSONArray("parts")
        val sb = StringBuilder()
        if (parcalar != null) for (k in 0 until parcalar.length()) {
            val p = parcalar.getJSONObject(k)
            if (!p.optBoolean("thought")) sb.append(p.optString("text"))
        }
        if (sb.isBlank()) {
            val neden = aday.optString("finishReason")
            if (neden == "SAFETY" || neden == "PROHIBITED_CONTENT" || neden == "BLOCKLIST") throw GeminiHata(GeminiHata.KOD_ENGEL, "engellendi $neden")
            throw GeminiHata(GeminiHata.KOD_BOS, "boş cevap $neden")
        }
        return sb.toString()
    }

    private fun hataOku(kod: Int, txt: String): GeminiHata {
        val e = try { JSONObject(txt).optJSONObject("error") } catch (_: Exception) { null }
        return GeminiHata(kod, e?.optString("message")?.take(200) ?: "HTTP $kod", e?.optString("status") ?: "")
    }

    companion object {
        private const val ADRES = "https://generativelanguage.googleapis.com/v1beta/models"
        /**
         * Hızlı modeller (Aralık 2026 ölçümü, ses + ekran listesiyle tek adım): flash-lite-latest ~1,3 sn,
         * 3.5-flash-lite ~1,2 sn, 3.1-flash-lite ~2 sn, 3-flash-preview ~2 sn. "gemini-flash-latest" aynı isteği
         * 20-55 sn'de bitiriyor ya da yoğunluk hatası veriyordu; gemini-2.5-flash yeni hesaplara kapandı.
         */
        private val VARSAYILAN = listOf("gemini-flash-lite-latest", "gemini-3.5-flash-lite", "gemini-3.1-flash-lite", "gemini-3-flash-preview")
        /** Model adı -> bu zamana kadar denenmesin (kota, yoğunluk, yok). */
        private val dinlenen = ConcurrentHashMap<String, Long>()
    }
}
