package com.beranmeva.asistan

import android.content.Context
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/** Türkçe sesli okuma. soyle(bekle = true) okuma bitene kadar bekler (ana iş parçacığında kullanma). */
class Ses(c: Context) : TextToSpeech.OnInitListener {

    private val tts = TextToSpeech(c.applicationContext, this)
    @Volatile private var hazir = false
    private val hazirOldu = CountDownLatch(1)
    private val bekleyenler = ConcurrentHashMap<String, CountDownLatch>()
    private var sayac = 0
    // Ana iş parçacığından, motor hazır olmadan istenen cümle (hazır olunca okunur).
    @Volatile private var ertelenen: String? = null

    /** Konuşma başlayınca/bitince balonun rengini değiştirmek için. */
    var konusuyor: ((Boolean) -> Unit)? = null

    override fun onInit(durum: Int) {
        if (durum == TextToSpeech.SUCCESS) {
            tts.language = Locale("tr", "TR")
            tts.setSpeechRate(1.1f) // biraz hızlı: cevaplar daha çabuk biter
            tts.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                override fun onStart(id: String?) { konusuyor?.invoke(true) }
                override fun onDone(id: String?) { bitir(id) }
                @Deprecated("eski API")
                override fun onError(id: String?) { bitir(id) }
                override fun onError(id: String?, kod: Int) { bitir(id) }
                override fun onStop(id: String?, kesildi: Boolean) { bitir(id) }
            })
            hazir = true
            ertelenen?.let { ertelenen = null; tts.speak(it, TextToSpeech.QUEUE_ADD, null, "ilk") }
        }
        hazirOldu.countDown()
    }

    private fun bitir(id: String?) {
        if (id != null) bekleyenler.remove(id)?.countDown()
        if (bekleyenler.isEmpty()) konusuyor?.invoke(false)
    }

    fun soyle(metin: String, bekle: Boolean = false) {
        val t = metin.replace(Regex("[*_#`]"), "").trim()
        if (t.isEmpty()) return
        if (!hazir) {
            if (Looper.myLooper() == Looper.getMainLooper()) { ertelenen = t; return }
            hazirOldu.await(3, TimeUnit.SECONDS)
        }
        if (!hazir) return
        val id: String
        synchronized(this) { id = "s" + (++sayac) }
        val kilit = CountDownLatch(1)
        bekleyenler[id] = kilit
        if (tts.speak(t, TextToSpeech.QUEUE_ADD, null, id) != TextToSpeech.SUCCESS) { bekleyenler.remove(id); return }
        if (bekle) kilit.await(minOf(60_000L, 4000L + t.length * 120L), TimeUnit.MILLISECONDS)
    }

    /** Sıradaki bütün cümleler okunana kadar bekler (ana iş parçacığında kullanma). */
    fun bitmesiniBekle(enCok: Long = 60_000) {
        val bas = System.currentTimeMillis()
        Thread.sleep(150)
        while (System.currentTimeMillis() - bas < enCok && (bekleyenler.isNotEmpty() || (hazir && tts.isSpeaking))) Thread.sleep(100)
        Thread.sleep(250) // hoparlörün yankısı sönsün
    }

    fun sus() {
        try { tts.stop() } catch (_: Exception) { }
        bekleyenler.values.forEach { it.countDown() }
        bekleyenler.clear()
        konusuyor?.invoke(false)
    }

    fun kapat() {
        sus()
        try { tts.shutdown() } catch (_: Exception) { }
    }
}
