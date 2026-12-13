package com.beranmeva.asistan

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.view.MotionEvent
import android.view.View
import kotlin.math.hypot

/**
 * Ayarlarda kilit desenini kaydetmek için 3x3 noktalı çizim alanı. Noktalar 1 2 3 / 4 5 6 / 7 8 9 diye sayılır;
 * Android'deki gibi iki noktanın tam ortasındaki nokta kendiliğinden eklenir.
 */
class DesenGorunumu(c: Context) : View(c) {

    private val secilen = ArrayList<Int>() // 1-9
    private var parmakX = -1f
    private var parmakY = -1f
    private val d = resources.displayMetrics.density

    private val bos = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFF94A3B8.toInt() }
    private val dolu = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFF4F46E5.toInt() }
    private val cizgi = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = 0x994F46E5.toInt()
        style = Paint.Style.STROKE
        strokeWidth = 8 * d
        strokeCap = Paint.Cap.ROUND
    }

    /** Çizilen nokta sırası ("12369"); boşsa "". */
    val sira: String get() = secilen.joinToString("")

    /** Çizim bitince (parmak kalkınca) çağrılır. */
    var bitti: (() -> Unit)? = null

    fun temizle() {
        secilen.clear()
        invalidate()
    }

    override fun onMeasure(w: Int, h: Int) {
        val s = MeasureSpec.getSize(w).coerceAtMost((260 * d).toInt())
        setMeasuredDimension(s, s)
    }

    private fun mx(n: Int) = width / 3f * ((n - 1) % 3) + width / 6f
    private fun my(n: Int) = height / 3f * ((n - 1) / 3) + height / 6f

    override fun onDraw(c: Canvas) {
        for (i in 1 until secilen.size) c.drawLine(mx(secilen[i - 1]), my(secilen[i - 1]), mx(secilen[i]), my(secilen[i]), cizgi)
        if (parmakX >= 0 && secilen.isNotEmpty()) c.drawLine(mx(secilen.last()), my(secilen.last()), parmakX, parmakY, cizgi)
        for (n in 1..9) c.drawCircle(mx(n), my(n), if (n in secilen) 14 * d else 8 * d, if (n in secilen) dolu else bos)
    }

    override fun onTouchEvent(e: MotionEvent): Boolean {
        when (e.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                parent?.requestDisallowInterceptTouchEvent(true) // sayfa kaymasın
                secilen.clear()
                dokun(e.x, e.y)
            }
            MotionEvent.ACTION_MOVE -> dokun(e.x, e.y)
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                parmakX = -1f
                parent?.requestDisallowInterceptTouchEvent(false)
                bitti?.invoke()
            }
        }
        invalidate()
        return true
    }

    private fun dokun(x: Float, y: Float) {
        parmakX = x
        parmakY = y
        val yaricap = width / 3f * 0.32f
        for (n in 1..9) {
            if (n in secilen || hypot(x - mx(n), y - my(n)) > yaricap) continue
            val ara = secilen.lastOrNull()?.let { SesliKilit.araNokta(it, n) }
            if (ara != null && ara !in secilen) secilen.add(ara)
            secilen.add(n)
        }
    }
}
