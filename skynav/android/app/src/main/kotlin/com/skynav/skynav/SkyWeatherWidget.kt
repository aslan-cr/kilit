package com.skynav.skynav

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import es.antonborri.home_widget.HomeWidgetProvider

/** Görüntüyü Flutter üretir (widget_art.dart; uygulama ya da arka plan görevi); burada yalnızca gösterilir. */
class SkyWeatherWidget : HomeWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray, widgetData: SharedPreferences) {
        for (id in ids) {
            val open = Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            val click = PendingIntent.getActivity(context, 0, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            // Kareler varsa hareketli (kar/yağmur), yoksa tek resim
            WidgetFrames.update(context, manager, id, widgetData, "weather_img", click)
        }
    }
}
