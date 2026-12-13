package com.beranmeva.asistan

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.media.AudioManager
import android.media.ToneGenerator
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Sürekli dinleme. Mikrofonu kendisi açar, sesi telefonda inceler; "Asistan" duyulana kadar
 * hiçbir ses dışarı gitmez. Android, sürekli dinleyen uygulamanın bildirim göstermesini şart koşar.
 */
class KulakServisi : Service() {

    companion object {
        @Volatile var ornek: KulakServisi? = null
            private set
        private const val KANAL = "kulak"
        private const val BILDIRIM = 7
        private const val KAPAT = "kapat"
        /** "Asistan"lı cümlenin bittiğini anlamak için sessizlik (kare; 35 x 20 ms = 0,7 sn). */
        private const val CUMLE_SONU = 35
        /** "Asistan"ın bitişinden sonra sayılmayan kare (0,3 sn) ve komut sayılması için gereken konuşma karesi (0,24 sn). */
        private const val ATLA = 15
        private const val KOMUT_KARE = 12

        /** Uygulama öndeyken çağrılmalı (Android mikrofonu ancak öyle verir). */
        fun baslat(c: Context) {
            val i = Intent(c, KulakServisi::class.java)
            try { if (Build.VERSION.SDK_INT >= 26) c.startForegroundService(i) else c.startService(i) } catch (_: Exception) { }
        }

        fun durdur(c: Context) {
            c.stopService(Intent(c, KulakServisi::class.java))
        }
    }

    private lateinit var ayar: Ayarlar
    @Volatile private var calis = false
    @Volatile var durumYazisi = "Hazırlanıyor…"
        private set
    private var kilit: PowerManager.WakeLock? = null
    private var bip: ToneGenerator? = null

