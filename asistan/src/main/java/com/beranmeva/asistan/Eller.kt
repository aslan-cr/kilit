package com.beranmeva.asistan

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.graphics.Path
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.AlarmClock
import android.view.accessibility.AccessibilityNodeInfo
import java.text.Normalizer
import java.util.Locale
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Asistanın elleri: dokunma, yazma, kaydırma, uygulama açma...
 * Her işlem Gemini'ye geri bildirilecek kısa bir sonuç cümlesi döndürür.
 * Ana iş parçacığında çağrılmamalı (hareketlerin bitmesi beklenir).
 */
class Eller(private val s: AccessibilityService) {

    private val ana = Handler(Looper.getMainLooper())

    // ---------- Dokunma hareketleri ----------

    private fun hareket(yol: Path, sure: Long): Boolean {
        val bitti = CountDownLatch(1)
        var tamam = false
        val g = GestureDescription.Builder().addStroke(GestureDescription.StrokeDescription(yol, 0, sure)).build()
        val gonderildi = try {
            s.dispatchGesture(g, object : AccessibilityService.GestureResultCallback() {
                override fun onCompleted(d: GestureDescription?) { tamam = true; bitti.countDown() }
                override fun onCancelled(d: GestureDescription?) { bitti.countDown() }
            }, ana)
        } catch (_: Exception) { false }
        if (!gonderildi) return false
        bitti.await(sure + 3000, TimeUnit.MILLISECONDS)
        return tamam
    }

    private fun sinirla(x: Int, y: Int): Pair<Float, Float> {
        val b = Ekran.boyut(s)
        return x.coerceIn(1, b.x - 2).toFloat() to y.coerceIn(1, b.y - 2).toFloat()
    }

    fun noktayaDokun(x: Int, y: Int, uzun: Boolean = false): Boolean {
        val (fx, fy) = sinirla(x, y)
        val p = Path()
        p.moveTo(fx, fy)
        return hareket(p, if (uzun) 900 else 60)
    }

    fun surukle(x1: Int, y1: Int, x2: Int, y2: Int, sure: Long = 500): Boolean {
        val (ax, ay) = sinirla(x1, y1)
        val (bx, by) = sinirla(x2, y2)
        val p = Path()
        p.moveTo(ax, ay)
        p.lineTo(bx, by)
        return hareket(p, sure)
    }

    // ---------- Öğe üzerinde işlemler ----------

    fun dokun(o: Oge): String {
        if (o.paket == Ekran.KILIT_PAKETI) return "Bu öğe Aile Kilidi'ne ait, ona dokunmam yasak."
        val n = o.node
        val var_ = try { n.refresh() } catch (_: Exception) { false }
        if (var_ && n.isClickable && n.isEnabled && n.performAction(AccessibilityNodeInfo.ACTION_CLICK)) return "dokunuldu"
        // Kendisi tıklanmıyorsa ekrandaki yerine parmakla dokun (web sayfaları ve oyunlar için de en doğrusu).
        if (noktayaDokun(o.merkez.x, o.merkez.y)) return "öğenin yerine dokunuldu"
        // Son çare: tıklanabilen üst öğe
        var k: AccessibilityNodeInfo? = n.parent
        var d = 0
        while (k != null && d < 5) {
            if (k.isClickable && k.performAction(AccessibilityNodeInfo.ACTION_CLICK)) return "üstteki tıklanabilir öğeye dokunuldu"
            k = k.parent
            d++
        }
        return "dokunulamadı"
    }

    fun uzunBas(o: Oge): String {
        if (o.paket == Ekran.KILIT_PAKETI) return "Bu öğe Aile Kilidi'ne ait, ona dokunmam yasak."
        val n = o.node
        if (try { n.refresh() } catch (_: Exception) { false } && n.isLongClickable &&
            n.performAction(AccessibilityNodeInfo.ACTION_LONG_CLICK)) return "uzun basıldı"
        return if (noktayaDokun(o.merkez.x, o.merkez.y, uzun = true)) "uzun basıldı" else "uzun basılamadı"
    }

