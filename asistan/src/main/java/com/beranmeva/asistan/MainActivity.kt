package com.beranmeva.asistan

import android.Manifest
import android.app.Activity
import android.app.AlertDialog
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.text.InputType
import android.view.Gravity
import android.view.View
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.Switch
import android.widget.TextView
import android.widget.Toast
import org.json.JSONArray
import org.json.JSONObject

/** Kurulum ve ayarlar ekranı: anahtar, izinler, seçenekler, örnekler, gizlilik. */
class MainActivity : Activity() {

    private lateinit var ayar: Ayarlar
    private val ui = Handler(Looper.getMainLooper())

    private lateinit var anahtarDurum: TextView
    private lateinit var mikDurum: TextView
    private lateinit var mikDugme: TextView
    private lateinit var erisimDurum: TextView
    private lateinit var erisimDugme: TextView
    private lateinit var modelYazi: TextView
    private lateinit var konusDugme: TextView
    private lateinit var surekliAnahtar: Switch
    private lateinit var kulakDurum: TextView
    private lateinit var kilitDurum: TextView
    private val kulakYenile = object : Runnable {
        override fun run() { kulakDurumunuYaz(); ui.postDelayed(this, 1500) }
    }

    private val MOR = 0xFF4F46E5.toInt()
    private val YESIL = 0xFF15803D.toInt()
    private val TURUNCU = 0xFFB45309.toInt()
    private val GRI = 0xFF64748B.toInt()

    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()

    private fun yuvarlak(renk: Int, r: Int, kenar: Int = 0): GradientDrawable {
        val g = GradientDrawable()
        g.setColor(renk)
        g.cornerRadius = dp(r).toFloat()
        if (kenar != 0) g.setStroke(dp(1), kenar)
        return g
    }

    private fun lp(ust: Int): LinearLayout.LayoutParams {
        val p = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
        p.topMargin = dp(ust)
        return p
    }

    private fun kart(baslik: String): LinearLayout {
        val c = LinearLayout(this)
        c.orientation = LinearLayout.VERTICAL
        c.background = yuvarlak(Color.WHITE, 18, 0xFFE2E8F0.toInt())
        c.setPadding(dp(16), dp(16), dp(16), dp(16))
        c.elevation = dp(2).toFloat()
        c.layoutParams = lp(14)
        val t = TextView(this)
        t.text = baslik
        t.textSize = 17f
        t.setTypeface(null, Typeface.BOLD)
        t.setTextColor(0xFF1E1B4B.toInt())
        c.addView(t)
        return c
    }

    private fun yazi(metin: String, boy: Float = 14f, renk: Int = 0xFF334155.toInt()): TextView {
        val t = TextView(this)
        t.text = metin
        t.textSize = boy
        t.setTextColor(renk)
        t.setLineSpacing(0f, 1.15f)
        t.layoutParams = lp(6)
        return t
    }

    private fun dugme(metin: String, renk: Int, dolu: Boolean = true, tik: () -> Unit): TextView {
        val b = TextView(this)
        b.text = metin
        b.textSize = 16f
        b.gravity = Gravity.CENTER
        b.setTypeface(null, Typeface.BOLD)
        b.setTextColor(if (dolu) Color.WHITE else renk)
        b.setPadding(dp(16), dp(13), dp(16), dp(13))
        val sekil = if (dolu) yuvarlak(renk, 14) else yuvarlak(Color.WHITE, 14, renk)
        b.background = RippleDrawable(ColorStateList.valueOf(0x33000000), sekil, yuvarlak(Color.WHITE, 14))
        b.isClickable = true
        b.layoutParams = lp(10)
        b.setOnClickListener { tik() }
        return b
    }

    private fun anahtarSatiri(metin: String, acik: Boolean, degisti: (Boolean) -> Unit): Switch {
        val s = Switch(this)
        s.text = metin
        s.textSize = 15f
        s.setTextColor(0xFF334155.toInt())
        s.isChecked = acik
        s.layoutParams = lp(10)
        s.setOnCheckedChangeListener { _, b -> degisti(b) }
        return s
    }

