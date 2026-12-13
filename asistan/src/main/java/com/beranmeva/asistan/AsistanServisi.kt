package com.beranmeva.asistan

import android.accessibilityservice.AccessibilityButtonController
import android.accessibilityservice.AccessibilityService
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.text.TextUtils
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.WindowManager
import android.view.accessibility.AccessibilityEvent
import android.widget.TextView
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.TimeUnit
import kotlin.math.abs

enum class Durum { BOSTA, DINLIYOR, DUSUNUYOR, YAPIYOR, KONUSUYOR }

/**
 * Erişilebilirlik servisi: ekrandaki mikrofon balonunu gösterir, dokununca dinler,
 * isteği Ajan'a verir. Ekran yalnızca kullanıcı bir şey istediğinde okunur.
 */
class AsistanServisi : AccessibilityService() {

    companion object {
        @Volatile var ornek: AsistanServisi? = null
            private set
        /** Konuşmanın devamı sayılması için iki istek arasındaki en uzun süre. */
        private const val DEVAM_SURESI = 3 * 60 * 1000L
    }

    lateinit var ayar: Ayarlar
        private set
    lateinit var ses: Ses
        private set
    lateinit var gemini: Gemini
        private set

    private val ana = Handler(Looper.getMainLooper())
    private lateinit var wm: WindowManager

    @Volatile var iptal = false
        private set
    @Volatile private var calisiyor = false
    @Volatile private var sonOlay = 0L
    private var hafiza = Ajan.Hafiza()
    private val eller by lazy { Eller(this) }

    // Dinleme isteği: DinleActivity sonucu buraya bırakır.
    private class Cevap(val soz: Soz?)
    @Volatile private var bekleyenIstek = 0
    @Volatile private var bekleyenKuyruk: ArrayBlockingQueue<Cevap>? = null
    private var istekSayaci = 0
    @Volatile var dinlemeAcik = false

    private var balon: BalonGorunumu? = null
    private var balonLp: WindowManager.LayoutParams? = null
    private var yazi: TextView? = null
    private var yaziLp: WindowManager.LayoutParams? = null
    private var mevcutDurum = Durum.BOSTA
    @Volatile private var konusmaVar = false
    private val yaziGizle = Runnable { yazi?.visibility = View.GONE }
    private var dugmeGeriCagri: AccessibilityButtonController.AccessibilityButtonCallback? = null

    override fun onServiceConnected() {
        super.onServiceConnected()
        ayar = Ayarlar(this)
        ses = Ses(this)
        gemini = Gemini(ayar)
        wm = getSystemService(WINDOW_SERVICE) as WindowManager
        ornek = this
        ses.konusuyor = { k ->
            konusmaVar = k
            durum(mevcutDurum)
        }
        balonuGuncelle()
        // Sürekli dinleme açıksa (ör. telefon yeniden başladı) dinlemeyi geri aç.
        if (ayar.surekli) ana.postDelayed({ kulagiAc() }, 1500)
        // Gezinme çubuğundaki erişilebilirlik düğmesi / kısayol da asistanı başlatsın.
        if (Build.VERSION.SDK_INT >= 26) {
            val cb = object : AccessibilityButtonController.AccessibilityButtonCallback() {
                override fun onClicked(c: AccessibilityButtonController) { tetikle() }
            }
            dugmeGeriCagri = cb
            try { accessibilityButtonController.registerAccessibilityButtonCallback(cb, ana) } catch (_: Exception) { }
        }
    }

    override fun onAccessibilityEvent(e: AccessibilityEvent?) {
        if (e?.packageName?.toString() == packageName) return
        sonOlay = SystemClock.uptimeMillis()
    }

    override fun onInterrupt() { }

    override fun onUnbind(intent: Intent?): Boolean {
        kapat()
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        kapat()
        super.onDestroy()
    }

    private fun kapat() {
        if (ornek !== this) return
        ornek = null
        iptal = true
        try { gemini.kes() } catch (_: Exception) { }
        bekleyenKuyruk?.offer(Cevap(null))
        balonuKaldir()
        try { ses.kapat() } catch (_: Exception) { }
        if (Build.VERSION.SDK_INT >= 26) dugmeGeriCagri?.let { try { accessibilityButtonController.unregisterAccessibilityButtonCallback(it) } catch (_: Exception) { } }
    }