    /** Asistanın "şimdi dinle" isteği (sorulara cevap, devam sözü, balona dokunma). */
    private class Istek(val baslamaBekle: Long, val bipli: Boolean, val takip: Boolean) {
        val bitti = CountDownLatch(1)
        @Volatile var sonuc: Soz? = null
    }
    @Volatile private var istek: Istek? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        ayar = Ayarlar(this)
        ornek = this
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // Ön plan bildirimi hemen (Android şartı), sonra kontroller.
        try {
            if (Build.VERSION.SDK_INT >= 29) startForeground(BILDIRIM, bildirim(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
            else startForeground(BILDIRIM, bildirim())
        } catch (_: Exception) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (intent?.action == KAPAT) {
            ayar.surekli = false
            stopSelf()
            return START_NOT_STICKY
        }
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (!calis) {
            calis = true
            if (ayar.ekranKapaliyken) {
                val pm = getSystemService(POWER_SERVICE) as PowerManager
                kilit = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "asistan:kulak").also { it.acquire() }
            }
            Thread({ dongu() }, "kulak").start()
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        calis = false
        istek?.bitti?.countDown()
        if (ornek === this) ornek = null
        try { kilit?.release() } catch (_: Exception) { }
        try { bip?.release() } catch (_: Exception) { }
        super.onDestroy()
    }

    private fun bildirim(): Notification {
        val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26 && nm.getNotificationChannel(KANAL) == null) {
            val k = NotificationChannel(KANAL, "Sürekli dinleme", NotificationManager.IMPORTANCE_LOW)
            k.description = "\"Asistan\" sözünü beklerken görünür"
            k.setShowBadge(false)
            nm.createNotificationChannel(k)
        }
        val ac = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        val kapat = PendingIntent.getService(this, 1, Intent(this, KulakServisi::class.java).setAction(KAPAT), PendingIntent.FLAG_IMMUTABLE)
        val soz = Ayarlar(this).uyandirmaSozu.replaceFirstChar { it.titlecase() }
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, KANAL) else @Suppress("DEPRECATION") Notification.Builder(this)
        return b.setSmallIcon(R.drawable.ic_stat_mic)
            .setContentTitle("Sesli Asistan dinliyor")
            .setContentText("“$soz” de ve ne istediğini söyle. Ses, bu söz duyulana kadar telefondan çıkmaz.")
            .setOngoing(true)
            .setContentIntent(ac)
            .addAction(Notification.Action.Builder(null, "Kapat", kapat).build())
            .build()
    }

    /** Asistan dinleme istediğinde (ana iş parçacığı dışından). Söyleneni (ses ve telefonun yazıya dökümü) döndürür. */
    fun dinle(baslamaBekle: Long, bipli: Boolean, takip: Boolean = false): Soz? {
        if (!calis) return null
        val i = Istek(baslamaBekle, bipli, takip)
        istek = i
        i.bitti.await(baslamaBekle + 25_000, TimeUnit.MILLISECONDS)
        if (istek === i) istek = null
        return i.sonuc
    }

    /** Asistan durdurulunca bekleyen dinlemeyi bırak. */
    fun dinlemeyiIptal() {
        val i = istek
        istek = null
        i?.bitti?.countDown()
    }

    private fun bipCal() {
        try {
            if (bip == null) bip = ToneGenerator(AudioManager.STREAM_MUSIC, 70)
            bip?.startTone(ToneGenerator.TONE_PROP_BEEP, 120)
        } catch (_: Exception) { }
    }

    private fun dongu() {
        var hata = ""
        val uy: Uyandirici? = try { Uyandirici(this, ayar.uyandirmaSozu) } catch (e: Throwable) { hata = e.message ?: e.javaClass.simpleName; null }
        durumYazisi = if (uy == null) "Ses modeli yüklenemedi ($hata): “${ayar.uyandirmaSozu}” sözü algılanamaz" else "“${ayar.uyandirmaSozu}” sözünü bekliyor"
        val mik = Mikrofon()
        val vad = Vad()
        val kare = ShortArray(Mikrofon.KARE)
        val onceki = ArrayDeque<ShortArray>()
        var parcalar = ArrayList<ShortArray>()
        var konusmada = false
        var yuksek = 0
        var sessizKare = 0
        var erkenUyandi = false
        var sayac = 0
        var ekranAcik = true
        val pm = getSystemService(POWER_SERVICE) as PowerManager

        try {
            while (calis) {
                // Ekran kapalıyken (ayar kapalıysa) mikrofonu bırak, pil harcamasın.
                if (sayac++ % 25 == 0) ekranAcik = pm.isInteractive
                val i = istek
                if (!ekranAcik && !ayar.ekranKapaliyken && i == null) {
                    mik.kapat()
                    if (konusmada) { konusmada = false; uy?.sifirla() }
                    if (erkenUyandi) { erkenUyandi = false; uy?.komutIptal(); yanlisUyanma() }
                    durumYazisi = "Ekran kapalı, bekliyor"
                    Thread.sleep(500)
                    sayac = 0
                    continue
                }
                if (!mik.ac()) { durumYazisi = "Mikrofon açılamadı (başka uygulama kullanıyor olabilir)"; Thread.sleep(1000); continue }

                if (i != null) {
                    // Asistan dinlememizi istedi
                    if (i.bipli) bipiAtla(mik, kare)
                    uy?.sifirla()
                    uy?.komutBasla(emptyList())
                    val pcm = Cumle.yakala({ okuVeTani(mik, uy, it) }, vad, i.baslamaBekle, { !calis || istek !== i })
                    val d = uy?.bitir()
                    val kel = if (pcm == null) { uy?.komutIptal(); null } else uy?.komutSozu(uy.komutKelimeleri(d, true, emptyList()))
                    val sifre = if (pcm != null && uy != null && kilitAcilabilir()) uy.sifreAdaylari(pcm) else null
                    i.sonuc = if (sifre != null) Soz(takip = i.takip, sifreAdaylari = sifre)
                    else pcm?.let { Soz(wav = Wav.yap(it), takip = i.takip, kelimeler = kel) }
                    i.bitti.countDown()
                    if (istek === i) istek = null
                    konusmada = false; erkenUyandi = false; onceki.clear(); uy?.sifirla()
                    continue
                }

                if (!mik.oku(kare)) { mik.kapat(); Thread.sleep(300); continue }
                // Asistan konuşurken kendi sesini duymasın
                if (AsistanServisi.ornek?.konusuyorMu == true) {
                    if (konusmada) { konusmada = false; uy?.sifirla() }
                    if (erkenUyandi) { erkenUyandi = false; uy?.komutIptal(); yanlisUyanma() }
                    onceki.clear()
                    continue
                }
                if (uy == null) continue
                if (durumYazisi.startsWith("Ekran") || durumYazisi.startsWith("Mikrofon")) durumYazisi = "“${ayar.uyandirmaSozu}” sözünü bekliyor"

                val db = vad.db(kare)
                val k = kare.copyOf()
                if (!konusmada) {
                    onceki.addLast(k)
                    if (onceki.size > 15) onceki.removeFirst()
                    if (vad.konusma(db)) {
                        if (++yuksek >= 3) {
                            konusmada = true
                            sessizKare = 0
                            parcalar = ArrayList(onceki)
                            onceki.clear()
                            for (p in parcalar) uy.besle(p)
                        }
                    } else {
                        yuksek = 0
                        vad.ogren(db)
                    }
                } else {
                    parcalar.add(k)
                    uy.besle(k)
                    if (erkenUyandi) uy.komutBesle(k)
                    // Söz bitmeden "Asistan" duyulduysa hemen göster, Gemini bağlantısını hazırla ve
                    // komut tanıyıcıyı başlat (cümle bitince "YouTube'u aç" hazır olsun)
                    if (!erkenUyandi && parcalar.size % 8 == 0 && uy.kismiUyandi()) {
                        erkenUyandi = true
                        uy.komutBasla(parcalar)
                        erkenUyan()
                    }
                    sessizKare = if (vad.sessiz(db)) sessizKare + 1 else 0
                    if (sessizKare >= CUMLE_SONU || parcalar.size >= 600) { // 0,7 sn sessizlik ya da 12 sn
                        konusmada = false
                        yuksek = 0
                        val d = uy.bitir()
                        var kac = uy.ara(d)
                        if (kac >= 0 && uy.dilbilgisi) kac = if (ardindaKonusma(parcalar, uy.sozdenSonra(d), vad)) 1 else 0
                        val beslendi = erkenUyandi
                        val cumleParcalari = parcalar
                        if (kac >= 0) uyandi(Cumle.birlestir(parcalar), kac, { uy.sonrasi(uy.komutKelimeleri(d, beslendi, cumleParcalari)) }, uy, mik, vad, kare)
                        else if (erkenUyandi) { uy.komutIptal(); yanlisUyanma() }
                        erkenUyandi = false
                        parcalar = ArrayList()
                    }
                }
            }
        } catch (_: InterruptedException) {
        } finally {
            mik.kapat()
            uy?.close()
        }
    }

    /**
     * "Asistan"dan sonra konuşma sürdü mü? (Dar dilbilgisinde sonraki sözcükler yazılmadığı için sesin gücüne bakılır.)
     * Tanıyıcı sözün bitişini biraz erken gösterdiği için ilk 0,3 sn sayılmaz; denemelerde yalnız "Asistan"
     * denince bu kısımdan sonra hiç konuşma kalmadı, komutlu cümlelerde 30-60 kare kaldı.
     */
    private fun ardindaKonusma(parcalar: List<ShortArray>, saniye: Double, vad: Vad): Boolean {
        if (saniye <= 0) return false
        val n = (saniye * 1000 / Mikrofon.KARE_MS).toInt() - ATLA
        if (n <= 0) return false
        var sesli = 0
        for (j in maxOf(0, parcalar.size - n) until parcalar.size) if (vad.konusma(vad.db(parcalar[j]))) sesli++
        return sesli >= KOMUT_KARE
    }

    /** Kilidi sesle açma ayarlıysa ve telefon şifreyle kilitliyse. */
    private fun kilitAcilabilir(): Boolean = try { SesliKilit.kayitli(this) && SesliKilit.kilitli(this) } catch (_: Exception) { false }

    /** Mikrofondan bir kare okur ve telefonun yazıya dökmesi için tanıyıcıya da verir. */
    private fun okuVeTani(mik: Mikrofon, uy: Uyandirici?, k: ShortArray): Boolean {
        val ok = mik.oku(k)
        if (ok) { uy?.besle(k); uy?.komutBesle(k) }
        return ok
    }

    /** "Asistan" daha cümle bitmeden duyuldu: balon hemen kırmızı, bağlantı ve uygulama listesi hazırlanır. */
    private fun erkenUyan() {
        val a = AsistanServisi.ornek ?: return
        if (a.calisiyorMu) return // çalışırken "Asistan" = dur; o karar cümle bitince verilir
        a.durum(Durum.DINLIYOR)
        Thread {
            try { HizliKomut.uygulamalar(this) } catch (_: Exception) { }
            try { a.gemini.isit() } catch (_: Exception) { }
        }.start()
    }

    /** Kesin sonuçta "Asistan" çıkmadı: balonu geri al. */
    private fun yanlisUyanma() {
        val a = AsistanServisi.ornek ?: return
        if (!a.calisiyorMu) a.durum(Durum.BOSTA)
    }

    /** Bip sesini kayda almamak için ~300 ms'yi at. */
    private fun bipiAtla(mik: Mikrofon, kare: ShortArray) {
        bipCal()
        repeat(15) { if (!mik.oku(kare)) return }
    }

    private fun uyandi(
        cumle: ShortArray, sonrasindaKelime: Int, sonrasi: () -> List<Pair<String, Double>>?,
        uy: Uyandirici, mik: Mikrofon, vad: Vad, kare: ShortArray,
    ) {
        val a = AsistanServisi.ornek ?: return
        if (a.calisiyorMu) { a.durdur(); return } // çalışırken "Asistan" = dur
        val kilit = kilitAcilabilir()
        if (sonrasindaKelime >= 1 && Wav.saniye(cumle) > 1.2) {
            // Kilit ekranında "Asistan, şifre bir iki üç dört": şifre telefonda anlaşılır, dışarı gitmez
            if (kilit) uy.sifreAdaylari(cumle)?.let { a.sesliKomut(Soz(sifreAdaylari = it)); return }
            // "Asistan, YouTube'u aç" gibi tek nefeste söylendi: hepsi gider
            // (telefon anladıysa Gemini'ye hiç gitmeden yapılır)
            a.sesliKomut(Soz(wav = Wav.yap(cumle), kelimeler = sonrasi()))
            return
        }
        // Sadece "Asistan" dendi: bip, sonra komutu dinle
        a.durum(Durum.DINLIYOR)
        a.anlat("Dinliyorum…")
        bipiAtla(mik, kare)
        uy.sifirla()
        uy.komutBasla(emptyList())
        val komut = Cumle.yakala({ okuVeTani(mik, uy, it) }, vad, 6000, { !calis })
        val d = uy.bitir()
        if (komut == null) { uy.komutIptal(); a.durum(Durum.BOSTA); a.anlat("Bir şey duyamadım"); return }
        if (kilit) uy.sifreAdaylari(komut)?.let { uy.komutIptal(); a.sesliKomut(Soz(sifreAdaylari = it)); return }
        a.sesliKomut(Soz(wav = Wav.yap(komut), kelimeler = uy.komutSozu(uy.komutKelimeleri(d, true, emptyList()))))
    }
}
