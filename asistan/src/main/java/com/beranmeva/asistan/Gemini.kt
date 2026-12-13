package com.beranmeva.asistan

import org.json.JSONArray
import org.json.JSONObject
import java.io.IOException
import java.net.HttpURLConnection
import java.net.SocketTimeoutException
import java.net.URL
import java.net.UnknownHostException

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

    /**
     * İstek gönderir, cevabın düz metnini döndürür.
     * sema verilirse cevap JSON olur; araclar verilirse (ör. google_search) eklenir.
     */
    fun uret(sistem: String?, icerik: JSONArray, sema: JSONObject? = null, araclar: JSONArray? = null): String {
        kesildi = false
        val adaylar = modelAdaylari().toMutableList()
        var sonHata: Exception? = null
        var listelendi = false
        var i = 0
        while (i < adaylar.size) {
            val m = adaylar[i++]
            var dusunmeli = dusunme(m) != null
            var deneme = 0
            while (true) {
                if (kesildi) throw IOException("kesildi")
                try {
                    val govde = govde(sistem, icerik, sema, araclar, if (dusunmeli) dusunme(m) else null)
                    val cevap = istek(m, govde)
                    sonModel = m
                    if (ayar.model.isEmpty()) ayar.calisanModel = m
                    return cevap
                } catch (e: GeminiHata) {
                    sonHata = e
                    // Bazı modeller düşünme ayarını tanımaz: bir kez ayarsız dene.
                    if (e.kod == 400 && dusunmeli && !e.anahtarHatasi) { dusunmeli = false; continue }
                    // Kısa süreli yoğunluk: biraz bekleyip yeniden dene.
                    if ((e.kod == 429 || e.kod >= 500 || e.kod == GeminiHata.KOD_BOS) && deneme < 2) {
                        deneme++
                        Thread.sleep(2000L * deneme)
                        continue
                    }
                    // Model yok / bu modelle olmadı: sıradakine geç. Diğer hatalarda dur.
                    if (e.kod == 404 || (e.kod == 400 && !e.anahtarHatasi)) break
                    throw e
                }
            }
            // Bilinen adların hiçbiri çalışmadıysa hesabın gerçekten kullanabildiği modelleri bul.
            if (i >= adaylar.size && !listelendi && ayar.model.isEmpty()) {
                listelendi = true
                try {
                    adaylar.addAll(modelleriListele(sadeceFlash = true).filter { it !in adaylar }.take(4))
                } catch (_: Exception) { }
            }
        }
        throw sonHata ?: GeminiHata(404, "Kullanılabilir model bulunamadı")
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
            bulunan.sortWith(compareBy<String>({ it.contains("preview") || it.contains("exp") }, { it.contains("lite") }).thenByDescending { it })
            return bulunan
        } finally {
            c.disconnect()
        }
    }

    private fun modelAdaylari(): List<String> {
        if (ayar.model.isNotEmpty()) return listOf(ayar.model)
        return (listOf(ayar.calisanModel) + VARSAYILAN).filter { it.isNotEmpty() }.distinct()
    }

    /** Hızlı cevap için düşünmeyi kıs (model bilinmiyorsa ayar gönderilmez). */
    private fun dusunme(m: String): JSONObject? = when {
        m.startsWith("gemini-2.5") -> JSONObject().put("thinkingBudget", 512)
        m.startsWith("gemini-3") || m.contains("latest") -> JSONObject().put("thinkingLevel", "low")
        else -> null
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

    private fun istek(model: String, govde: JSONObject): String {
        val c: HttpURLConnection
        val txt: String
        val kod: Int
        try {
            c = URL("$ADRES/$model:generateContent").openConnection() as HttpURLConnection
            baglanti = c
            c.requestMethod = "POST"
            c.connectTimeout = 15000
            c.readTimeout = 60000
            c.doOutput = true
            c.setRequestProperty("Content-Type", "application/json; charset=utf-8")
            c.setRequestProperty("x-goog-api-key", ayar.anahtar)
            c.outputStream.use { it.write(govde.toString().toByteArray(Charsets.UTF_8)) }
            kod = c.responseCode
            txt = (if (kod in 200..299) c.inputStream else c.errorStream)?.bufferedReader(Charsets.UTF_8)?.readText() ?: ""
            c.disconnect()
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
        private val VARSAYILAN = listOf("gemini-flash-latest", "gemini-2.5-flash")
    }
}
