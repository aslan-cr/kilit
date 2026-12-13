package com.beranmeva.asistan

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.app.KeyguardManager
import android.content.Context
import android.graphics.Path
import android.graphics.Rect
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.os.SystemClock
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import android.view.accessibility.AccessibilityNodeInfo
import org.json.JSONArray
import org.json.JSONObject
import org.vosk.Model
import org.vosk.Recognizer
import java.security.KeyStore
import java.security.MessageDigest
import java.util.Locale
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import javax.crypto.KeyGenerator
import javax.crypto.Mac
import javax.crypto.SecretKey

/**
 * Kilidi sesle açma: telefon şifreyle kilitliyken "Asistan, şifre bir iki üç dört" denince şifreyi kilit
 * ekranına girer. Desen kilidinde noktalar 1 2 3 / 4 5 6 / 7 8 9 diye sayılır: "Asistan, desen bir iki üç altı
 * dokuz" denince desen ekrana çizilir.
 *
 * - Şifre telefona açık hâlde kaydedilmez. Kullanıcı ayarlarda bir kez girer; yalnızca Android'in güvenli
 *   anahtar deposundaki (dışarı çıkarılamayan) bir anahtarla alınmış izi (HMAC) saklanır. Uygulama şifreyi
 *   bilmez, girebilmek için kullanıcının söylemesi gerekir.
 * - Söylenen sayılar telefonun içinde tanınır (Vosk); bu ses ya da yazı Gemini'ye hiç gitmez.
 * - Tanıyıcının en olası tahminlerinden kayıtlı izle tutan girilir. Hiçbiri tutmazsa hiç denenmez: yanlış
 *   denemeler telefonu kilitler (espeak ile yapılan denemede "dokuz" yüksek güvenle "dört" duyulmuştu).
 * - Yalnızca Android'in kendi kilit ekranına yazar; Aile Kilidi'ne ve telefon/acil arama ekranına dokunmaz.
 */
object SesliKilit {
    private const val ANAHTAR = "asistan_sesli_kilit"
    private const val IZ = "kilitIzi"
    private const val UZUNLUK = "kilitUzunluk"
    private const val TUR = "kilitTuru"
    private val TR = Locale("tr", "TR")

    private fun p(c: Context) = c.applicationContext.getSharedPreferences("asistan", Context.MODE_PRIVATE)

    fun kayitli(c: Context): Boolean = !p(c).getString(IZ, null).isNullOrEmpty()

    fun uzunluk(c: Context): Int = p(c).getInt(UZUNLUK, 0)

    /** Kayıtlı kilit desen mi (değilse PIN). */
    fun desen(c: Context): Boolean = p(c).getString(TUR, "pin") == "desen"

    /** Telefon şifreyle kilitli ve kilit ekranı gösteriliyor mu (ekran kapalıyken de doğru döner). */
    fun kilitli(c: Context): Boolean {
        val km = c.getSystemService(KeyguardManager::class.java) ?: return false
        return km.isKeyguardLocked && km.isKeyguardSecure
    }

    /**
     * Şifrenin (ya da desenin nokta sırasının) izini saklar, kendisini değil.
     * desen=true ise sifre "12369" gibi nokta sırasıdır.
     */
    fun kaydet(c: Context, sifre: String, desen: Boolean = false): Boolean {
        val s = if (desen) desenSirasi(sifre) ?: return false else sifre
        if (!desen && (s.length !in 4..16 || !s.all { it in '0'..'9' })) return false
        sil(c)
        val iz = iz(s, yeniAnahtar())
        p(c).edit().putString(IZ, Base64.encodeToString(iz, Base64.NO_WRAP)).putInt(UZUNLUK, s.length)
            .putString(TUR, if (desen) "desen" else "pin").apply()
        return true
    }

    fun sil(c: Context) {
        p(c).edit().remove(IZ).remove(UZUNLUK).remove(TUR).apply()
        try { depo().deleteEntry(ANAHTAR) } catch (_: Exception) { }
    }

