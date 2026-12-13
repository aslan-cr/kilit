package com.beranmeva.asistan

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper

/**
 * Görünmez, bir an açılıp kapanan ekran. Android mikrofonu ancak uygulama öndeyken başlatılan
 * servise verir; telefon yeniden başlayınca sürekli dinlemeyi bu ekran üzerinden açarız.
 */
class BaslatActivity : Activity() {
    private var basladi = false

    override fun onResume() {
        super.onResume()
        if (!basladi) {
            basladi = true
            if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED && KulakServisi.ornek == null) {
                KulakServisi.baslat(this)
            }
            // Servis ön plana geçene kadar kısa bir süre açık kal
            Handler(Looper.getMainLooper()).postDelayed({
                finish()
                @Suppress("DEPRECATION")
                overridePendingTransition(0, 0)
            }, 600)
        }
    }
}