    fun yaz(o: Oge?, metin: String): String {
        if (o?.paket == Ekran.KILIT_PAKETI) return "Bu alan Aile Kilidi'ne ait, yazmam yasak."
        var hedef: AccessibilityNodeInfo? = o?.node
        if (hedef != null) try { hedef.refresh() } catch (_: Exception) { }
        if (hedef != null && !hedef.isEditable) {
            // Önce alana dokun, açılan yazı alanını bul.
            dokun(o!!)
            Thread.sleep(500)
            hedef = odaktakiAlan()
        }
        if (hedef == null) hedef = odaktakiAlan()
        if (hedef == null) return "yazı alanı bulunamadı; önce yazı alanına dokun"
        if (hedef.isPassword) return "şifre alanına yazmam; kullanıcının kendisi yazmalı"
        val b = Bundle()
        b.putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, metin)
        return if (hedef.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, b)) "yazıldı" else "yazılamadı"
    }

    fun enter(): String {
        if (Build.VERSION.SDK_INT < 30) return "bu Android sürümünde enter tuşu yok; ara/gönder düğmesine dokun"
        val n = odaktakiAlan() ?: return "odakta yazı alanı yok"
        return if (n.performAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_IME_ENTER.id)) "enter'a basıldı"
        else "enter'a basılamadı; ara/gönder düğmesine dokun"
    }

    private fun odaktakiAlan(): AccessibilityNodeInfo? =
        try { s.rootInActiveWindow?.findFocus(AccessibilityNodeInfo.FOCUS_INPUT) } catch (_: Exception) { null }

    /** yon: asagi = sayfanın aşağısını göster (parmak yukarı kayar). */
    fun kaydir(yon: String, o: Oge?): String {
        val b = Ekran.boyut(s)
        val alan = o?.sinir ?: android.graphics.Rect(0, b.y / 8, b.x, b.y * 7 / 8)
        val cx = alan.centerX()
        val cy = alan.centerY()
        val dy = alan.height() * 3 / 10
        val dx = alan.width() * 3 / 10
        val ok = when (yon) {
            "yukari" -> surukle(cx, cy - dy, cx, cy + dy)
            "sola" -> surukle(cx - dx, cy, cx + dx, cy)
            "saga" -> surukle(cx + dx, cy, cx - dx, cy)
            else -> surukle(cx, cy + dy, cx, cy - dy)
        }
        return if (ok) "kaydırıldı" else "kaydırılamadı"
    }

    fun genel(eylem: Int, ad: String): String =
        if (s.performGlobalAction(eylem)) ad else "$ad yapılamadı"

    // ---------- Uygulamalar ve sistem ----------

    private fun sade(t: String): String {
        val k = t.lowercase(Locale("tr", "TR")).replace('ı', 'i')
        return Normalizer.normalize(k, Normalizer.Form.NFD).replace(Regex("\\p{Mn}+"), "").replace(Regex("[^a-z0-9]"), "")
    }

    /** Ana ekrandaki uygulamalar: ad -> paket. */
    fun uygulamalar(): List<Pair<String, String>> {
        val pm = s.packageManager
        val i = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        return pm.queryIntentActivities(i, 0)
            .map { it.loadLabel(pm).toString() to it.activityInfo.packageName }
            .distinctBy { it.second }
            .sortedBy { it.first.lowercase(Locale("tr", "TR")) }
    }

    fun uygulamaAc(ad: String): String {
        val liste = uygulamalar()
        val a = sade(ad)
        if (a.isEmpty()) return "uygulama adı boş"
        val bulunan = liste.firstOrNull { sade(it.first) == a }
            ?: liste.firstOrNull { sade(it.first).startsWith(a) }
            ?: liste.firstOrNull { sade(it.first).contains(a) }
            ?: liste.firstOrNull { a.contains(sade(it.first)) && sade(it.first).length >= 3 }
            ?: liste.firstOrNull { it.second.lowercase().contains(a) }
            ?: liste.minByOrNull { mesafe(sade(it.first), a) }?.takeIf { mesafe(sade(it.first), a) <= 2 }
            ?: return "\"$ad\" adında uygulama bulunamadı. Telefondaki uygulamalar: " +
                liste.joinToString(", ") { it.first }.take(1500)
        return paketAc(bulunan.second, bulunan.first)
    }

    fun paketAc(paket: String, ad: String): String {
        if (paket == Ekran.KILIT_PAKETI) return "Aile Kilidi'ni açamam; o ebeveynlerin işi."
        val niyet = s.packageManager.getLaunchIntentForPackage(paket) ?: return "$ad açılamadı"
        niyet.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
        return try { s.startActivity(niyet); "$ad açıldı" } catch (e: Exception) { "$ad açılamadı" }
    }

    private fun mesafe(a: String, b: String): Int {
        val d = IntArray(b.length + 1) { it }
        for (i in 1..a.length) {
            var once = d[0]
            d[0] = i
            for (j in 1..b.length) {
                val t = d[j]
                d[j] = minOf(d[j] + 1, d[j - 1] + 1, once + if (a[i - 1] == b[j - 1]) 0 else 1)
                once = t
            }
        }
        return d[b.length]
    }

    /** Bağlantı açar. tel: numarayı sadece çeviriciye yazar, aramayı kullanıcı başlatır. */
    fun baglantiAc(adres: String): String {
        val u = Uri.parse(adres.trim())
        val niyet = if (u.scheme == "tel") Intent(Intent.ACTION_DIAL, u) else Intent(Intent.ACTION_VIEW, u)
        niyet.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        return try { s.startActivity(niyet); "açıldı" } catch (_: ActivityNotFoundException) { "bunu açacak uygulama yok" }
        catch (_: Exception) { "açılamadı" }
    }

    fun alarmKur(saat: String, etiket: String): String {
        val m = Regex("(\\d{1,2})[:.](\\d{2})").find(saat) ?: return "saat SS:DD biçiminde olmalı"
        val sa = m.groupValues[1].toInt()
        val dk = m.groupValues[2].toInt()
        if (sa > 23 || dk > 59) return "geçersiz saat"
        val i = Intent(AlarmClock.ACTION_SET_ALARM)
            .putExtra(AlarmClock.EXTRA_HOUR, sa)
            .putExtra(AlarmClock.EXTRA_MINUTES, dk)
            .putExtra(AlarmClock.EXTRA_SKIP_UI, true)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (etiket.isNotBlank()) i.putExtra(AlarmClock.EXTRA_MESSAGE, etiket)
        return try { s.startActivity(i); "alarm %02d:%02d için kuruldu".format(sa, dk) } catch (_: Exception) { "saat uygulaması alarm kurmayı kabul etmedi" }
    }

    fun zamanlayici(saniye: Int): String {
        if (saniye <= 0) return "süre geçersiz"
        val i = Intent(AlarmClock.ACTION_SET_TIMER)
            .putExtra(AlarmClock.EXTRA_LENGTH, saniye)
            .putExtra(AlarmClock.EXTRA_SKIP_UI, true)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        return try { s.startActivity(i); "$saniye saniyelik zamanlayıcı kuruldu" } catch (_: Exception) { "saat uygulaması zamanlayıcıyı kabul etmedi" }
    }

    fun fener(acik: Boolean): String = try {
        val cm = s.getSystemService(Context.CAMERA_SERVICE) as CameraManager
        val id = cm.cameraIdList.firstOrNull { cm.getCameraCharacteristics(it).get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true }
        if (id == null) "bu telefonda fener yok" else { cm.setTorchMode(id, acik); if (acik) "fener açıldı" else "fener kapatıldı" }
    } catch (_: Exception) { "fenere ulaşılamadı (kamera kullanımda olabilir)" }

    /** deger: yukari, asagi, kapat, ac ya da 0-100 arası yüzde. Medya sesini ayarlar. */
    fun sesSeviyesi(deger: String): String {
        val am = s.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val st = AudioManager.STREAM_MUSIC
        val bayrak = AudioManager.FLAG_SHOW_UI
        val sayi = Regex("\\d+").find(deger)?.value?.toIntOrNull()
        when {
            sayi != null -> am.setStreamVolume(st, am.getStreamMaxVolume(st) * sayi.coerceIn(0, 100) / 100, bayrak)
            deger.contains("kapat") || deger.contains("sessiz") -> am.adjustStreamVolume(st, AudioManager.ADJUST_MUTE, bayrak)
            deger.contains("ac") || deger.contains("aç") -> am.adjustStreamVolume(st, AudioManager.ADJUST_UNMUTE, bayrak)
            deger.contains("asagi") || deger.contains("aşağı") || deger.contains("kis") || deger.contains("kıs") -> repeat(2) { am.adjustStreamVolume(st, AudioManager.ADJUST_LOWER, bayrak) }
            else -> repeat(2) { am.adjustStreamVolume(st, AudioManager.ADJUST_RAISE, bayrak) }
        }
        return "medya sesi şimdi %" + (am.getStreamVolume(st) * 100 / am.getStreamMaxVolume(st).coerceAtLeast(1))
    }
}