    override fun onCreate(b: Bundle?) {
        super.onCreate(b)
        ayar = Ayarlar(this)
        window.statusBarColor = 0xFF3730A3.toInt()

        val kok = LinearLayout(this)
        kok.orientation = LinearLayout.VERTICAL
        kok.setBackgroundColor(0xFFF1F5F9.toInt())

        // Başlık
        val bas = LinearLayout(this)
        bas.orientation = LinearLayout.VERTICAL
        val hg = GradientDrawable(GradientDrawable.Orientation.TL_BR, intArrayOf(0xFF3730A3.toInt(), 0xFF4F46E5.toInt(), 0xFF7C3AED.toInt()))
        hg.cornerRadii = floatArrayOf(0f, 0f, 0f, 0f, dp(26).toFloat(), dp(26).toFloat(), dp(26).toFloat(), dp(26).toFloat())
        bas.background = hg
        bas.setPadding(dp(22), dp(26), dp(22), dp(24))
        val baslik = TextView(this)
        baslik.text = "Sesli Asistan"
        baslik.textSize = 27f
        baslik.setTypeface(null, Typeface.BOLD)
        baslik.setTextColor(Color.WHITE)
        bas.addView(baslik)
        val alt = TextView(this)
        alt.text = "Gemini ile konuş, telefonu senin yerine kullansın: uygulama açar, dokunur, yazar, kaydırır, sorularını cevaplar."
        alt.textSize = 14f
        alt.setTextColor(0xFFE0E7FF.toInt())
        alt.setPadding(0, dp(6), 0, 0)
        bas.addView(alt)
        konusDugme = dugme("🎤  Konuş", Color.WHITE, dolu = false) { konus() }
        konusDugme.setTextColor(MOR)
        bas.addView(konusDugme)
        kok.addView(bas)

        val kaydirma = ScrollView(this)
        val icerik = LinearLayout(this)
        icerik.orientation = LinearLayout.VERTICAL
        icerik.setPadding(dp(16), dp(4), dp(16), dp(28))
        kaydirma.addView(icerik)
        kok.addView(kaydirma, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))

        // 1. Gemini anahtarı
        val k1 = kart("1. Gemini anahtarı")
        k1.addView(yazi("Google AI Studio'dan ücretsiz bir API anahtarı al ve buraya yapıştır. Anahtar sadece bu telefonda saklanır."))
        val giris = EditText(this)
        giris.hint = "AIza…"
        giris.setSingleLine()
        giris.inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
        if (ayar.anahtar.isNotEmpty()) giris.setText(ayar.anahtar)
        giris.layoutParams = lp(8)
        k1.addView(giris)
        anahtarDurum = yazi("", 14f, GRI)
        k1.addView(anahtarDurum)
        k1.addView(dugme("Kaydet ve dene", MOR) {
            ayar.anahtar = giris.text.toString()
            dene()
        })
        k1.addView(dugme("Anahtar al (aistudio.google.com)", MOR, dolu = false) {
            ac(Intent(Intent.ACTION_VIEW, Uri.parse("https://aistudio.google.com/apikey")))
        })
        icerik.addView(k1)

