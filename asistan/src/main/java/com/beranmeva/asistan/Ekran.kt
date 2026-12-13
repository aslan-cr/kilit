package com.beranmeva.asistan

import android.accessibilityservice.AccessibilityService
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Point
import android.graphics.Rect
import android.hardware.display.DisplayManager
import android.os.Build
import android.util.Base64
import android.view.Display
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityWindowInfo
import java.io.ByteArrayOutputStream
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/** Ekrandaki numaralı bir öğe. */
class Oge(val no: Int, val node: AccessibilityNodeInfo, val sinir: Rect, val paket: String) {
    val merkez: Point get() = Point(sinir.centerX(), sinir.centerY())
}

/** Bir anda ekranın Gemini'ye anlatılan hali. */
class EkranDurumu(
    val metin: String,
    val ogeler: Map<Int, Oge>,
    val ustPaket: String,
    val genislik: Int,
    val yukseklik: Int,
    /** Aile Kilidi'nin kilit ekranı açık mı. */
    val kilitAcik: Boolean,
) {
    /** Aynı ekranda takılı kalmayı fark etmek için kaba bir özet. */
    val ozet: Int get() = metin.hashCode()
}

object Ekran {
    const val KILIT_PAKETI = "com.beranmeva.kilit"
    private const val EN_COK_OGE = 220
    private const val EN_COK_HARF = 14000

    /** Ekranın gerçek boyutu (gezinme çubuğu dahil, o anki dönüşle). Dokunuş ve görüntü koordinatları buna göre. */
    fun boyut(c: Context): Point {
        val p = Point()
        try {
            val dm = c.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager
            @Suppress("DEPRECATION")
            dm.getDisplay(Display.DEFAULT_DISPLAY).getRealSize(p)
        } catch (_: Exception) { }
        if (p.x <= 0 || p.y <= 0) {
            val m = c.resources.displayMetrics
            p.set(m.widthPixels, m.heightPixels)
        }
        return p
    }

    /** Görünen pencereleri üstten alta dolaşıp numaralı öğe listesi çıkarır. */
    fun oku(s: AccessibilityService): EkranDurumu {
        val boy = boyut(s)
        val W = boy.x.coerceAtLeast(1)
        val H = boy.y.coerceAtLeast(1)
        val kendi = s.packageName
        val ogeler = LinkedHashMap<Int, Oge>()
        val sb = StringBuilder()
        var ustPaket = ""
        var klavyeAcik = false
        var kilitAcik = false

        val pencereler: List<AccessibilityWindowInfo> = try { s.windows.sortedByDescending { it.layer } } catch (_: Exception) { emptyList() }
        val kokler = ArrayList<Pair<AccessibilityWindowInfo?, AccessibilityNodeInfo>>()
        for (w in pencereler) {
            if (w.type == AccessibilityWindowInfo.TYPE_ACCESSIBILITY_OVERLAY) continue
            if (w.type == AccessibilityWindowInfo.TYPE_INPUT_METHOD) { klavyeAcik = true; continue }
            val kok = try { w.root } catch (_: Exception) { null } ?: continue
            kokler.add(w to kok)
        }
        if (kokler.isEmpty()) s.rootInActiveWindow?.let { kokler.add(null to it) }

        for ((w, kok) in kokler) {
            val paket = kok.packageName?.toString() ?: ""
            if (paket == kendi && w?.type != AccessibilityWindowInfo.TYPE_APPLICATION) continue
            val r = Rect()
            if (w != null) w.getBoundsInScreen(r) else kok.getBoundsInScreen(r)
            // Aile Kilidi ekranın çoğunu kaplıyorsa kilit ekranı açıktır (küçük sayaç balonu sayılmaz).
            if (paket == KILIT_PAKETI && r.width().toLong() * r.height() > W.toLong() * H * 7 / 10) kilitAcik = true
            if (ustPaket.isEmpty() && (w == null || w.type == AccessibilityWindowInfo.TYPE_APPLICATION)) ustPaket = paket

            val baslik = if (Build.VERSION.SDK_INT >= 24) w?.title?.toString() else null
            val tur = when (w?.type) {
                AccessibilityWindowInfo.TYPE_SYSTEM -> "sistem"
                AccessibilityWindowInfo.TYPE_APPLICATION -> "uygulama"
                AccessibilityWindowInfo.TYPE_SPLIT_SCREEN_DIVIDER -> "bölücü"
                else -> "pencere"
            }
            sb.append("== ").append(tur).append(": ")
            if (!baslik.isNullOrBlank()) sb.append(baslik.take(60)).append(" ")
            sb.append("(").append(paket).append(")")
            if (w?.isActive == true) sb.append(" [etkin]")
            sb.append(" ==\n")
            dolas(kok, paket, W, H, 0, false, ogeler, sb)
            if (ogeler.size >= EN_COK_OGE || sb.length >= EN_COK_HARF) {
                sb.append("(ekranın geri kalanı çok uzun, kısaltıldı)\n")
                break
            }
        }
        if (klavyeAcik) sb.append("(ekran klavyesi açık)\n")
        if (ogeler.isEmpty()) sb.append("(ekranda okunabilir öğe yok; ekran görüntüsüne bak veya noktaya_dokun kullan)\n")

        val bas = StringBuilder()
        bas.append("Ekran ").append(W).append("x").append(H).append(", koordinatlar 0-1000 arası (x soldan, y yukarıdan).\n")
        bas.append("Öndeki uygulama: ").append(uygulamaAdi(s, ustPaket)).append("\n")
        return EkranDurumu(bas.toString() + sb.toString(), ogeler, ustPaket, W, H, kilitAcik)
    }

