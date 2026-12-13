package com.beranmeva.asistan

import android.content.Context
import android.content.Intent
import android.os.SystemClock

/**
 * "YouTube'u aç", "feneri kapat", "sesi kıs" gibi kısa komutları telefonun içinde anlar:
 * Gemini'ye hiç gidilmez, iş söz biter bitmez yapılır. Emin olunamayan her şey (fazladan kelime,
 * düşük güven, adı benzeyen iki uygulama, "interneti aç" gibi iki anlamlı istek) Gemini'ye bırakılır.
 */
object HizliKomut {

    enum class Tur { UYGULAMA, FENER, SES }

    /** tur UYGULAMA: paket ve ad; FENER: acik; SES: yon (ac, kapat, kis, artir). */
    class Komut(val tur: Tur, val paket: String = "", val ad: String = "", val acik: Boolean = true, val yon: String = "")

    class Uygulama(val ad: String, val paket: String, val anahtar: String, val kelimeler: List<String>)

    /** Her kelime için Vosk'un en az bu kadar emin olması gerekir. */
    private const val EN_AZ_GUVEN = 0.6

    private val ONCE = setOf("lutfen", "hemen", "simdi", "bana", "hadi", "bir", "sunu", "acaba")
    private val SONRA = setOf("lutfen", "hemen", "simdi", "bakalim", "artik", "hadi")
    private val AC = setOf("ac", "acsana", "acin", "aciver", "acar", "baslat", "calistir")
    private val AC2 = setOf("acarmisin", "acabilirmisin", "acarmisiniz", "acabilirmisiniz", "acarmsin", "baslatirmisin", "calistirirmisin")
    private val KAPAT = setOf("kapat", "kapatsana", "kapatin", "sondur", "kapa")
    private val KAPAT2 = setOf("kapatirmisin", "kapatabilirmisin", "kaparmisin", "sondururmusun")
    private val KIS = setOf("kis", "kissana", "azalt", "dusur", "alcalt")
    private val ARTIR = setOf("artir", "yukselt") // "sesi aç" zaten AC'de

    private val FENER = setOf("fener", "feneri", "fenerini", "elfeneri", "elfenerini", "flas", "flasi", "flasini", "isik", "isigi", "isigini")
    private val SES = setOf("ses", "sesi", "sesini", "medyasesi", "muziksesi", "muziginsesi")

    /**
     * İki anlamlı ya da ayar isteyen sözler: "interneti aç" mobil veri de olabilir, tarayıcı da.
     * Bunlar (ve Aile Kilidi ile ilgili her şey) her zaman Gemini'ye gider.
     */
    private val BELIRSIZ = listOf(
        "internet", "wifi", "vayfay", "wayfay", "kablosuz", "bluetooth", "blutut", "bulutut", "konum", "gps",
        "mobilveri", "veri", "hucresel", "ucak", "hotspot", "erisim", "nfc", "ekran", "parlaklik", "titresim",
        "sessiz", "karanlik", "gece", "tema", "kilit", "kilid", "sifre", "parola", "aile", "ebeveyn", "erisilebilirlik",
    )

    /** Yabancı uygulama adlarının Türkçe okunuşu -> uygulama adı. Kelimenin başı da tutabilir ("yutubmuzik"). */
    private val OKUNUS = mapOf(
        "yutub" to "youtube", "yutup" to "youtube", "yutube" to "youtube",
        "vatsap" to "whatsapp", "vatsab" to "whatsapp", "vatsapp" to "whatsapp", "whatsap" to "whatsapp",
        "feysbuk" to "facebook", "fesbuk" to "facebook",
        "insta" to "instagram", "instegram" to "instagram",
        "krom" to "chrome", "gugilkrom" to "chrome", "guglkrom" to "chrome",
        "spotifay" to "spotify", "netfliks" to "netflix", "netflik" to "netflix",
        "cimeyl" to "gmail", "cimeil" to "gmail", "gimeyl" to "gmail", "cimail" to "gmail",
        "gugil" to "google", "gugul" to "google", "gugl" to "google",
        "pleystor" to "playstore", "pleystore" to "playstore", "playstor" to "playstore", "pleyistor" to "playstore",
        "tivitir" to "twitter", "tuvitir" to "twitter", "tivitter" to "twitter",
        "zum" to "zoom", "skayp" to "skype", "mesencir" to "messenger", "mesenjir" to "messenger",
        "snepcet" to "snapchat", "snapcet" to "snapchat", "kepkat" to "capcut", "kapkat" to "capcut",
        "tims" to "teams",
    )

    @Volatile private var liste: List<Uygulama> = emptyList()
    @Volatile private var zaman = 0L
    /** Uygulama listesi her değiştiğinde artar (komut tanıyıcı kelime listesini yenilesin). */
    @Volatile var surum = 0
        private set