        // 2. Mikrofon
        val k2 = kart("2. Mikrofon izni")
        k2.addView(yazi("Söylediklerini duyabilmek için. Uygulama mikrofonu kendisi dinler; Android'in ses tanıma servisi kullanılmaz."))
        mikDurum = yazi("")
        k2.addView(mikDurum)
        mikDugme = dugme("Mikrofon izni ver", MOR) { requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 3) }
        k2.addView(mikDugme)
        icerik.addView(k2)

        // 3. Erişilebilirlik
        val k3 = kart("3. Ekranı kontrol etme izni")
        k3.addView(yazi("Ekrandaki yazıları okuyup senin yerine dokunabilmesi için Ayarlar > Erişilebilirlik > Yüklü uygulamalar > Sesli Asistan'ı aç. Açınca ekranın kenarında mikrofon balonu çıkar."))
        erisimDurum = yazi("")
        k3.addView(erisimDurum)
        erisimDugme = dugme("Erişilebilirlik ayarlarını aç", MOR) { erisilebilirlikAc() }
        k3.addView(erisimDugme)
        k3.addView(yazi("Anahtar gri ve açılmıyorsa (Android 13 ve üstü): Uygulama bilgisi > sağ üstteki ⋮ > \"Kısıtlanmış ayarlara izin ver\", sonra tekrar dene.", 13f, GRI))
        k3.addView(dugme("Uygulama bilgisini aç", MOR, dolu = false) {
            ac(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
        })
        icerik.addView(k3)

        // Ayarlar
        val k4 = kart("Ayarlar")
        k4.addView(anahtarSatiri("Ekranda mikrofon balonu", ayar.balon) { ayar.balon = it; AsistanServisi.ornek?.balonuGuncelle() })
        k4.addView(yazi("Balona dokun: konuş. Çalışırken dokun: dur. Sürükle: taşı. Uzun bas: bu ekran.", 13f, GRI))
        k4.addView(anahtarSatiri("Ekran görüntüsü de gönder (daha akıllı, biraz yavaş)", ayar.goruntu) { ayar.goruntu = it })
        if (Build.VERSION.SDK_INT < 30) k4.addView(yazi("Bu Android sürümünde ekran görüntüsü alınamaz; sadece ekrandaki yazılar kullanılır.", 13f, GRI))
        modelYazi = yazi("")
        k4.addView(modelYazi)
        k4.addView(dugme("Model seç", MOR, dolu = false) { modelSec() })
        icerik.addView(k4)

        // Sürekli dinleme
        val kS = kart("Sürekli dinleme (“Asistan” de)")
        kS.addView(yazi("Açınca balona dokunmana gerek kalmaz: “Asistan” de, bip sesinden sonra ne istediğini söyle. " +
            "Ya da tek nefeste: “Asistan, YouTube'u aç”. Asistan çalışırken “Asistan” dersen durur. Cevaptan sonra birkaç saniye " +
            "“Asistan” demeden devam edebilirsin (“peki ya yarın?”)."))
        kS.addView(yazi("Ses, uygulamanın kendi mikrofonuyla dinlenir ve “Asistan” sözü telefonun içinde, internetsiz aranır; " +
            "bu söz duyulana kadar hiçbir ses dışarı gitmez. Android, sürekli dinleyen her uygulama için bildirim ve ekranın " +
            "köşesinde yeşil mikrofon işareti gösterir; bu kapatılamaz.", 13f, GRI))
        surekliAnahtar = anahtarSatiri("Sürekli dinle", ayar.surekli) { surekliDegisti(it) }
        kS.addView(surekliAnahtar)
        kS.addView(anahtarSatiri("Ekran kapalıyken de dinle (daha çok pil harcar)", ayar.ekranKapaliyken) {
            ayar.ekranKapaliyken = it
            if (ayar.surekli) { KulakServisi.durdur(this); ui.postDelayed({ KulakServisi.baslat(this) }, 400) }
        })
        val sozGiris = EditText(this)
        sozGiris.hint = "Uyandırma sözü"
        sozGiris.setSingleLine()
        sozGiris.setText(ayar.uyandirmaSozu)
        sozGiris.layoutParams = lp(8)
        kS.addView(sozGiris)
        kS.addView(dugme("Uyandırma sözünü kaydet", MOR, dolu = false) {
            ayar.uyandirmaSozu = sozGiris.text.toString()
            sozGiris.setText(ayar.uyandirmaSozu)
            if (ayar.surekli) { KulakServisi.durdur(this); ui.postDelayed({ KulakServisi.baslat(this) }, 400) }
            toast("Uyandırma sözü: “${ayar.uyandirmaSozu}”")
        })
        kulakDurum = yazi("", 14f, GRI)
        kS.addView(kulakDurum)
        icerik.addView(kS)

        // Kilidi sesle açma
        val kK = kart("Kilidi sesle aç")
        kK.addView(yazi("Telefon kilitliyken “Asistan, şifre bir iki üç dört” de; asistan şifreni kilit ekranına girer. " +
            "“Asistan, kilidi aç” dersen şifreni sorar. Rakamları tek tek ya da ikişer (“on iki otuz dört”) söyleyebilirsin. " +
            "Desen kullanıyorsan noktaları say: üst sıra 1 2 3, orta 4 5 6, alt 7 8 9; “Asistan, desen bir iki üç altı dokuz” " +
            "de, asistan deseni çizer. Sürekli dinleme açık olmalı; ekran kapalıyken açmak için “Ekran kapalıyken de dinle” " +
            "de açık olmalı."))
        kK.addView(yazi("Şifren telefona açık hâlde kaydedilmez: Android'in güvenli anahtar deposundaki bir anahtarla " +
            "alınmış izi saklanır, uygulama şifreni bilmez; girebilmesi için senin söylemen gerekir. Söylediğin sayılar " +
            "telefonun içinde tanınır, Gemini'ye ya da internete gitmez. Yanlış duyarsa hiç denemez (yanlış denemeler " +
            "telefonu kilitler). Dikkat: şifreni yüksek sesle söylersen yanındakiler duyabilir.", 13f, GRI))
        val kilitGiris = EditText(this)
        kilitGiris.hint = "Ekran şifren (PIN)"
        kilitGiris.inputType = InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_VARIATION_PASSWORD
        kilitGiris.setSingleLine()
        kilitGiris.layoutParams = lp(8)
        kK.addView(kilitGiris)
        kK.addView(yazi("Rakamlı şifre (PIN):", 14f, 0xFF1E1B4B.toInt()))
        kK.addView(dugme("Şifreyi kaydet ve aç", MOR) {
            val pin = kilitGiris.text.toString().trim()
            kilitGiris.setText("")
            if (pin.length !in 4..16 || !pin.all { it in '0'..'9' }) toast("Şifre 4-16 rakam olmalı")
            else {
                val ok = try { SesliKilit.kaydet(this, pin) } catch (_: Exception) { false }
                toast(if (ok) "Kilidi sesle açma açıldı" else "Kaydedilemedi (telefonun güvenli anahtar deposu açılamadı)")
            }
            kilitDurumunuYaz()
        })
        kK.addView(yazi("Ya da desen: kilit desenini aşağıya çiz.", 14f, 0xFF1E1B4B.toInt()))
        val desen = DesenGorunumu(this)
        val desenLp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT)
        desenLp.gravity = Gravity.CENTER_HORIZONTAL
        desenLp.topMargin = dp(8)
        desen.layoutParams = desenLp
        desen.background = yuvarlak(0xFFF1F5F9.toInt(), 14)
        kK.addView(desen)
        kK.addView(dugme("Deseni kaydet ve aç", MOR) {
            val sira = SesliKilit.desenSirasi(desen.sira)
            desen.temizle()
            if (sira == null) { toast("Desen en az 4 noktadan oluşmalı"); return@dugme }
            val ok = try { SesliKilit.kaydet(this, sira, desen = true) } catch (_: Exception) { false }
            if (!ok) { toast("Kaydedilemedi (telefonun güvenli anahtar deposu açılamadı)"); return@dugme }
            kilitDurumunuYaz()
            AlertDialog.Builder(this)
                .setTitle("Desen kaydedildi")
                .setMessage("Telefon kilitliyken şöyle de:\n\n“Asistan, desen ${SesliKilit.okunus(sira)}”\n\n" +
                    "Uygulama bu sırayı saklamaz (yalnızca izini saklar), bir daha gösteremez.")
                .setPositiveButton("Tamam", null)
                .show()
        })
        kK.addView(dugme("Kapat (kaydı sil)", MOR, dolu = false) {
            try { SesliKilit.sil(this) } catch (_: Exception) { }
            toast("Kilidi sesle açma kapandı")
            kilitDurumunuYaz()
        })
        kilitDurum = yazi("", 14f, GRI)
        kK.addView(kilitDurum)
        kilitDurumunuYaz()
        icerik.addView(kK)

        // Örnekler
        val k5 = kart("Neler söyleyebilirsin?")
        k5.addView(yazi(listOf(
            "“YouTube'u aç, kedi videoları ara”",
            "“WhatsApp'ta Ali'ye geliyorum yaz” (göndermeden önce sorar)",
            "“Sabah yedi buçuğa alarm kur”",
            "“Feneri aç” · “Sesi kıs”",
            "“Ekranda ne yazıyor, oku”",
            "“Yarın Kahramanmaraş'ta hava nasıl?”",
            "“Ayarlardan parlaklığı artır”",
            "“Bana bir bilmece sor”",
        ).joinToString("\n")))
        k5.addView(yazi("Üç dakika içinde tekrar konuşursan önceki konuşmayı hatırlar (“peki ya yarın?”).", 13f, GRI))
        icerik.addView(k5)

        // Gizlilik
        val k6 = kart("Gizlilik ve güvenlik")
        k6.addView(yazi(
            "• Asistan sadece sen balona dokunduğunda ya da (sürekli dinlemede) “Asistan” dediğinde çalışır; arka planda ekranı okumaz.\n" +
                "• Dinleme Android'in ses tanıma servisiyle değil, uygulamanın kendi mikrofonuyla yapılır. Sürekli dinlemede sesler telefonun içinde incelenir, “Asistan” duyulmadan dışarı gitmez.\n" +
                "• Çalışırken söylediğin cümlenin ses kaydı, ekrandaki yazılar ve (açıksa) ekran görüntüsü Google Gemini'ye gönderilir. Şifre alanlarının içeriği gönderilmez.\n" +
                "• Ücretsiz Gemini anahtarında Google gönderilenleri ürünlerini geliştirmek için kullanabilir. Banka, özel mesaj gibi ekranlarda asistanı kullanmaman daha iyi.\n" +
                "• Mesaj göndermek, aramak, satın almak, silmek gibi işlerden önce sana sorar.\n" +
                "• Aile Kilidi'ne dokunmaz; Aile Kilidi'nin kilit ekranı açıkken çalışmaz.\n" +
                "• Kilidi sesle açma açıksa, telefonun kilit ekranına yalnızca senin söylediğin ve kayıtlı izle tutan şifreyi girer; bu şifre Gemini'ye gitmez."))
        icerik.addView(k6)

        setContentView(kok)
    }

    override fun onResume() {
        super.onResume()
        yenile()
        ui.post(kulakYenile)
    }

    override fun onPause() {
        ui.removeCallbacks(kulakYenile)
        super.onPause()
    }

    private fun surekliDegisti(acik: Boolean) {
        if (!acik) {
            ayar.surekli = false
            KulakServisi.durdur(this)
            kulakDurumunuYaz()
            return
        }
        if (!Uyandirici.modelVar(this)) {
            toast("Bu sürümde ses modeli yok, sürekli dinleme çalışamaz.")
            surekliAnahtar.isChecked = false
            return
        }
        ayar.surekli = true
        val gerekli = mutableListOf<String>()
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) gerekli.add(Manifest.permission.RECORD_AUDIO)
        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) gerekli.add(Manifest.permission.POST_NOTIFICATIONS)
        if (gerekli.isNotEmpty()) requestPermissions(gerekli.toTypedArray(), 4)
        else KulakServisi.baslat(this)
        if (!servisAcik()) toast("Ekran kontrolünü de aç (3. adım); asistan onunla çalışır.")
        kulakDurumunuYaz()
    }

    private fun kilitDurumunuYaz() {
        val n = try { if (SesliKilit.kayitli(this)) SesliKilit.uzunluk(this) else 0 } catch (_: Exception) { 0 }
        val tur = try { if (SesliKilit.desen(this)) "$n noktalı desen" else "$n haneli şifre" } catch (_: Exception) { "" }
        if (n > 0) { kilitDurum.text = "✓ Açık ($tur kayıtlı)"; kilitDurum.setTextColor(YESIL) }
        else { kilitDurum.text = "Kapalı"; kilitDurum.setTextColor(GRI) }
    }

    private fun kulakDurumunuYaz() {
        val k = KulakServisi.ornek
        when {
            !Uyandirici.modelVar(this) -> { kulakDurum.text = "Bu sürümde ses modeli yok; sürekli dinleme kullanılamaz."; kulakDurum.setTextColor(TURUNCU) }
            k != null -> {
                val sorun = k.durumYazisi.startsWith("Ses modeli") || k.durumYazisi.startsWith("Mikrofon")
                kulakDurum.text = (if (sorun) "⚠ " else "✓ ") + k.durumYazisi
                kulakDurum.setTextColor(if (sorun) TURUNCU else YESIL)
            }
            ayar.surekli -> { kulakDurum.text = "Açılıyor…"; kulakDurum.setTextColor(GRI) }
            else -> { kulakDurum.text = "Kapalı"; kulakDurum.setTextColor(GRI) }
        }
    }

    private fun yenile() {
        val anahtarVar = ayar.anahtar.isNotEmpty()
        if (anahtarDurum.text.isEmpty() || !anahtarVar) {
            anahtarDurum.text = if (anahtarVar) "Anahtar kayıtlı." else "Henüz anahtar yok."
            anahtarDurum.setTextColor(if (anahtarVar) YESIL else TURUNCU)
        }
        val mik = checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
        mikDurum.text = if (mik) "✓ Mikrofon izni var" else "Mikrofon izni yok"
        mikDurum.setTextColor(if (mik) YESIL else TURUNCU)
        mikDugme.visibility = if (mik) View.GONE else View.VISIBLE

        val acik = servisAcik()
        erisimDurum.text = if (acik) "✓ Ekran kontrolü açık" else "Ekran kontrolü kapalı"
        erisimDurum.setTextColor(if (acik) YESIL else TURUNCU)
        erisimDugme.text = if (acik) "Erişilebilirlik ayarları" else "Erişilebilirlik ayarlarını aç"

        val m = ayar.model.ifEmpty { "Otomatik" + (if (ayar.calisanModel.isNotEmpty()) " (şu an: ${ayar.calisanModel})" else "") }
        modelYazi.text = "Model: $m"
    }

    private fun servisAcik(): Boolean {
        if (AsistanServisi.ornek != null) return true
        val acik = Settings.Secure.getString(contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES) ?: return false
        val ben = ComponentName(this, AsistanServisi::class.java)
        return acik.split(':').any { ComponentName.unflattenFromString(it) == ben }
    }

    private fun konus() {
        when {
            ayar.anahtar.isEmpty() -> toast("Önce Gemini anahtarını gir.")
            AsistanServisi.ornek == null -> { toast("Önce ekran kontrolü iznini aç (3. adım)."); erisilebilirlikAc() }
            else -> AsistanServisi.ornek?.tetikle()
        }
    }

    private fun erisilebilirlikAc() {
        if (Build.VERSION.SDK_INT >= 33) {
            // Doğrudan bu servisin ayar sayfası (sabit herkese açık SDK'da yok; açılmazsa genel listeye düşer).
            val i = Intent("android.settings.ACCESSIBILITY_DETAILS_SETTINGS")
                .putExtra(Intent.EXTRA_COMPONENT_NAME, ComponentName(this, AsistanServisi::class.java).flattenToString())
            if (ac(i, sessiz = true)) return
        }
        ac(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
    }

    private fun ac(i: Intent, sessiz: Boolean = false): Boolean = try {
        startActivity(i); true
    } catch (_: Exception) {
        if (!sessiz) toast("Açılamadı")
        false
    }

    private fun toast(t: String) = Toast.makeText(this, t, Toast.LENGTH_LONG).show()

    /** Anahtarı kısa bir istekle dener. */
    private fun dene() {
        if (ayar.anahtar.isEmpty()) { yenile(); return }
        anahtarDurum.text = "Deneniyor…"
        anahtarDurum.setTextColor(GRI)
        Thread {
            val (yazi, renk) = try {
                val g = Gemini(ayar)
                val icerik = JSONArray().put(JSONObject().put("role", "user").put("parts",
                    JSONArray().put(JSONObject().put("text", "Sadece şunu yaz: Hazırım"))))
                val c = g.uret(null, icerik)
                "✓ Çalışıyor (${g.sonModel}): ${c.trim().take(60)}" to YESIL
            } catch (e: GeminiHata) {
                (e.insanca() + "\n(" + (e.message ?: "") + ")") to TURUNCU
            } catch (e: Exception) {
                "Olmadı: ${e.message ?: e.javaClass.simpleName}" to TURUNCU
            }
            ui.post {
                anahtarDurum.text = yazi
                anahtarDurum.setTextColor(renk)
                yenile()
            }
        }.start()
    }

    private fun modelSec() {
        if (ayar.anahtar.isEmpty()) { toast("Önce anahtarı kaydet."); return }
        toast("Modeller getiriliyor…")
        Thread {
            val liste = try { Gemini(ayar).modelleriListele(sadeceFlash = false) } catch (_: Exception) { null }
            ui.post {
                if (liste == null) { toast("Model listesi alınamadı."); return@post }
                val secenek = listOf("Otomatik (önerilen)") + liste
                AlertDialog.Builder(this)
                    .setTitle("Model")
                    .setItems(secenek.toTypedArray()) { _, i ->
                        ayar.model = if (i == 0) "" else secenek[i]
                        yenile()
                    }
                    .show()
            }
        }.start()
    }

    override fun onRequestPermissionsResult(kod: Int, izinler: Array<out String>, sonuc: IntArray) {
        super.onRequestPermissionsResult(kod, izinler, sonuc)
        if (kod == 4) {
            if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) KulakServisi.baslat(this)
            else { ayar.surekli = false; surekliAnahtar.isChecked = false; toast("Mikrofon izni olmadan sürekli dinleme olmaz.") }
        }
        yenile()
    }
}