    private fun dolas(
        n: AccessibilityNodeInfo, paket: String, W: Int, H: Int, derinlik: Int, etiketlendi: Boolean,
        ogeler: LinkedHashMap<Int, Oge>, sb: StringBuilder,
    ) {
        if (derinlik > 45 || ogeler.size >= EN_COK_OGE || sb.length >= EN_COK_HARF) return
        if (!n.isVisibleToUser) return
        val r = Rect()
        n.getBoundsInScreen(r)
        if (r.width() <= 0 || r.height() <= 0) return

        val sifre = n.isPassword
        val yazi = if (sifre) "" else temiz(n.text)
        val aciklama = temiz(n.contentDescription)
        val ipucu = if (Build.VERSION.SDK_INT >= 26) temiz(n.hintText) else ""
        val durum = if (Build.VERSION.SDK_INT >= 30) temiz(n.stateDescription) else ""
        val tiklanir = n.isClickable || n.isLongClickable
        val eylemli = tiklanir || n.isEditable || n.isCheckable || n.isScrollable

        var etiket = when {
            yazi.isNotEmpty() && aciklama.isNotEmpty() && aciklama != yazi -> "\"$yazi\" ($aciklama)"
            yazi.isNotEmpty() -> "\"$yazi\""
            aciklama.isNotEmpty() -> "\"$aciklama\""
            else -> ""
        }
        // Yazısız tıklanabilir kutu (liste satırı gibi): içindeki yazılarla adlandır, o yazıları ayrıca yazma.
        var cocuklarEtiketli = etiketlendi
        if (tiklanir && etiket.isEmpty()) {
            val ic = StringBuilder()
            icYazilar(n, ic, 0)
            if (ic.isNotEmpty()) { etiket = "\"" + ic.toString().take(120) + "\""; cocuklarEtiketli = true }
        }

        val yaz = eylemli || etiket.isNotEmpty() && !etiketlendi
        if (yaz) {
            val no = ogeler.size + 1
            ogeler[no] = Oge(no, n, r, paket)
            sb.append('[').append(no).append("] ").append(turAdi(n))
            if (etiket.isNotEmpty()) sb.append(' ').append(etiket)
            if (sifre) sb.append(" (şifre alanı, içeriği gizli)")
            if (ipucu.isNotEmpty() && ipucu != yazi) sb.append(" ipucu:\"").append(ipucu).append('"')
            if (durum.isNotEmpty()) sb.append(" durum:").append(durum)
            if (n.isEditable) sb.append(" yazılabilir")
            if (n.isCheckable) sb.append(if (n.isChecked) " işaretli" else " işaretsiz")
            if (n.isSelected) sb.append(" seçili")
            if (n.isScrollable) sb.append(" kaydırılabilir")
            if (n.isFocused) sb.append(" odakta")
            if (!n.isEnabled) sb.append(" kapalı")
            if (!tiklanir && !n.isEditable && !n.isCheckable) sb.append(" (yazı)")
            sb.append(" @").append(r.centerX() * 1000 / W).append(',').append(r.centerY() * 1000 / H)
            // Büyük öğelerin alanını da ver (kaydırma ve görüntüyle eşleştirmek için)
            if (r.width() > W / 3 || r.height() > H / 4) {
                sb.append(" alan:").append(r.left * 1000 / W).append(',').append(r.top * 1000 / H)
                    .append('-').append(r.right * 1000 / W).append(',').append(r.bottom * 1000 / H)
            }
            sb.append('\n')
        }
        for (i in 0 until n.childCount) {
            val c = try { n.getChild(i) } catch (_: Exception) { null } ?: continue
            dolas(c, paket, W, H, derinlik + 1, cocuklarEtiketli, ogeler, sb)
        }
    }

