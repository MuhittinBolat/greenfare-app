package com.onaysoft.greenfare

import android.Manifest
import android.app.Activity
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.media.projection.MediaProjectionConfig
import android.media.projection.MediaProjectionManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.security.advancedprotection.AdvancedProtectionManager
import com.onaysoft.greenfare.engine.TextLine
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        Pipeline.init(this)
        MethodChannel(engine.dartExecutor.binaryMessenger, "greenfare/native").setMethodCallHandler(::onCall)
        EventChannel(engine.dartExecutor.binaryMessenger, "greenfare/events").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(a: Any?, sink: EventChannel.EventSink) { Pipeline.onChange = { Pipeline.main.post { sink.success("changed") } } }
            override fun onCancel(a: Any?) { Pipeline.onChange = null }
        })
    }

    private fun onCall(c: MethodCall, r: MethodChannel.Result) {
        when (c.method) {
            "setConfig" -> { Pipeline.store.saveConfig(c.arguments as String); Pipeline.applyConfig(); r.success(null) }
            "drain" -> r.success(Pipeline.store.drain())
            "ack" -> { Pipeline.store.ack(); r.success(null) }
            "shift" -> r.success(Pipeline.store.shift?.toString())
            "startShift" -> {
                if (Pipeline.store.config.raw.optString("reader") == "capture" && !CaptureService.running) {
                    if (pending != null) { r.success(false); return }
                    pending = r
                    val m = getSystemService(MediaProjectionManager::class.java)
                    // Android 14 varsayılan olarak "tek uygulama" önerir; sürücü birden çok uygulama kullandığı için bütün ekran istenir.
                    val i = if (Build.VERSION.SDK_INT >= 34) m.createScreenCaptureIntent(MediaProjectionConfig.createConfigForDefaultDisplay()) else m.createScreenCaptureIntent()
                    @Suppress("DEPRECATION") startActivityForResult(i, CAPTURE)
                } else { Pipeline.startShift(); r.success(true) }
            }
            "stopShift" -> { Pipeline.stopShift(); r.success(null) }
            "health" -> r.success(health())
            "open" -> { open(c.arguments as String); r.success(null) }
            "request" -> {
                val list = when (c.arguments as String) {
                    "location" -> arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION)
                    else -> if (Build.VERSION.SDK_INT >= 33) arrayOf(Manifest.permission.POST_NOTIFICATIONS) else { open("notifications"); r.success(null); return }   // Android 12 ve altında izin penceresi yoktur.
                }
                requestPermissions(list, 7); r.success(null)
            }
            "practice" -> {
                @Suppress("UNCHECKED_CAST") Pipeline.practice((c.arguments as List<String>).map { TextLine(it) })
                r.success(true)
            }
            "resetHud" -> { Pipeline.hud.resetPosition(); r.success(null) }
            "deleteShots" -> { Pipeline.store.shots.deleteRecursively(); r.success(null) }
            else -> r.notImplemented()
        }
    }

    override fun onResume() { super.onResume(); Pipeline.ownScreen = true; Pipeline.applyConfig() }   // İzin ayarlardan açılmış olabilir.
    override fun onPause() { Pipeline.ownScreen = false; super.onPause() }
    override fun onRequestPermissionsResult(code: Int, p: Array<out String>, g: IntArray) { super.onRequestPermissionsResult(code, p, g); Pipeline.applyConfig(); Pipeline.onChange?.invoke() }

    private fun health(): Map<String, Any?> {
        val enabled = Settings.Secure.getString(contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES) ?: ""
        val name = ComponentName(this, OfferReaderService::class.java)
        fun ok(p: String) = checkSelfPermission(p) == PackageManager.PERMISSION_GRANTED
        val guard = Build.VERSION.SDK_INT >= 36 && try { getSystemService(AdvancedProtectionManager::class.java)?.isAdvancedProtectionEnabled ?: false } catch (_: Exception) { false }
        return mapOf(
            "platform" to "android", "fresh" to Pipeline.store.fresh, "sdk" to Build.VERSION.SDK_INT, "device" to "${Build.MANUFACTURER} ${Build.MODEL}",
            "accessibility" to enabled.split(':').any { ComponentName.unflattenFromString(it) == name },
            "readerRunning" to OfferReaderService.running, "captureRunning" to CaptureService.running,
            "overlay" to Settings.canDrawOverlays(this),
            "notifications" to getSystemService(NotificationManager::class.java).areNotificationsEnabled(),
            "location" to ok(Manifest.permission.ACCESS_FINE_LOCATION),
            "battery" to getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(packageName),
            "advancedProtection" to guard, "shift" to Pipeline.active, "lastRead" to Pipeline.lastReadAt, "lastOffer" to Pipeline.lastOfferAt,
        )
    }

    private fun open(what: String) {
        val self = Uri.parse("package:$packageName")
        val i = when (what) {
            "accessibility" -> Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)
            "overlay" -> Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, self)
            "battery" -> Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
            "notifications" -> Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
            else -> Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, self)
        }
        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)   // Simgesine basınca ayarlar değil GreenFare açılsın.
        try { startActivity(i) } catch (_: Exception) { startActivity(Intent(Settings.ACTION_SETTINGS)) }
    }

    @Deprecated("") override fun onActivityResult(code: Int, result: Int, data: Intent?) {
        @Suppress("DEPRECATION") super.onActivityResult(code, result, data)
        if (code != CAPTURE) return
        val r = pending; pending = null
        if (result != Activity.RESULT_OK || data == null) { r?.success(false); return }
        startForegroundService(Intent(this, CaptureService::class.java).putExtra("code", result).putExtra("data", data))
        Pipeline.startShift()
        r?.success(true)
    }

    override fun onDestroy() { Pipeline.onChange = null; super.onDestroy() }

    private companion object { const val CAPTURE = 11 }
}