    /** Adaylardan kayıtlı şifreye uyanı döndürür; hiçbiri uymuyorsa null. */
    fun dogrula(c: Context, adaylar: List<String>): String? {
        val kayit = p(c).getString(IZ, null) ?: return null
        val beklenen = try { Base64.decode(kayit, Base64.NO_WRAP) } catch (_: Exception) { return null }
        val n = uzunluk(c)
        val d = desen(c)
        val k = try { depo().getKey(ANAHTAR, null) as? SecretKey } catch (_: Exception) { null } ?: return null
        val liste = if (d) adaylar.mapNotNull { desenSirasi(it) } else adaylar
        for (a in liste.distinct()) {
            if (a.length != n) continue
            if (MessageDigest.isEqual(iz(a, k), beklenen)) return a
        }
        return null
    }

    private fun depo(): KeyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    private fun yeniAnahtar(): SecretKey {
        val g = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_HMAC_SHA256, "AndroidKeyStore")
        g.init(KeyGenParameterSpec.Builder(ANAHTAR, KeyProperties.PURPOSE_SIGN).build())
        return g.generateKey()
    }

    private fun iz(sifre: String, k: SecretKey): ByteArray {
        val m = Mac.getInstance("HmacSHA256")
        m.init(k)
        return m.doFinal(sifre.toByteArray(Charsets.US_ASCII))
    }

    /**
     * İki nokta arasındaki düz çizgi bir noktanın tam üstünden geçiyorsa (1→3, 1→9 gibi) o nokta (Android'deki
     * gibi kendiliğinden eklenir); yoksa null. Noktalar 1-9.
     */
    fun araNokta(a: Int, b: Int): Int? {
        if (a == b) return null
        val ra = (a - 1) / 3; val ca = (a - 1) % 3
        val rb = (b - 1) / 3; val cb = (b - 1) % 3
        if ((ra + rb) % 2 != 0 || (ca + cb) % 2 != 0) return null
        return (ra + rb) / 2 * 3 + (ca + cb) / 2 + 1
    }

    /**
     * Söylenen/çizilen nokta sırasını Android'in çizeceği hâle getirir: atlanan ara noktalar eklenir.
     * Geçersizse (0, tekrar eden nokta, 4'ten az nokta) null. "13" + "69" → 1-2-3-6-9.
     */
    fun desenSirasi(s: String): String? {
        val l = ArrayList<Int>()
        for (ch in s) {
            if (ch !in '1'..'9') return null
            val d = ch - '0'
            if (d in l) return null
            val ara = l.lastOrNull()?.let { araNokta(it, d) }
            if (ara != null && ara !in l) l.add(ara)
            l.add(d)
        }
        return if (l.size >= 4) l.joinToString("") else null
    }

    // ---------------- Söylenen şifreyi anlama (telefonun içinde) ----------------

    private val RAKAM = mapOf(
        "sıfır" to '0', "bir" to '1', "iki" to '2', "üç" to '3', "dört" to '4',
        "beş" to '5', "altı" to '6', "yedi" to '7', "sekiz" to '8', "dokuz" to '9',
    )
    private val ONLAR = mapOf(
        "on" to '1', "yirmi" to '2', "otuz" to '3', "kırk" to '4', "elli" to '5',
        "altmış" to '6', "yetmiş" to '7', "seksen" to '8', "doksan" to '9',
    )
    /** Bunlardan biri söylendiyse sayı anlaşılmasa da şifre isteniyor demektir. */
    private val SIFRE_SOZU = setOf("şifre", "şifremi", "şifreyi", "parola", "kilit", "kilidi", "desen")
    private val DIGER = listOf(
        "şifre", "şifremi", "şifreyi", "parola", "kilit", "kilidi", "desen", "çiz", "aç", "açar", "mısın", "telefonun",
        "telefonu", "ekranın", "ekranı", "lütfen",
    )
    private const val ALTERNATIF = 30

    /** "12369" → "bir, iki, üç, altı, dokuz" (kullanıcıya ne söyleyeceğini göstermek için). */
    fun okunus(sira: String): String {
        val ad = RAKAM.entries.associate { it.value to it.key }
        return sira.mapNotNull { ad[it] }.joinToString(", ")
    }

    /** Sözdeki sayıları rakamlara çevirir: "bir iki üç dört" → 1234, "on iki otuz dört" → 1234, "yirmi" → 20. */
    fun rakamlar(sozler: List<String>): String {
        val sb = StringBuilder()
        var i = 0
        while (i < sozler.size) {
            val w = sozler[i]
            val on = ONLAR[w]
            val r = RAKAM[w]
            if (on != null) {
                val sonraki = sozler.getOrNull(i + 1)?.let { RAKAM[it] }
                if (sonraki != null && sonraki != '0') { sb.append(on).append(sonraki); i += 2; continue }
                sb.append(on).append('0')
            } else if (r != null) sb.append(r)
            i++
        }
        return sb.toString()
    }

    /**
     * Tanıyıcının tahmin metinlerinden aday şifreler (en olasıdan başlayarak). Şifre söylenmiş gibi değilse
     * (en olası üç tahminde de 3'ten az sayı ve "şifre/desen/kilit" sözü yok) null: istek her zamanki gibi işlenir.
     */
    fun adaylar(metinler: List<String>, uyandirma: List<String>): List<String>? {
        if (metinler.isEmpty()) return null
        fun sonrasi(t: String): List<String> {
            val k = t.split(' ').filter { it.isNotBlank() && it != "[unk]" }
            val n = uyandirma.size
            for (i in 0..k.size - n) if (n > 0 && (0 until n).all { k[i + it] == uyandirma[it] }) return k.drop(i + n)
            return k
        }
        // Şifre/desen söylendi mi: en olası üç tahminden birinde 3 sayı ya da "şifre/desen/kilit" sözü var mı
        val istendi = metinler.take(3).map { sonrasi(it) }.any { k ->
            k.count { it in RAKAM || it in ONLAR } >= 3 || k.any { it in SIFRE_SOZU }
        }
        if (!istendi) return null
        return metinler.map { rakamlar(sonrasi(it)) }.filter { it.isNotEmpty() }.distinct()
    }

    /** Kaydı yalnızca sayılar ve şifre sözlerinden oluşan dar bir listeyle tanır; en olası tahminleri döndürür. */
    fun metinler(model: Model, sozluk: Set<String>, uyandirma: List<String>, pcm: ShortArray): List<String> {
        val liste = LinkedHashSet<String>()
        liste.addAll(uyandirma.filter { it in sozluk })
        liste.addAll((RAKAM.keys + ONLAR.keys + DIGER).filter { it in sozluk })
        liste.add("[unk]")
        val bolumler = ArrayList<List<String>>()
        Recognizer(model, Mikrofon.HIZ.toFloat(), JSONArray(liste.toList()).toString()).use { r ->
            r.setMaxAlternatives(ALTERNATIF)
            // Sayılar arasındaki duraklamada cümleyi bölmesin
            try { r.setEndpointerDelays(30f, 30f, 60f) } catch (_: Throwable) { }
            var i = 0
            while (i < pcm.size) {
                val n = minOf(3200, pcm.size - i)
                if (r.acceptWaveForm(pcm.copyOfRange(i, i + n), n)) bolumler.add(tahminler(r.result))
                i += n
            }
            bolumler.add(tahminler(r.finalResult))
        }
        // Bölündüyse bölümlerin tahminleri birleştirilir
        var hepsi = listOf("")
        for (b in bolumler.filter { it.isNotEmpty() }) {
            hepsi = hepsi.flatMap { a -> b.take(10).map { (a + " " + it).trim() } }.take(60)
        }
        return hepsi.filter { it.isNotEmpty() }
    }

    private fun tahminler(json: String): List<String> = try {
        val j = JSONObject(json)
        val a = j.optJSONArray("alternatives")
        if (a != null) (0 until a.length()).map { a.getJSONObject(it).optString("text").trim() }.filter { it.isNotEmpty() }
        else listOf(j.optString("text").trim()).filter { it.isNotEmpty() }
    } catch (_: Exception) { emptyList() }

    // ---------------- Kilit ekranına yazma ----------------

    enum class Sonuc { ACILDI, EKRAN_YOK, OLMADI }

    private class Bulunan(val tuslar: Map<Char, AccessibilityNodeInfo>?, val alan: AccessibilityNodeInfo?)

    private val TAMAM = setOf("enter", "tamam", "ok", "onayla", "onay", "gir", "giriş", "bitti", "kilidi aç", "devam", "done")
    private val TUS = Regex("^\\s*([0-9])(?![0-9])")

    /** Şifreyi (ya da deseni) kilit ekranına girer. Ana iş parçacığında çağrılmamalı. */
    fun gir(s: AccessibilityService, sifre: String): Sonuc {
        val km = s.getSystemService(KeyguardManager::class.java) ?: return Sonuc.EKRAN_YOK
        if (!km.isKeyguardLocked) return Sonuc.ACILDI
        val pm = s.getSystemService(PowerManager::class.java)
        if (pm != null && !pm.isInteractive) {
            try {
                @Suppress("DEPRECATION")
                pm.newWakeLock(PowerManager.SCREEN_BRIGHT_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP, "asistan:kilit")
                    .acquire(5000)
            } catch (_: Exception) { }
            Thread.sleep(700)
        }
        return if (desen(s)) deseniCiz(s, km, sifre) else pinGir(s, km, sifre)
    }

    /** Şifre/desen ekranı görünmüyorsa (saatli ilk ekran) yukarı kaydırıp açar; bulunanı döndürür. */
    private fun <T> bekleVeBul(s: AccessibilityService, bul: () -> T?): T? {
        for (deneme in 0..2) {
            val son = SystemClock.uptimeMillis() + if (deneme == 0) 600 else 1500
            while (SystemClock.uptimeMillis() < son) {
                bul()?.let { return it }
                Thread.sleep(150)
            }
            if (deneme < 2) yukariKaydir(s)
        }
        return null
    }

    /** Deseni noktaların ortasından geçen tek bir parmak hareketiyle çizer. */
    private fun deseniCiz(s: AccessibilityService, km: KeyguardManager, sira: String): Sonuc {
        val r = bekleVeBul(s) { desenAlani(s) } ?: return Sonuc.EKRAN_YOK
        // Android'in desen alanı 3x3 eşit kareye bölünür; noktalar karelerin ortasındadır
        fun merkez(d: Int): Pair<Float, Float> {
            val sat = (d - 1) / 3; val sut = (d - 1) % 3
            return r.left + r.width() * (2 * sut + 1) / 6f to r.top + r.height() * (2 * sat + 1) / 6f
        }
        val yol = Path()
        sira.forEachIndexed { i, ch ->
            val (x, y) = merkez(ch - '0')
            if (i == 0) yol.moveTo(x, y) else yol.lineTo(x, y)
        }
        val sure = 200L + 160L * (sira.length - 1)
        if (!hareket(s, GestureDescription.Builder().addStroke(GestureDescription.StrokeDescription(yol, 0, sure)).build()))
            return Sonuc.OLMADI
        return if (acildiMi(km, 2500)) Sonuc.ACILDI else Sonuc.OLMADI
    }

    /**
     * Kilit ekranındaki desen alanı. Android'de kimliği "lockPatternView", açıklaması "Desen alanı"dır. Yanlış bir
     * yere çizilmesin diye yalnızca ekran genişliğinin en az %40'ı kadar ve kareye yakın olan kabul edilir.
     */
    private fun desenAlani(s: AccessibilityService): Rect? {
        val en = s.resources.displayMetrics.widthPixels.coerceAtMost(s.resources.displayMetrics.heightPixels)
        var enIyi: Rect? = null
        for (kok in kokler(s)) {
            val yigin = ArrayDeque<AccessibilityNodeInfo>()
            yigin.addLast(kok)
            var sayac = 0
            while (yigin.isNotEmpty() && sayac++ < 2000) {
                val n = yigin.removeLast()
                if (!n.isVisibleToUser) continue
                val id = n.viewIdResourceName?.lowercase(Locale.ROOT) ?: ""
                val ac = n.contentDescription?.toString()?.lowercase(TR) ?: ""
                if (id.contains("lockpattern") || id.contains("lock_pattern") || id.contains("patternview") ||
                    ac.contains("desen") || ac.contains("pattern")) {
                    val r = Rect()
                    n.getBoundsInScreen(r)
                    val oran = if (r.height() > 0) r.width().toFloat() / r.height() else 0f
                    if (r.width() >= en * 0.4f && oran in 0.6f..1.6f &&
                        (enIyi == null || r.width().toLong() * r.height() > enIyi.width().toLong() * enIyi.height())) enIyi = r
                }
                for (i in 0 until n.childCount) n.getChild(i)?.let { yigin.addLast(it) }
            }
        }
        return enIyi
    }

    private fun pinGir(s: AccessibilityService, km: KeyguardManager, sifre: String): Sonuc {
        val bulunan = bekleVeBul(s) { bul(s) } ?: return Sonuc.EKRAN_YOK
        val tuslar = bulunan.tuslar
        if (tuslar != null) {
            for (ch in sifre) {
                val t = tuslar[ch] ?: return Sonuc.OLMADI
                if (!tikla(s, t)) return Sonuc.OLMADI
                Thread.sleep(120)
            }
        } else {
            val alan = bulunan.alan ?: return Sonuc.EKRAN_YOK
            val arg = Bundle().apply { putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, sifre) }
            if (!alan.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, arg)) return Sonuc.OLMADI
        }
        // Çoğu telefon doğru şifrede kendiliğinden açılır; açılmazsa Tamam/Enter
        if (acildiMi(km, 1000)) return Sonuc.ACILDI
        val tamam = tamamBul(s)
        if (tamam != null) tikla(s, tamam)
        else if (bulunan.alan != null && Build.VERSION.SDK_INT >= 30)
            bulunan.alan.performAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_IME_ENTER.id)
        return if (acildiMi(km, 2500)) Sonuc.ACILDI else Sonuc.OLMADI
    }

    private fun acildiMi(km: KeyguardManager, ms: Long): Boolean {
        val son = SystemClock.uptimeMillis() + ms
        while (SystemClock.uptimeMillis() < son) {
            if (!km.isKeyguardLocked) return true
            Thread.sleep(100)
        }
        return !km.isKeyguardLocked
    }

    /** Yazılabilecek pencerelerin kökleri: asistanın kendisi, Aile Kilidi ve telefon/acil arama hariç. */
    private fun kokler(s: AccessibilityService): List<AccessibilityNodeInfo> {
        val l = ArrayList<AccessibilityNodeInfo>()
        val pencereler = try { s.windows } catch (_: Exception) { emptyList() }
        for (w in pencereler) {
            val kok = try { w.root } catch (_: Exception) { null } ?: continue
            if (uygun(s, kok.packageName?.toString() ?: "")) l.add(kok)
        }
        if (l.isEmpty()) s.rootInActiveWindow?.let { if (uygun(s, it.packageName?.toString() ?: "")) l.add(it) }
        return l
    }

    private fun uygun(s: AccessibilityService, paket: String): Boolean =
        paket != s.packageName && paket != Ekran.KILIT_PAKETI && !paket.contains("dialer") &&
            paket != "com.android.phone" && !paket.contains("emergency")

    private fun etiket(n: AccessibilityNodeInfo): String =
        (n.text?.toString()?.takeIf { it.isNotBlank() } ?: n.contentDescription?.toString() ?: "").trim()

    private fun tiklanir(n: AccessibilityNodeInfo): AccessibilityNodeInfo? {
        var x: AccessibilityNodeInfo? = n
        var i = 0
        while (x != null && i < 4) {
            if (x.isClickable && x.isEnabled) return x
            x = x.parent
            i++
        }
        return null
    }

    private fun bul(s: AccessibilityService): Bulunan? {
        var alan: AccessibilityNodeInfo? = null
        for (kok in kokler(s)) {
            // Rakam -> (tıklanacak öğe, ekrandaki dikey yeri). Aynı rakamdan birden çok varsa (saat gibi)
            // tıklanabilen ve en altta olan tuş takımınınkidir.
            val tus = HashMap<Char, Pair<AccessibilityNodeInfo, Int>>()
            val yigin = ArrayDeque<Pair<AccessibilityNodeInfo, Int>>()
            yigin.addLast(kok to 0)
            var sayac = 0
            while (yigin.isNotEmpty() && sayac++ < 2000) {
                val (n, d) = yigin.removeLast()
                if (!n.isVisibleToUser) continue
                if (n.isEditable && n.isPassword && alan == null) alan = n
                val m = TUS.find(etiket(n))
                if (m != null) {
                    val t = tiklanir(n)
                    if (t != null) {
                        val r = Rect()
                        t.getBoundsInScreen(r)
                        val ch = m.groupValues[1][0]
                        val onceki = tus[ch]
                        if (onceki == null || r.centerY() > onceki.second) tus[ch] = t to r.centerY()
                    }
                }
                if (d < 40) for (i in 0 until n.childCount) n.getChild(i)?.let { yigin.addLast(it to d + 1) }
            }
            if (tus.size == 10) return Bulunan(tus.mapValues { it.value.first }, null)
        }
        return if (alan != null) Bulunan(null, alan) else null
    }

    private fun tamamBul(s: AccessibilityService): AccessibilityNodeInfo? {
        for (kok in kokler(s)) {
            val yigin = ArrayDeque<AccessibilityNodeInfo>()
            yigin.addLast(kok)
            var sayac = 0
            while (yigin.isNotEmpty() && sayac++ < 2000) {
                val n = yigin.removeLast()
                if (!n.isVisibleToUser) continue
                if (etiket(n).lowercase(TR) in TAMAM) tiklanir(n)?.let { return it }
                for (i in 0 until n.childCount) n.getChild(i)?.let { yigin.addLast(it) }
            }
        }
        return null
    }

    private fun tikla(s: AccessibilityService, n: AccessibilityNodeInfo): Boolean {
        if (n.performAction(AccessibilityNodeInfo.ACTION_CLICK)) return true
        val r = Rect()
        n.getBoundsInScreen(r)
        if (r.isEmpty) return false
        val p = Path().apply { moveTo(r.exactCenterX(), r.exactCenterY()) }
        return hareket(s, GestureDescription.Builder().addStroke(GestureDescription.StrokeDescription(p, 0, 60)).build())
    }

    private fun yukariKaydir(s: AccessibilityService) {
        val dm = s.resources.displayMetrics
        val x = dm.widthPixels / 2f
        val p = Path().apply { moveTo(x, dm.heightPixels * 0.85f); lineTo(x, dm.heightPixels * 0.3f) }
        hareket(s, GestureDescription.Builder().addStroke(GestureDescription.StrokeDescription(p, 0, 300)).build())
        Thread.sleep(300)
    }

    private fun hareket(s: AccessibilityService, g: GestureDescription): Boolean {
        val bitti = CountDownLatch(1)
        var ok = false
        val gonderildi = s.dispatchGesture(g, object : AccessibilityService.GestureResultCallback() {
            override fun onCompleted(d: GestureDescription?) { ok = true; bitti.countDown() }
            override fun onCancelled(d: GestureDescription?) { bitti.countDown() }
        }, null)
        if (!gonderildi) return false
        bitti.await(2, TimeUnit.SECONDS)
        return ok
    }
}