    // ---------------- Başlat / durdur ----------------

    val calisiyorMu: Boolean get() = calisiyor
    val konusuyorMu: Boolean get() = konusmaVar

    /** Balona ya da "Konuş" düğmesine dokunulunca. Çalışıyorsa durdurur. */
    fun tetikle() {
        if (calisiyor) durdur() else baslat(null)
    }

    /** Sürekli dinleme "Asistan" sözünü ve ardından gelen komutu duydu. */
    fun sesliKomut(soz: Soz) {
        ana.post { if (calisiyor) durdur() else baslat(soz) }
    }

    /** Sürekli dinleme açık ama servis çalışmıyorsa, görünmez ekran üzerinden açar (Android mikrofon kuralı). */
    fun kulagiAc() {
        if (!ayar.surekli || KulakServisi.ornek != null) return
        if (checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) != android.content.pm.PackageManager.PERMISSION_GRANTED) return
        try {
            startActivity(Intent(this, BaslatActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION or Intent.FLAG_ACTIVITY_EXCLUDE_FROM_RECENTS))
        } catch (_: Exception) { }
    }

    private fun baslat(hazir: Soz?) {
        if (calisiyor) return
        if (ayar.anahtar.isEmpty() && hazir?.sifreAdaylari == null) {
            ses.soyle("Önce Sesli Asistan uygulamasını açıp Gemini anahtarını gir.")
            ayarlariAc()
            return
        }
        calisiyor = true
        iptal = false
        ses.sus()
        ana.removeCallbacks(yaziGizle)
        Thread {
            try {
                var soz: Soz? = hazir ?: dinle(null)
                if (soz == null || (soz.bos && soz.sifreAdaylari == null)) {
                    if (!iptal) anlat("Bir şey duyamadım")
                    soz = null
                }
                var devam = 0
                while (soz != null && !iptal) {
                    // Kilit ekranında söylenen şifre: telefonda doğrulanıp girilir, Gemini'ye hiç gitmez
                    val sifre = soz.sifreAdaylari
                    if (sifre != null) { kilidiAc(sifre); break }
                    val simdi = System.currentTimeMillis()
                    if (simdi - hafiza.sonKullanim > DEVAM_SURESI || hafiza.turlar.size > 60) hafiza = Ajan.Hafiza()
                    // "YouTube'u aç" gibi kısa bir komutu telefon kendisi anladıysa Gemini'yi beklemeden yap.
                    if (!soz.takip && hizliYap(soz)) break
                    if (soz.metin != null) anlat("“${soz.metin}”") else if (!soz.takip) anlat("Anlamaya çalışıyorum…")
                    val cevapVerdi = Ajan(this).calis(soz, hafiza)
                    // Sürekli dinlemede sesli bir cevaptan sonra kısa bir süre "Asistan" demeden devam edilebilir
                    // (en çok 5 kez üst üste; söz asistana değilse ya da sessiz biterse dinleme kapanır).
                    val kulak = KulakServisi.ornek ?: break
                    if (iptal || !cevapVerdi || ++devam > 5) break
                    ses.bitmesiniBekle()
                    if (iptal) break
                    durum(Durum.DINLIYOR)
                    soz = kulak.dinle(5000, bipli = false, takip = true)
                    if (iptal) soz = null
                }
            } catch (e: Exception) {
                if (!iptal) { anlat("Bir hata oldu"); ses.soyle("Bir hata oldu, tekrar dener misin?") }
            } finally {
                calisiyor = false
                durum(Durum.BOSTA)
                ana.postDelayed(yaziGizle, 6000)
            }
        }.start()
    }

    fun durdur() {
        iptal = true
        ses.sus()
        try { gemini.kes() } catch (_: Exception) { }
        bekleyenKuyruk?.offer(Cevap(null))
        KulakServisi.ornek?.dinlemeyiIptal()
        DinleActivity.kapat()
        anlat("Durdurdum")
        durum(Durum.BOSTA)
    }

    private fun ayarlariAc() {
        try {
            startActivity(Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (_: Exception) { }
    }

    /**
     * Kullanıcıyı dinler, söylediğini (ses kaydı ya da yazı) döndürür; vazgeçerse null.
     * Sürekli dinleme açıksa onun mikrofonu kullanılır (bip sesinden sonra konuş),
     * değilse o an açık uygulamanın üstünde dinleme paneli açılır. Ana iş parçacığında çağrılmamalı.
     */
    fun dinle(soru: String?): Soz? {
        durum(Durum.DINLIYOR)
        isit()
        KulakServisi.ornek?.let { k ->
            anlat(soru ?: "Dinliyorum…")
            return k.dinle(8000, bipli = true)
        }
        val kuyruk = ArrayBlockingQueue<Cevap>(1)
        val id: Int
        synchronized(this) { id = ++istekSayaci }
        bekleyenIstek = id
        bekleyenKuyruk = kuyruk
        ana.post {
            try {
                startActivity(Intent(this, DinleActivity::class.java)
                    .putExtra(DinleActivity.ISTEK, id)
                    .putExtra(DinleActivity.SORU, soru)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION or Intent.FLAG_ACTIVITY_EXCLUDE_FROM_RECENTS))
            } catch (_: Exception) { kuyruk.offer(Cevap(null)) }
        }
        val c = try { kuyruk.poll(120, TimeUnit.SECONDS) } catch (_: InterruptedException) { null }
        bekleyenKuyruk = null
        DinleActivity.kapat()
        // Panel kapanıp alttaki uygulama geri gelsin.
        val bas = SystemClock.uptimeMillis()
        while (dinlemeAcik && SystemClock.uptimeMillis() - bas < 2000) Thread.sleep(50)
        Thread.sleep(250)
        return c?.soz?.takeIf { !it.bos }
    }

    /** Kullanıcı konuşurken Gemini bağlantısını arka planda hazırlar. */
    fun isit() {
        Thread { try { gemini.isit() } catch (_: Exception) { } }.start()
    }

    /**
     * Telefonun kendi yazıya dökümünden kısa bir komut anlaşıldıysa (uygulama aç, fener, ses) hemen yapar.
     * Yapamazsa ya da emin değilse false döner ve istek her zamanki gibi Gemini'ye gider.
     */
    private fun hizliYap(soz: Soz): Boolean {
        val kelimeler = soz.kelimeler ?: return false
        val k = try { HizliKomut.coz(kelimeler, HizliKomut.uygulamalar(this)) } catch (_: Exception) { null } ?: return false
        if (iptal) return false
        durum(Durum.YAPIYOR)
        val sonuc = try {
            when (k.tur) {
                HizliKomut.Tur.UYGULAMA -> eller.paketAc(k.paket, k.ad)
                HizliKomut.Tur.FENER -> eller.fener(k.acik)
                HizliKomut.Tur.SES -> when (k.yon) {
                    "kapat" -> eller.sesSeviyesi("kapat")
                    "kis" -> eller.sesSeviyesi("asagi")
                    else -> { eller.sesSeviyesi("ac"); eller.sesSeviyesi("yukari") }
                }
            }
        } catch (_: Exception) { return false } // ör. Rahatsız Etmeyin açıkken ses değişmez: Gemini'ye bırak
        if (sonuc.contains("amadı") || sonuc.contains("yok") || sonuc.contains("açamam")) return false
        anlat(sonuc.replaceFirstChar { it.titlecase() })
        // Bir sonraki istek bunun devamı olabilir ("şimdi kedi videosu ara"): Gemini ne yapıldığını bilsin.
        val duyulan = kelimeler.joinToString(" ") { it.first }
        hafiza.not = "(Önceki isteği telefon kendisi yaptı: “$duyulan” → $sonuc)"
        hafiza.sonKullanim = System.currentTimeMillis()
        return true
    }

    /**
     * Kilit ekranına söylenen şifreyi girer. Yalnızca kayıtlı izle tutan aday girilir; tutmazsa hiç denenmez
     * (yanlış denemeler telefonu kilitler). Şifre söylenmeden "kilidi aç" dendiyse bir kez sorar.
     */
    private fun kilidiAc(ilk: List<String>) {
        durum(Durum.YAPIYOR)
        var pin = SesliKilit.dogrula(this, ilk)
        // "Kilidi aç" gibi şifresiz söz (en olası tahminde 3'ten az rakam): şifreyi sor
        val desen = SesliKilit.desen(this)
        val ne = if (desen) "Desenini" else "Şifreni"
        if (pin == null && (ilk.firstOrNull()?.length ?: 0) < 3 && KulakServisi.ornek != null && !iptal) {
            ses.soyle("$ne söyle", bekle = true)
            if (iptal) return
            pin = dinle("$ne söyle")?.sifreAdaylari?.let { SesliKilit.dogrula(this, it) }
        }
        if (iptal) return
        if (pin == null) {
            val o = if (desen) "Deseni" else "Şifreyi"
            anlat("$o anlayamadım")
            ses.soyle("$o anlayamadım. Telefon kilitlenmesin diye denemedim, tekrar söyler misin?")
            return
        }
        anlat("Kilit açılıyor…")
        durum(Durum.YAPIYOR)
        when (try { SesliKilit.gir(this, pin) } catch (_: Exception) { SesliKilit.Sonuc.OLMADI }) {
            SesliKilit.Sonuc.ACILDI -> anlat("Kilit açıldı")
            SesliKilit.Sonuc.EKRAN_YOK -> {
                val o = if (desen) "Desen" else "Şifre"
                anlat("$o ekranını bulamadım")
                ses.soyle("$o ekranını bulamadım. Ekranı yukarı kaydırıp tekrar söyler misin?")
            }
            SesliKilit.Sonuc.OLMADI -> {
                anlat("Kilit açılmadı")
                ses.soyle(if (desen) "Deseni çizdim ama kilit açılmadı." else "Şifreyi girdim ama kilit açılmadı.")
            }
        }
    }

    /** DinleActivity sonucu bildirir. */
    fun duyuldu(istek: Int, soz: Soz?) {
        if (istek == bekleyenIstek) bekleyenKuyruk?.offer(Cevap(soz))
    }

    /** Ekranda olaylar kesilene kadar bekler (en az enAz, en çok 3 sn). */
    fun sakinlesmeyiBekle(enAz: Long) {
        val bas = SystemClock.uptimeMillis()
        Thread.sleep(enAz)
        while (SystemClock.uptimeMillis() - bas < 3000) {
            if (SystemClock.uptimeMillis() - sonOlay > 450) break
            Thread.sleep(100)
        }
    }

    // ---------------- Balon ve durum yazısı ----------------

    fun durum(d: Durum) {
        ana.post {
            mevcutDurum = d
            // Boştayken konuşuyorsa (son cevabı okurken) yeşil kalsın.
            balon?.durum = if (d == Durum.BOSTA && konusmaVar) Durum.KONUSUYOR else d
        }
    }

    /** Balonun yanındaki küçük kutuda ne yaptığını yazar. */
    fun anlat(metin: String) {
        ana.post {
            val t = yazi ?: return@post
            t.text = metin
            t.visibility = View.VISIBLE
            ana.removeCallbacks(yaziGizle)
            yaziyiKonumla()
            if (!calisiyor) ana.postDelayed(yaziGizle, 6000)
        }
    }

    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()

    /** Ayar değişince (ana ekrandan) balonu göster/gizle. */
    fun balonuGuncelle() {
        ana.post {
            if (ayar.balon) balonuKur() else balonuKaldir()
        }
    }

    private fun balonuKur() {
        if (balon != null) return
        val boyut = dp(60)
        val ekran = Ekran.boyut(this)
        val lp = WindowManager.LayoutParams(
            boyut, boyut,
            WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT,
        )
        lp.gravity = Gravity.TOP or Gravity.START
        lp.x = if (ayar.balonX >= 0) ayar.balonX else ekran.x - boyut - dp(4)
        lp.y = if (ayar.balonY >= 0) ayar.balonY else ekran.y * 6 / 10
        sinirIcinde(lp, ekran.x, ekran.y)

        val b = BalonGorunumu(this)
        b.contentDescription = "Sesli Asistan: konuşmak için dokun"
        b.setOnTouchListener(BalonDokunus(lp))
        try { wm.addView(b, lp) } catch (_: Exception) { return }
        balon = b
        balonLp = lp

        // Durum yazısı: dokunuşları geçirir, balonun yanında durur.
        val t = TextView(this)
        t.setTextColor(Color.WHITE)
        t.textSize = 14f
        t.typeface = Typeface.DEFAULT_BOLD
        t.maxLines = 4
        t.ellipsize = TextUtils.TruncateAt.END
        t.maxWidth = dp(250)
        t.setPadding(dp(14), dp(10), dp(14), dp(10))
        val bg = GradientDrawable()
        bg.setColor(0xE61E1B4B.toInt())
        bg.cornerRadius = dp(16).toFloat()
        t.background = bg
        t.visibility = View.GONE
        val ylp = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT, WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE,
            PixelFormat.TRANSLUCENT,
        )
        ylp.gravity = Gravity.TOP or Gravity.START
        try { wm.addView(t, ylp) } catch (_: Exception) { }
        yazi = t
        yaziLp = ylp
        yaziyiKonumla()
    }

    private fun balonuKaldir() {
        balon?.let { try { wm.removeView(it) } catch (_: Exception) { } }
        yazi?.let { try { wm.removeView(it) } catch (_: Exception) { } }
        balon = null
        yazi = null
    }

    private fun sinirIcinde(lp: WindowManager.LayoutParams, W: Int, H: Int) {
        lp.x = lp.x.coerceIn(0, maxOf(0, W - lp.width))
        lp.y = lp.y.coerceIn(dp(24), maxOf(dp(24), H - lp.height - dp(24)))
    }

    private fun yaziyiKonumla() {
        val t = yazi ?: return
        val lp = yaziLp ?: return
        val b = balonLp ?: return
        val W = Ekran.boyut(this).x
        t.measure(View.MeasureSpec.makeMeasureSpec(dp(250), View.MeasureSpec.AT_MOST), View.MeasureSpec.UNSPECIFIED)
        val g = t.measuredWidth
        val solda = b.x + b.width / 2 > W / 2
        lp.x = if (solda) maxOf(0, b.x - g - dp(6)) else minOf(W - g, b.x + b.width + dp(6))
        lp.y = maxOf(0, b.y + b.height / 2 - t.measuredHeight / 2)
        try { wm.updateViewLayout(t, lp) } catch (_: Exception) { }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        val lp = balonLp ?: return
        val e = Ekran.boyut(this)
        sinirIcinde(lp, e.x, e.y)
        try { balon?.let { wm.updateViewLayout(it, lp) } } catch (_: Exception) { }
        yaziyiKonumla()
    }

    /** Balon: dokun = konuş/durdur, sürükle = taşı (kenara yapışır), uzun bas = ayarlar. */
    private inner class BalonDokunus(private val lp: WindowManager.LayoutParams) : View.OnTouchListener {
        private var ilkX = 0f
        private var ilkY = 0f
        private var basX = 0
        private var basY = 0
        private var tasiniyor = false
        private val esik = ViewConfiguration.get(this@AsistanServisi).scaledTouchSlop
        private val uzunBasis = Runnable { if (!tasiniyor) { balon?.performHapticFeedback(android.view.HapticFeedbackConstants.LONG_PRESS); uzunBasildi = true; ayarlariAc() } }
        private var uzunBasildi = false

        override fun onTouch(v: View, e: MotionEvent): Boolean {
            when (e.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    ilkX = e.rawX; ilkY = e.rawY; basX = lp.x; basY = lp.y
                    tasiniyor = false
                    uzunBasildi = false
                    ana.postDelayed(uzunBasis, 700)
                    v.isPressed = true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = e.rawX - ilkX
                    val dy = e.rawY - ilkY
                    if (!tasiniyor && (abs(dx) > esik || abs(dy) > esik)) { tasiniyor = true; ana.removeCallbacks(uzunBasis) }
                    if (tasiniyor) {
                        lp.x = basX + dx.toInt()
                        lp.y = basY + dy.toInt()
                        try { wm.updateViewLayout(v, lp) } catch (_: Exception) { }
                        yaziyiKonumla()
                    }
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    ana.removeCallbacks(uzunBasis)
                    v.isPressed = false
                    val ekran = Ekran.boyut(this@AsistanServisi)
                    if (tasiniyor) {
                        // En yakın kenara yapış
                        lp.x = if (lp.x + lp.width / 2 > ekran.x / 2) ekran.x - lp.width - dp(4) else dp(4)
                        sinirIcinde(lp, ekran.x, ekran.y)
                        try { wm.updateViewLayout(v, lp) } catch (_: Exception) { }
                        ayar.balonX = lp.x
                        ayar.balonY = lp.y
                        yaziyiKonumla()
                    } else if (!uzunBasildi && e.actionMasked == MotionEvent.ACTION_UP) {
                        v.performClick()
                        tetikle()
                    }
                }
            }
            return true
        }
    }
}
