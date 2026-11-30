package com.skynav.skynav

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.graphics.BitmapFactory
import android.widget.RemoteViews

/**
 * Widget görüntüsü: Flutter'ın ürettiği kareler ("<anahtar>_f0" … "_f5") varsa ViewFlipper ile sırayla gösterilir
 * (kar, yağmur, yıldız hareketi). Kare yoksa ya da Android'in widget bellek sınırı aşılırsa tek resim gösterilir.
 */
object WidgetFrames {
    private val FRAME_IDS = intArrayOf(R.id.f0, R.id.f1, R.id.f2, R.id.f3, R.id.f4, R.id.f5)

    fun update(context: Context, manager: AppWidgetManager, id: Int, data: SharedPreferences, key: String, click: PendingIntent) {
        val paths = FRAME_IDS.indices.mapNotNull { data.getString("${key}_f$it", null) }
        if (paths.size == FRAME_IDS.size) {
            try {
                val v = RemoteViews(context.packageName, R.layout.widget_anim)
                for (i in FRAME_IDS.indices) {
                    val bmp = BitmapFactory.decodeFile(paths[i]) ?: throw IllegalStateException("kare okunamadı")
                    v.setImageViewBitmap(FRAME_IDS[i], bmp)
                }
                v.setOnClickPendingIntent(R.id.widget_root, click)
                manager.updateAppWidget(id, v)
                return
            } catch (e: Exception) {
                // bellek sınırı ya da eksik kare: tek resme düş
            }
        }
        val v = RemoteViews(context.packageName, R.layout.widget_image)
        val path = data.getString(key, null)
        if (path != null) {
            val bmp = BitmapFactory.decodeFile(path)
            if (bmp != null) v.setImageViewBitmap(R.id.widget_image, bmp)
        }
        v.setOnClickPendingIntent(R.id.widget_root, click)
        manager.updateAppWidget(id, v)
    }
}
