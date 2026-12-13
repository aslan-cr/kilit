package com.beranmeva.asistan

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.ColorStateList
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.view.Gravity
import android.view.View
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import java.lang.ref.WeakReference

/**
 * Dinleme paneli. O anki uygulamanın üstünde altta açılır, söyleneni yazıya çevirip
 * servise verir ve kapanır. Mikrofonu bu ekran açıkken kullanırız (Android arka planda izin vermez).
 */
class DinleActivity : Activity() {

    companion object {
        const val ISTEK = "istek"
        const val SORU = "soru"
        private var acik: WeakReference<DinleActivity>? = null

        /** Servis durdurulunca açık paneli kapatır. */
        fun kapat() {
            Handler(Looper.getMainLooper()).post { acik?.get()?.let { it.teslim(null) } }
        }
    }

    private var istek = 0
    private var teslimEdildi = false
    private var izinBekleniyor = false
    private var tanima: SpeechRecognizer? = null
    private val h = Handler(Looper.getMainLooper())
    private val zamanAsimi = Runnable { teslim(null) }

    private lateinit var durumYazi: TextView
    private lateinit var duyulan: TextView
    private lateinit var halka: Halka
    private lateinit var klavyeKutu: LinearLayout
    private lateinit var giris: EditText

    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()

    override fun onCreate(b: Bundle?) {
        super.onCreate(b)
        istek = intent.getIntExtra(ISTEK, 0)
        acik = WeakReference(this)
        AsistanServisi.ornek?.dinlemeAcik = true

        val kok = FrameLayout(this)
        kok.setBackgroundColor(0x55000000)
        kok.setOnClickListener { teslim(null) }

        val kart = LinearLayout(this)
        kart.orientation = LinearLayout.VERTICAL
        kart.gravity = Gravity.CENTER_HORIZONTAL
        kart.isClickable = true
        val bg = GradientDrawable()
        bg.setColor(Color.WHITE)
        bg.cornerRadii = floatArrayOf(dp(28).toFloat(), dp(28).toFloat(), dp(28).toFloat(), dp(28).toFloat(), 0f, 0f, 0f, 0f)
        kart.background = bg
        kart.setPadding(dp(22), dp(20), dp(22), dp(26))
        val klp = FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.BOTTOM)
        kok.addView(kart, klp)

        val soru = intent.getStringExtra(SORU)
        if (!soru.isNullOrBlank()) {
            val q = TextView(this)
            q.text = soru
            q.textSize = 17f
            q.setTypeface(null, Typeface.BOLD)
            q.setTextColor(0xFF1E1B4B.toInt())
            q.gravity = Gravity.CENTER
            q.setPadding(0, 0, 0, dp(10))
            kart.addView(q)
        }

        halka = Halka(this)
        halka.setOnClickListener { if (!teslimEdildi) basla() }
        kart.addView(halka, LinearLayout.LayoutParams(dp(96), dp(96)))

        durumYazi = TextView(this)
        durumYazi.textSize = 15f
        durumYazi.setTextColor(0xFF6B7280.toInt())
        durumYazi.gravity = Gravity.CENTER
        durumYazi.setPadding(0, dp(8), 0, 0)
        kart.addView(durumYazi)

        duyulan = TextView(this)
        duyulan.textSize = 21f
        duyulan.setTextColor(0xFF111827.toInt())
        duyulan.gravity = Gravity.CENTER
        duyulan.setPadding(0, dp(6), 0, dp(6))
        kart.addView(duyulan)

        // Klavyeyle yazma (gürültülü ortam ya da ses tanıma yoksa)
        klavyeKutu = LinearLayout(this)
        klavyeKutu.orientation = LinearLayout.HORIZONTAL
        klavyeKutu.visibility = View.GONE
        giris = EditText(this)
        giris.hint = "Ne yapayım?"
        giris.setSingleLine()
        giris.imeOptions = EditorInfo.IME_ACTION_SEND
        giris.setOnEditorActionListener { _, a, _ -> if (a == EditorInfo.IME_ACTION_SEND) { yaziyiGonder(); true } else false }
        klavyeKutu.addView(giris, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        klavyeKutu.addView(dugme("Gönder", true) { yaziyiGonder() })
        kart.addView(klavyeKutu, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))

