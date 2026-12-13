package com.beranmeva.asistan

import android.Manifest
import android.app.Activity
import android.content.Context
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
 * Dinleme paneli (sürekli dinleme kapalıyken). O anki uygulamanın üstünde altta açılır,
 * mikrofonu uygulamanın kendisi dinler (Android'in ses tanıma servisi kullanılmaz);
 * söylenenin ses kaydını servise verip kapanır. Kayıt Gemini'ye ses olarak gider.
 */
class DinleActivity : Activity() {

    companion object {
        const val ISTEK = "istek"
        const val SORU = "soru"
        private var acik: WeakReference<DinleActivity>? = null

        /** Servis durdurulunca açık paneli kapatır. */
        fun kapat() {
            Handler(Looper.getMainLooper()).post { acik?.get()?.teslim(null) }
        }
    }

    private var istek = 0
    @Volatile private var teslimEdildi = false
    private var izinBekleniyor = false
    @Volatile private var kayitVar = false
    @Volatile private var erkenBitir = false
    @Volatile private var klavyeModu = false
    @Volatile private var konusmaBasladi = false
    private val h = Handler(Looper.getMainLooper())
    private val zamanAsimi = Runnable { teslim(null) }

    private lateinit var durumYazi: TextView
    private lateinit var halka: Halka
    private lateinit var klavyeKutu: LinearLayout
    private lateinit var giris: EditText

    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()

    override fun onCreate(b: Bundle?) {
        super.onCreate(b)
        istek = intent.getIntExtra(ISTEK, 0)
        acik = WeakReference(this)
        AsistanServisi.ornek?.dinlemeAcik = true

        // Sürekli dinleme açık ama kapanmışsa (ör. telefon yeniden başladı) uygulama öndeyken yeniden başlat.
        if (Ayarlar(this).surekli && KulakServisi.ornek == null &&
            checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) KulakServisi.baslat(this)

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
        kok.addView(kart, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.BOTTOM))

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
        // Konuşurken dokun: "bitti, gönder". Duyamadıysa dokun: yeniden dinle.
        halka.setOnClickListener { if (kayitVar) erkenBitir = true else if (!teslimEdildi) basla() }
        kart.addView(halka, LinearLayout.LayoutParams(dp(104), dp(104)))

        durumYazi = TextView(this)
        durumYazi.textSize = 16f
        durumYazi.setTextColor(0xFF374151.toInt())
        durumYazi.gravity = Gravity.CENTER
        durumYazi.setPadding(0, dp(10), 0, dp(4))
        kart.addView(durumYazi)

        // Klavyeyle yazma (gürültülü ortam ya da mikrofon yoksa)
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
        sira.addView(View(this), LinearLayout.LayoutParams(dp(12), 1))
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
        if (kayitVar || teslimEdildi) return
        h.removeCallbacks(zamanAsimi)
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            izinBekleniyor = true
            durumYazi.text = "Mikrofon izni gerekiyor"
            requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 5)
            return
        }
        klavyeModu = false
        erkenBitir = false
        konusmaBasladi = false
        kayitVar = true
        durumYazi.text = "Dinliyorum… konuş"
        halka.dinliyor = true
        AsistanServisi.ornek?.isit() // kullanıcı konuşurken Gemini bağlantısı hazırlansın
        Thread {
            val mik = Mikrofon()
            if (!mik.ac()) {
                kayitVar = false
                h.post { durumYazi.text = "Mikrofon açılamadı. Yazarak söyleyebilirsin."; klavyeyeGec() }
                return@Thread
            }
            val pcm = try {
                Cumle.yakala({ mik.oku(it) }, Vad(), 8000, { teslimEdildi || klavyeModu }, { erkenBitir },
                    { s, basladi ->
                        h.post {
                            halka.seviye = s
                            if (basladi && !konusmaBasladi) { konusmaBasladi = true; durumYazi.text = "Dinliyorum… (bitince sus ya da halkaya dokun)" }
                        }
                    })
            } finally { mik.kapat() }
            kayitVar = false
            h.post {
                halka.dinliyor = false
                if (teslimEdildi || klavyeModu) return@post
                if (pcm == null) duyamadim()
                else { durumYazi.text = "Tamam"; teslim(Soz(wav = Wav.yap(pcm))) }
            }
        }.start()
    }

    private fun duyamadim() {
        durumYazi.text = "Duyamadım. Tekrar denemek için mikrofona dokun."
        h.removeCallbacks(zamanAsimi)
        h.postDelayed(zamanAsimi, 8000)
    }

    private fun klavyeyeGec() {
        klavyeModu = true
        halka.dinliyor = false
        h.removeCallbacks(zamanAsimi)
        klavyeKutu.visibility = View.VISIBLE
        giris.requestFocus()
        (getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager).showSoftInput(giris, InputMethodManager.SHOW_IMPLICIT)
    }

    private fun yaziyiGonder() {
        val t = giris.text.toString().trim()
        if (t.isNotEmpty()) teslim(Soz(metin = t))
    }

    override fun onRequestPermissionsResult(kod: Int, izinler: Array<out String>, sonuc: IntArray) {
        super.onRequestPermissionsResult(kod, izinler, sonuc)
        izinBekleniyor = false
        if (sonuc.isNotEmpty() && sonuc[0] == PackageManager.PERMISSION_GRANTED) basla()
        else { durumYazi.text = "Mikrofon izni verilmedi. Yazarak söyleyebilirsin."; klavyeyeGec() }
    }

    /** Sonucu servise bir kez verir ve kapanır. */
    fun teslim(soz: Soz?) {
        if (teslimEdildi) return
        teslimEdildi = true
        h.removeCallbacksAndMessages(null)
        AsistanServisi.ornek?.duyuldu(istek, soz)
        finish()
        @Suppress("DEPRECATION")
        overridePendingTransition(0, 0)
    }

    override fun onStop() {
        super.onStop()
        // Kullanıcı başka yere geçtiyse (ana ekran tuşu gibi) vazgeçilmiş say.
        if (!izinBekleniyor && !isChangingConfigurations) teslim(null)
    }

    override fun onDestroy() {
        teslim(null)
        if (acik?.get() === this) acik = null
        AsistanServisi.ornek?.dinlemeAcik = false
        super.onDestroy()
    }

    /** Mikrofon halkası: ses yükseldikçe büyür. */
    private class Halka(c: Context) : View(c) {
        var seviye = 0f
            set(v) { field = field * 0.5f + v * 0.5f; invalidate() }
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
                c.drawCircle(cx, cy, r * (0.66f + 0.34f * seviye), p)
            }
            p.color = if (dinliyor) 0xFFEF4444.toInt() else 0xFF6366F1.toInt()
            c.drawCircle(cx, cy, r * 0.60f, p)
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