    /** Ana ekrandaki uygulamalar (2 dakika saklanır; Aile Kilidi ve asistanın kendisi hariç). */
    fun uygulamalar(c: Context): List<Uygulama> {
        val simdi = SystemClock.elapsedRealtime()
        if (liste.isNotEmpty() && simdi - zaman < 120_000) return liste
        val pm = c.packageManager
        val l = try {
            pm.queryIntentActivities(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER), 0)
                .distinctBy { it.activityInfo.packageName }
                .filter { it.activityInfo.packageName != Ekran.KILIT_PAKETI && it.activityInfo.packageName != c.packageName }
                .map {
                    val ad = it.loadLabel(pm).toString()
                    Uygulama(ad, it.activityInfo.packageName, Uyandirici.sade(ad),
                        ad.split(Regex("[\\s\\-_.:]+")).map { k -> Uyandirici.sade(k) }.filter { k -> k.length >= 4 })
                }
        } catch (_: Exception) { emptyList() }
        if (l.map { it.paket + "|" + it.ad }.toSet() != liste.map { it.paket + "|" + it.ad }.toSet()) surum++
        liste = l
        zaman = simdi
        return l
    }

    private val TR = java.util.Locale("tr", "TR")

    /** Komut tanıyıcıya verilen sözler (modelin bilmediği sözler atılır). */
    private val KOMUT_SOZLERI = listOf(
        "aç", "açar", "açarmısın", "mısın", "misin", "açabilir", "açsana", "açın", "açıver", "başlat", "çalıştır",
        "kapat", "kapatır", "kapatsana", "kapa", "söndür", "kıs", "kısar", "azalt", "düşür", "artır", "yükselt",
        "lütfen", "hemen", "şimdi", "bana", "bir", "şunu", "hadi", "sesi", "ses", "sesini", "feneri", "fener", "fenerini",
        "el", "ışığı", "ışık", "flaş", "flaşı", "uygulamasını", "uygulaması", "uygulamayı", "uygulama",
        // İki anlamlı istekler de tanınsın ki başka bir uygulama adına benzetilmesin (sonra Gemini'ye gider)
        "internet", "interneti", "wifi", "vayfay", "kablosuz", "bluetooth", "konum", "konumu", "veri", "mobil", "uçak",
        "modu", "modunu", "ekran", "ekranı", "parlaklık", "parlaklığı", "kilit", "kilidi", "şifre", "şifreyi", "aile",
        "ve", "ile", "da", "de", "ara", "yaz", "gönder", "oku", "kaç", "ne", "nasıl", "nerede",
    )

    /** Türkçe belirtme eki ve iyelik halleri: kamera -> kamerayı, saat -> saati, müzik -> müziği. */
    fun haller(w: String): Set<String> {
        val out = linkedSetOf(w)
        val sesli = w.lastOrNull { it in "aeıioöuü" } ?: return out
        val e = when (sesli) { 'a', 'ı' -> 'ı'; 'o', 'u' -> 'u'; 'e', 'i' -> 'i'; else -> 'ü' }
        val son = w.last()
        if (son in "aeıioöuü") { out.add(w + "y" + e); out.add(w + "n" + e); out.add(w + "s" + e + "n" + e) }
        else {
            out.add(w + e)
            val yumusak = when (son) { 'k' -> 'ğ'; 'p' -> 'b'; 't' -> 'd'; 'ç' -> 'c'; else -> null }
            if (yumusak != null) out.add(w.dropLast(1) + yumusak + e)
        }
        return out
    }

    /** Komut tanıyıcının kelime listesi: uyandırma sözü, uygulama adları (ekleriyle), komut sözleri, [unk]. */
    fun dilbilgisiKelimeleri(uygulamalar: List<Uygulama>, sozluk: Set<String>, uyandirma: List<String>): List<String> {
        val k = LinkedHashSet<String>()
        k.addAll(uyandirma.filter { it in sozluk })
        for (u in uygulamalar) {
            val kelime = u.ad.lowercase(TR).split(Regex("[^\\p{L}\\p{N}]+")).filter { it.length >= 2 }
            for (w in kelime) k.addAll(haller(w).filter { it in sozluk })
            val bitisik = kelime.joinToString("")
            if (kelime.size > 1 && bitisik in sozluk) k.add(bitisik)
        }
        k.addAll(KOMUT_SOZLERI.filter { it in sozluk })
        k.add("[unk]")
        return k.toList()
    }

    /**
     * kelimeler: uyandırma sözünden sonra duyulanlar (kelime, güven).
     * Telefonda hemen yapılabilecek bir komutsa onu, değilse null döndürür.
     */
    fun coz(kelimeler: List<Pair<String, Double>>, uygulamalar: List<Uygulama>): Komut? {
        if (kelimeler.isEmpty() || kelimeler.size > 7) return null
        // Anlaşılmayan bir söz ("[unk]") ya da emin olunmayan bir kelime varsa Gemini'ye bırak
        if (kelimeler.any { it.first == "[unk]" || it.second < EN_AZ_GUVEN }) return null
        val k = kelimeler.map { Uyandirici.sade(it.first) }.filter { it.isNotEmpty() }
            .dropWhile { it in ONCE }.dropLastWhile { it in SONRA }
        if (k.size < 2) return null
        // Fiil sonda olmalı: "YouTube'u aç", "feneri kapatır mısın". Sonrasında başka söz varsa ("... ve ara") Gemini'ye.
        val son2 = if (k.size >= 3) k[k.size - 2] + k[k.size - 1] else ""
        val (fiil, nesne) = when {
            son2 in AC2 -> "ac" to k.dropLast(2)
            son2 in KAPAT2 -> "kapat" to k.dropLast(2)
            k.last() in AC -> "ac" to k.dropLast(1)
            k.last() in KAPAT -> "kapat" to k.dropLast(1)
            k.last() in KIS -> "kis" to k.dropLast(1)
            k.last() in ARTIR -> "artir" to k.dropLast(1)
            else -> return null
        }
        if (nesne.isEmpty() || nesne.size > 4) return null
        val n = nesne.joinToString("")
        if (n in FENER) return when (fiil) {
            "ac" -> Komut(Tur.FENER, acik = true)
            "kapat" -> Komut(Tur.FENER, acik = false)
            else -> null
        }
        if (n in SES) return Komut(Tur.SES, yon = fiil)
        if (fiil != "ac") return null
        if (BELIRSIZ.any { n.startsWith(it) }) return null
        val u = uygulamaBul(n, uygulamalar) ?: return null
        return Komut(Tur.UYGULAMA, u.paket, u.ad)
    }

    /** Söylenen addan tek bir uygulama bulur; iki uygulama aynı derecede uyuyorsa null (Gemini sorsun). */
    fun uygulamaBul(soylenen: String, liste: List<Uygulama>): Uygulama? {
        var n = soylenen
        for (e in listOf("uygulamasini", "uygulamasi", "uygulamayi", "uygulama", "programini", "programi")) {
            if (n.endsWith(e) && n.length > e.length + 2) { n = n.removeSuffix(e); break }
        }
        val adaylar = LinkedHashSet<String>()
        adaylar.add(n)
        // Türkçe belirtme eki: kamerayı, hesap makinesini, YouTube'u, ayarları
        if (n.length >= 5 && n.takeLast(2) in setOf("yi", "yu", "ni", "nu")) adaylar.add(n.dropLast(2))
        if (n.length >= 4 && n.last() in "iu") adaylar.add(n.dropLast(1))
        // Yabancı adların okunuşu: "yutub" -> youtube
        for (a in adaylar.toList()) {
            val bas = OKUNUS.keys.filter { a.startsWith(it) }.maxByOrNull { it.length } ?: continue
            adaylar.add(OKUNUS.getValue(bas) + a.removePrefix(bas))
        }
        fun tek(l: List<Uygulama>): Uygulama? = l.distinctBy { it.paket }.singleOrNull()

        // 1) adı birebir: "kamera" -> Kamera
        for (a in adaylar) {
            val t = liste.filter { it.anahtar == a }
            if (t.isNotEmpty()) return tek(t)
        }
        // 2) adın kelimelerinden biri: "haritalar" -> Google Haritalar
        for (a in adaylar) {
            if (a.length < 4) continue
            val t = liste.filter { a in it.kelimeler }
            if (t.isNotEmpty()) return tek(t)
        }
        // 3) adın başı: "hesap" -> Hesap Makinesi (en az 4 harf)
        for (a in adaylar) {
            if (a.length < 4) continue
            val t = liste.filter { it.anahtar.startsWith(a) }
            if (t.isNotEmpty()) return tek(t)
        }
        // 4) bir-iki harf yanlış duyulmuş: "muzig" -> Müzik
        for (a in adaylar) {
            if (a.length < 5) continue
            val sinir = if (a.length >= 8) 2 else 1
            val t = liste.filter { mesafe(it.anahtar, a) <= sinir || it.kelimeler.any { k -> mesafe(k, a) <= sinir } }
            if (t.isNotEmpty()) return tek(t)
        }
        return null
    }

    private fun mesafe(a: String, b: String): Int {
        if (kotlin.math.abs(a.length - b.length) > 2) return 99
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
}
