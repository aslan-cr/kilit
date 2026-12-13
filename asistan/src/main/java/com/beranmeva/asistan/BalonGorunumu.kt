package com.beranmeva.asistan

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.os.SystemClock
import android.view.View
import kotlin.math.min
import kotlin.math.sin

/** Yüzen mikrofon balonu. Renk durumu gösterir: mor boşta, kırmızı dinliyor, turuncu düşünüyor, camgöbeği yapıyor, yeşil konuşuyor. */
class BalonGorunumu(c: Context) : View(c) {

    var durum = Durum.BOSTA
        set(v) { field = v; invalidate() }

    private val boya = Paint(Paint.ANTI_ALIAS_FLAG)
    private val cizgi = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeCap = Paint.Cap.ROUND }
    private val kutu = RectF()

    private fun renkler(): IntArray = when (durum) {
        Durum.BOSTA -> intArrayOf(0xFF6366F1.toInt(), 0xFF7C3AED.toInt())
        Durum.DINLIYOR -> intArrayOf(0xFFEF4444.toInt(), 0xFFDB2777.toInt())
        Durum.DUSUNUYOR -> intArrayOf(0xFFF59E0B.toInt(), 0xFFEA580C.toInt())
        Durum.YAPIYOR -> intArrayOf(0xFF06B6D4.toInt(), 0xFF0E7490.toInt())
        Durum.KONUSUYOR -> intArrayOf(0xFF22C55E.toInt(), 0xFF15803D.toInt())
    }

    override fun onDraw(c: Canvas) {
        val w = width.toFloat()
        val h = height.toFloat()
        val cx = w / 2
        val cy = h / 2
        val r = min(w, h) / 2 * 0.80f
        val t = SystemClock.uptimeMillis() / 1000f
        val renk = renkler()

        // Dinlerken dışa yayılan halka
        if (durum == Durum.DINLIYOR || durum == Durum.KONUSUYOR) {
            val f = (t * 1.2f) % 1f
            boya.shader = null
            boya.color = Color.argb((90 * (1 - f)).toInt(), Color.red(renk[0]), Color.green(renk[0]), Color.blue(renk[0]))
            c.drawCircle(cx, cy, r + (min(w, h) / 2 - r) * f * 1.2f, boya)
        }
        // Gölge
        boya.shader = null
        boya.color = 0x33000000
        c.drawCircle(cx, cy + r * 0.06f, r, boya)
        // Gövde
        val nabiz = if (durum == Durum.DINLIYOR) 1f + 0.04f * sin(t * 8f) else 1f
        boya.shader = LinearGradient(cx - r, cy - r, cx + r, cy + r, renk[0], renk[1], Shader.TileMode.CLAMP)
        c.drawCircle(cx, cy, r * nabiz, boya)
        boya.shader = null
        if (isPressed) { boya.color = 0x33FFFFFF; c.drawCircle(cx, cy, r, boya) }

        // Düşünürken dönen yay
        if (durum == Durum.DUSUNUYOR || durum == Durum.YAPIYOR) {
            cizgi.color = Color.WHITE
            cizgi.strokeWidth = r * 0.10f
            kutu.set(cx - r * 0.82f, cy - r * 0.82f, cx + r * 0.82f, cy + r * 0.82f)
            c.drawArc(kutu, (t * 360f) % 360f, 100f, false, cizgi)
        }

        // Mikrofon simgesi
        boya.color = Color.WHITE
        val mw = r * 0.30f
        val mh = r * 0.62f
        kutu.set(cx - mw / 2, cy - mh * 0.75f, cx + mw / 2, cy + mh * 0.25f)
        c.drawRoundRect(kutu, mw / 2, mw / 2, boya)
        cizgi.color = Color.WHITE
        cizgi.strokeWidth = r * 0.09f
        kutu.set(cx - mw * 0.95f, cy - mh * 0.45f, cx + mw * 0.95f, cy + mh * 0.42f)
        c.drawArc(kutu, 0f, 180f, false, cizgi)
        c.drawLine(cx, cy + mh * 0.42f, cx, cy + mh * 0.62f, cizgi)

        if (durum != Durum.BOSTA) postInvalidateOnAnimation()
    }
}