        val sira = LinearLayout(this)
        sira.orientation = LinearLayout.HORIZONTAL
        sira.gravity = Gravity.CENTER
        sira.setPadding(0, dp(12), 0, 0)
        sira.addView(dugme("Klavye", false) { klavyeyeGec() })
        val ara = View(this)
        sira.addView(ara, LinearLayout.LayoutParams(dp(12), 1))
        sira.addView(dugme("Vazgeç", false) { teslim(null) })
        kart.addView(sira)

        setContentView(kok)
        basla()
    }

    private fun dugme(yazi: String, dolu: Boolean, tik: () -> Unit): TextView {
        val b = TextView(this)
        b.text = yazi
        b.textSize = 15f
        b.setTypeface(null, Typeface.BOLD)
        b.gravity = Gravity.CENTER
        val mor = 0xFF4F46E5.toInt()
        b.setTextColor(if (dolu) Color.WHITE else mor)
        b.setPadding(dp(20), dp(11), dp(20), dp(11))
        val sekil = GradientDrawable()
        sekil.cornerRadius = dp(22).toFloat()
        sekil.setColor(if (dolu) mor else 0xFFEEF2FF.toInt())
        b.background = RippleDrawable(ColorStateList.valueOf(0x33000000), sekil, null)
        b.setOnClickListener { tik() }
        return b
    }

    private fun basla() {
        h.removeCallbacks(zamanAsimi)
        h.postDelayed(zamanAsimi, 90_000)
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            izinBekleniyor = true
            durumYazi.text = "Mikrofon izni gerekiyor"
            requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 5)
            return
        }
        if (!SpeechRecognizer.isRecognitionAvailable(this)) {
            durumYazi.text = "Bu telefonda ses tanıma yok (Google uygulaması gerekli). Yazarak söyleyebilirsin."
            klavyeyeGec()
            return
        }
        tanima?.destroy()
        val r = SpeechRecognizer.createSpeechRecognizer(this)
        tanima = r
        r.setRecognitionListener(object : RecognitionListener {
            override fun onReadyForSpeech(p: Bundle?) { durumYazi.text = "Dinliyorum…"; halka.dinliyor = true }
            override fun onBeginningOfSpeech() { }
            override fun onRmsChanged(v: Float) { halka.seviye = ((v + 2f) / 12f).coerceIn(0f, 1f) }
            override fun onBufferReceived(b: ByteArray?) { }
            override fun onEndOfSpeech() { durumYazi.text = "Anlıyorum…"; halka.dinliyor = false }
            override fun onPartialResults(b: Bundle?) {
                val t = b?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()
                if (!t.isNullOrBlank()) duyulan.text = t
            }
            override fun onResults(b: Bundle?) {
                val t = b?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()
                if (t.isNullOrBlank()) { duyamadim(); return }
                duyulan.text = t
                h.postDelayed({ teslim(t) }, 250)
            }
            override fun onError(kod: Int) {
                halka.dinliyor = false
                when (kod) {
                    SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> duyamadim()
                    SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> { durumYazi.text = "Mikrofon izni yok"; klavyeyeGec() }
                    SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> { durumYazi.text = "Ses tanıma için internet gerekli"; klavyeyeGec() }
                    else -> { durumYazi.text = "Ses tanınamadı (kod $kod). Tekrar dokun ya da yaz."; }
                }
            }
            override fun onEvent(t: Int, b: Bundle?) { }
        })
        val i = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
        i.putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
        i.putExtra(RecognizerIntent.EXTRA_LANGUAGE, "tr-TR")
        i.putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
        i.putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
        i.putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, 1500L)
        i.putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, packageName)
        durumYazi.text = "Hazırlanıyor…"
        duyulan.text = ""
        r.startListening(i)
    }

    private fun duyamadim() {
        durumYazi.text = "Duyamadım. Tekrar denemek için mikrofona dokun."
        halka.dinliyor = false
        h.removeCallbacks(zamanAsimi)
        h.postDelayed(zamanAsimi, 8000)
    }

    private fun klavyeyeGec() {
        tanima?.cancel()
        halka.dinliyor = false
        h.removeCallbacks(zamanAsimi)
        klavyeKutu.visibility = View.VISIBLE
        giris.requestFocus()
        (getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager).showSoftInput(giris, InputMethodManager.SHOW_IMPLICIT)
    }

    private fun yaziyiGonder() {
        val t = giris.text.toString().trim()
        if (t.isNotEmpty()) teslim(t)
    }

    override fun onRequestPermissionsResult(kod: Int, izinler: Array<out String>, sonuc: IntArray) {
        super.onRequestPermissionsResult(kod, izinler, sonuc)
        izinBekleniyor = false
        if (sonuc.isNotEmpty() && sonuc[0] == PackageManager.PERMISSION_GRANTED) basla()
        else { durumYazi.text = "Mikrofon izni verilmedi. Yazarak söyleyebilirsin."; klavyeyeGec() }
    }

    /** Sonucu servise bir kez verir ve kapanır. */
    fun teslim(metin: String?) {
        if (teslimEdildi) return
        teslimEdildi = true
        h.removeCallbacksAndMessages(null)
        try { tanima?.cancel() } catch (_: Exception) { }
        AsistanServisi.ornek?.duyuldu(istek, metin)
        finish()
        overridePendingTransition(0, 0)
    }

    override fun onStop() {
        super.onStop()
        // Kullanıcı başka yere geçtiyse (ana ekran tuşu gibi) vazgeçilmiş say.
        if (!izinBekleniyor && !isChangingConfigurations) teslim(null)
    }

    override fun onDestroy() {
        teslim(null)
        tanima?.destroy()
        tanima = null
        if (acik?.get() === this) acik = null
        AsistanServisi.ornek?.dinlemeAcik = false
        super.onDestroy()
    }

    /** Mikrofon halkası: ses yükseldikçe büyür. */
    private class Halka(c: Context) : View(c) {
        var seviye = 0f
            set(v) { field = field * 0.6f + v * 0.4f; invalidate() }
        var dinliyor = false
            set(v) { field = v; invalidate() }
        private val p = Paint(Paint.ANTI_ALIAS_FLAG)

        override fun onDraw(c: Canvas) {
            val cx = width / 2f
            val cy = height / 2f
            val r = minOf(width, height) / 2f
            p.style = Paint.Style.FILL
            if (dinliyor) {
                p.color = 0x33EF4444
                c.drawCircle(cx, cy, r * (0.70f + 0.30f * seviye), p)
            }
            p.color = if (dinliyor) 0xFFEF4444.toInt() else 0xFF6366F1.toInt()
            c.drawCircle(cx, cy, r * 0.62f, p)
            // mikrofon
            p.color = Color.WHITE
            val mw = r * 0.22f
            val mh = r * 0.46f
            c.drawRoundRect(cx - mw / 2, cy - mh * 0.75f, cx + mw / 2, cy + mh * 0.25f, mw / 2, mw / 2, p)
            p.style = Paint.Style.STROKE
            p.strokeWidth = r * 0.06f
            p.strokeCap = Paint.Cap.ROUND
            c.drawArc(cx - mw * 0.95f, cy - mh * 0.45f, cx + mw * 0.95f, cy + mh * 0.42f, 0f, 180f, false, p)
            c.drawLine(cx, cy + mh * 0.42f, cx, cy + mh * 0.62f, p)
        }
    }
}