    private fun icYazilar(n: AccessibilityNodeInfo, sb: StringBuilder, d: Int) {
        if (d > 6 || sb.length > 120) return
        for (i in 0 until n.childCount) {
            val c = try { n.getChild(i) } catch (_: Exception) { null } ?: continue
            if (!c.isVisibleToUser) continue
            val t = if (c.isPassword) "" else temiz(c.text).ifEmpty { temiz(c.contentDescription) }
            if (t.isNotEmpty()) { if (sb.isNotEmpty()) sb.append(" · "); sb.append(t.take(60)) }
            icYazilar(c, sb, d + 1)
        }
    }

    private fun temiz(c: CharSequence?): String {
        if (c == null) return ""
        val t = c.toString().replace('\n', ' ').replace('"', '\'').trim()
        return if (t.length > 300) t.take(300) + "…" else t
    }

    private fun turAdi(n: AccessibilityNodeInfo): String {
        val k = n.className?.toString()?.substringAfterLast('.') ?: ""
        return when {
            n.isEditable || k.contains("EditText") -> "yazı alanı"
            k.contains("Switch") || k.contains("Toggle") -> "anahtar"
            k.contains("CheckBox") -> "onay kutusu"
            k.contains("RadioButton") -> "seçenek"
            k.contains("ImageButton") -> "resimli düğme"
            k.contains("Button") -> "düğme"
            k.contains("SeekBar") || k.contains("Slider") -> "kaydırıcı"
            k.contains("Image") -> if (n.isClickable) "resimli düğme" else "resim"
            k.contains("RecyclerView") || k.contains("ListView") || k.contains("ScrollView") || k.contains("Pager") -> "liste"
            k.contains("WebView") -> "web sayfası"
            k.contains("TextView") -> if (n.isClickable) "tıklanır yazı" else "yazı"
            n.isClickable -> "tıklanır"
            k.isNotEmpty() -> k
            else -> "öğe"
        }
    }

    fun uygulamaAdi(c: Context, paket: String): String {
        if (paket.isEmpty()) return "bilinmiyor"
        return try {
            val pm = c.packageManager
            pm.getApplicationLabel(pm.getApplicationInfo(paket, 0)).toString() + " ($paket)"
        } catch (_: Exception) { paket }
    }

    /**
     * Ekran görüntüsü alır (Android 11+), küçültüp JPEG base64 döndürür. Olmazsa null.
     * Ana iş parçacığında çağrılmamalı (cevap orada gelir).
     */
    fun goruntu(s: AccessibilityService): String? {
        if (Build.VERSION.SDK_INT < 30) return null
        val bekle = CountDownLatch(1)
        var bmp: Bitmap? = null
        try {
            s.takeScreenshot(Display.DEFAULT_DISPLAY, s.mainExecutor, object : AccessibilityService.TakeScreenshotCallback {
                override fun onSuccess(r: AccessibilityService.ScreenshotResult) {
                    try {
                        val hb = r.hardwareBuffer
                        bmp = Bitmap.wrapHardwareBuffer(hb, r.colorSpace)?.copy(Bitmap.Config.ARGB_8888, false)
                        hb.close()
                    } catch (_: Exception) { }
                    bekle.countDown()
                }

                override fun onFailure(kod: Int) { bekle.countDown() }
            })
        } catch (_: Exception) { return null }
        bekle.await(4, TimeUnit.SECONDS)
        val b = bmp ?: return null
        val olcek = 1024f / maxOf(b.width, b.height)
        val kucuk = if (olcek < 1f) Bitmap.createScaledBitmap(b, (b.width * olcek).toInt(), (b.height * olcek).toInt(), true) else b
        val out = ByteArrayOutputStream()
        kucuk.compress(Bitmap.CompressFormat.JPEG, 70, out)
        if (kucuk !== b) kucuk.recycle()
        b.recycle()
        return Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP)
    }
}
