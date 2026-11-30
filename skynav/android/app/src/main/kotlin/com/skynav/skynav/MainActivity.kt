package com.skynav.skynav

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** İkon değiştirme artık skynav_icon eklentisinde (arka plan görevinde de çalışır). */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "skynav/native")
        // Bildirimdeki "Durdur": servis, Dart tarafındaki mikseri susturur.
        MixerService.onStop = { channel.invokeMethod("mixerStop", null) }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "installer" -> result.success(installer())
                "mixerService" -> {
                    try {
                        if (call.argument<Boolean>("on") == true) {
                            MixerService.start(this, call.argument<String>("title") ?: "Uyku mikseri", call.argument<String>("text") ?: "")
                        } else {
                            MixerService.stop(this)
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                // Pil optimizasyonu: arka plan güncellemesinin (widget, logo, bildirim) güvenilirliği için
                "batteryUnrestricted" -> result.success(batteryUnrestricted())
                "batterySettings" -> result.success(openBatterySettings())
                else -> result.notImplemented()
            }
        }
    }

    private fun batteryUnrestricted(): Boolean = try {
        (getSystemService(Context.POWER_SERVICE) as PowerManager).isIgnoringBatteryOptimizations(packageName)
    } catch (e: Exception) { false }

    /** Telefonun pil optimizasyonu listesini açar (izin gerektirmez); olmazsa uygulamanın ayar sayfası. */
    private fun openBatterySettings(): Boolean {
        for (intent in listOf(
            Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS),
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")),
        )) {
            try {
                startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                return true
            } catch (e: Exception) {
            }
        }
        return false
    }

    private fun installer(): String? = try {
        if (android.os.Build.VERSION.SDK_INT >= 30) packageManager.getInstallSourceInfo(packageName).installingPackageName
        else @Suppress("DEPRECATION") packageManager.getInstallerPackageName(packageName)
    } catch (e: Exception) { null }
}
