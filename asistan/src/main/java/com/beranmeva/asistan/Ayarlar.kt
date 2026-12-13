package com.beranmeva.asistan

import android.content.Context

/** Uygulamanın küçük ayarları. Gemini anahtarı yalnızca bu cihazda, uygulamanın kendi alanında durur. */
class Ayarlar(c: Context) {
    private val p = c.applicationContext.getSharedPreferences("asistan", Context.MODE_PRIVATE)

    var anahtar: String
        get() = p.getString("anahtar", "") ?: ""
        set(v) = p.edit().putString("anahtar", v.trim()).apply()

    /** Kullanıcının seçtiği model. Boşsa otomatik seçilir. */
    var model: String
        get() = p.getString("model", "") ?: ""
        set(v) = p.edit().putString("model", v.trim()).apply()

    /** Son çalışan model: otomatik seçimde önce bu denenir (boşa 404 almayalım). */
    var calisanModel: String
        get() = p.getString("calisanModel", "") ?: ""
        set(v) = p.edit().putString("calisanModel", v).apply()

    /** Ekran görüntüsü de gönderilsin mi (Android 11+). Daha akıllı ama biraz daha yavaş. */
    var goruntu: Boolean
        get() = p.getBoolean("goruntu", true)
        set(v) = p.edit().putBoolean("goruntu", v).apply()

    /** Ekranda yüzen mikrofon balonu. */
    var balon: Boolean
        get() = p.getBoolean("balon", true)
        set(v) = p.edit().putBoolean("balon", v).apply()

    /** Sürekli dinleme: "Asistan" deyince uyanır. */
    var surekli: Boolean
        get() = p.getBoolean("surekli", false)
        set(v) = p.edit().putBoolean("surekli", v).apply()

    var uyandirmaSozu: String
        get() = (p.getString("uyandirmaSozu", "") ?: "").ifBlank { "asistan" }
        set(v) = p.edit().putString("uyandirmaSozu", v.trim().lowercase(java.util.Locale("tr", "TR"))).apply()

    /** Ekran kapalıyken de dinlesin mi (daha çok pil). */
    var ekranKapaliyken: Boolean
        get() = p.getBoolean("ekranKapaliyken", false)
        set(v) = p.edit().putBoolean("ekranKapaliyken", v).apply()

    var balonX: Int
        get() = p.getInt("balonX", -1)
        set(v) = p.edit().putInt("balonX", v).apply()

    var balonY: Int
        get() = p.getInt("balonY", -1)
        set(v) = p.edit().putInt("balonY", v).apply()
}
