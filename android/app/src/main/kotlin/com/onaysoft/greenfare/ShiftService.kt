package com.onaysoft.greenfare

import android.annotation.SuppressLint
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.location.LocationRequest
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.os.SystemClock
import com.onaysoft.greenfare.engine.MileMeter

/** Vardiya boyunca yolu ölçer. Vardiya bitince konum da kapanır. */
class ShiftService : Service(), LocationListener {
    private lateinit var meter: MileMeter
    private var savedAt = 0L

    override fun onBind(i: Intent?): IBinder? = null

    @SuppressLint("MissingPermission") // Pipeline izni denetledikten sonra başlatır.
    override fun onStartCommand(i: Intent?, flags: Int, startId: Int): Int {
        Pipeline.init(this)
        val n = Pipeline.shiftNotification()
        try {
            if (Build.VERSION.SDK_INT >= 29) startForeground(Pipeline.SHIFT_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION) else startForeground(Pipeline.SHIFT_ID, n)
        } catch (_: Exception) { Pipeline.locationFailed(); stopSelf(); return START_NOT_STICKY }
        val shift = Pipeline.store.shift
        if (shift == null) { stopSelf(); return START_NOT_STICKY }
        meter = MileMeter(shift.optDouble("meters", 0.0))
        val lm = getSystemService(LocationManager::class.java)
        lm.removeUpdates(this)
        try {
            if (Build.VERSION.SDK_INT >= 31) {
                // Yüksek doğruluk istenmezse sistem GPS'i hiç açmaz ve yol 0 kalır.
                val r = LocationRequest.Builder(3000L).setQuality(LocationRequest.QUALITY_HIGH_ACCURACY).setMinUpdateDistanceMeters(8f).build()
                val provider = if (lm.hasProvider(LocationManager.FUSED_PROVIDER)) LocationManager.FUSED_PROVIDER else LocationManager.GPS_PROVIDER
                lm.requestLocationUpdates(provider, r, Pipeline.executor, this)
            } else lm.requestLocationUpdates(LocationManager.GPS_PROVIDER, 3000L, 8f, this, Pipeline.handler.looper)
        } catch (_: Exception) { Pipeline.locationFailed(); stopSelf() }
        return START_STICKY
    }

    override fun onLocationChanged(l: Location) {
        if (!meter.feed(l.latitude, l.longitude, l.accuracy.toDouble(), l.elapsedRealtimeNanos / 1_000_000)) return
        val now = SystemClock.elapsedRealtime()
        if (now - savedAt > 5000) { savedAt = now; Pipeline.addMeters(meter.meters) }
    }
    override fun onProviderDisabled(p: String) {}
    override fun onProviderEnabled(p: String) {}
    @Deprecated("") override fun onStatusChanged(p: String?, s: Int, e: Bundle?) {}

    override fun onDestroy() {
        getSystemService(LocationManager::class.java).removeUpdates(this)
        super.onDestroy()
    }
}

/** Bildirimdeki "Vardiyayı bitir". */
class StopReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) { Pipeline.init(c); Pipeline.stopShift() }
}
