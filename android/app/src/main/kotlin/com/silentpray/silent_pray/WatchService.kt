package com.silentpray.silent_pray

import android.Manifest
import android.annotation.SuppressLint
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationManager
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.SystemClock
import android.util.Log
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability
import com.google.android.gms.location.LocationCallback
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationResult
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority
import com.google.android.gms.tasks.CancellationTokenSource
import com.google.android.gms.tasks.Tasks
import java.util.concurrent.TimeUnit

/** A failure with one of the channel contract's error codes. */
class WatchError(val code: String, message: String) : Exception(message)

/** Follows the phone's position, with the app closed too, and notices arriving and leaving. */
class WatchService : Service() {
    // Fixes are handled on this thread, inside the callback, while Android still keeps the phone awake.
    private val thread = HandlerThread("watch")
    private val handler by lazy { Handler(thread.looper) }
    private val client by lazy { LocationServices.getFusedLocationProviderClient(this) }
    private var interval: Check? = null
    private var last: Fix? = null
    private var clocks = emptyMap<String, Long>()

    private val callback = object : LocationCallback() {
        override fun onLocationResult(result: LocationResult) {
            try {
                result.locations.forEach { onFix(it.toFix()) }
            } catch (e: Exception) {
                Log.w(TAG, "Fix not handled", e)
            }
        }
    }

    /** Location was turned off or on again. */
    private val locationMode = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (locationOn(context)) restart()
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        thread.start()
        val filter = IntentFilter(LocationManager.PROVIDERS_CHANGED_ACTION)
        if (Build.VERSION.SDK_INT >= 28) filter.addAction(LocationManager.MODE_CHANGED_ACTION)
        registerReceiver(locationMode, filter, null, handler)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val store = Store(this)
        try {
            val notification = Sound(this, store).notification()
            if (Build.VERSION.SDK_INT >= 29) {
                startForeground(Sound.ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
            } else {
                startForeground(Sound.ID, notification)
            }
        } catch (e: Exception) {
            // The permission was taken away. A quiet visit keeps its notification.
            Log.w(TAG, "Cannot watch", e)
            running = false
            Sound(this, store).refreshNotification()
            stopSelf()
            return START_NOT_STICKY
        }
        if (store.places.isEmpty()) {
            stop(this)
            return START_NOT_STICKY
        }
        running = true
        // Also after the list changed: look again straight away.
        handler.post { restart() }
        return START_STICKY
    }

    override fun onDestroy() {
        running = false
        unregisterReceiver(locationMode)
        client.removeLocationUpdates(callback)
        thread.quitSafely()
        super.onDestroy()
    }

    private fun restart() {
        interval = null
        val reminders = synchronized(Store.lock) { Store(this).places.all { it.remind } }
        ask(if (reminders) Check(60_000, false) else Check(OFTEN_MS, true))
    }

    private fun onFix(fix: Fix) {
        // Android may repeat a fix when asked again.
        val before = last
        if (!isFresh(fix, SystemClock.elapsedRealtime()) || (before != null && fix.timeMs <= before.timeMs)) return
        last = fix
        val places = synchronized(Store.lock) {
            val store = Store(this)
            clocks = follow(this, store, fix, clocks, DWELL_MS)
            store.places
        }
        val moved = before?.let { distanceM(it.lat, it.lng, fix.lat, fix.lng) } ?: 0.0
        // While a clock runs, look often, so driving past is seen.
        val next = plan(places, fix.lat, fix.lng, moved, clocks.keys)
        // No coordinates: enough to see from a log why a phone did or did not switch.
        Log.i(TAG, "Fix, accuracy ${fix.accuracyM.toInt()} m, next in ${next.ms / 1000} s")
        ask(next)
    }

    @SuppressLint("MissingPermission") // A SecurityException is caught.
    private fun ask(next: Check) {
        if (next == interval) return
        interval = next
        // High accuracy for quiet places: a balanced request does not switch GPS on, so it can
        // miss an arrival, and the position it gives is often too vague to use. A reminder can
        // stand that, and there are too many reminder places to pay for GPS.
        val priority = if (next.precise) Priority.PRIORITY_HIGH_ACCURACY else Priority.PRIORITY_BALANCED_POWER_ACCURACY
        val request = LocationRequest.Builder(priority, next.ms)
            // Fixes that other apps cause are free, so take them as they come.
            .setMinUpdateIntervalMillis(5_000)
            .build()
        try {
            client.requestLocationUpdates(request, callback, thread.looper)
        } catch (e: SecurityException) {
            Log.w(TAG, "Location not allowed", e)
            interval = null
        }
    }

    companion object {
        private const val TAG = "SilentPray"

        @Volatile
        var running = false
            private set

        fun start(context: Context) {
            if (!allowed(context)) return
            val intent = Intent(context, WatchService::class.java)
            try {
                if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent) else context.startService(intent)
                running = true
            } catch (e: Exception) {
                // Android 12+ does not let every background event start a service.
                Log.w(TAG, "Watching not started", e)
            }
        }

        fun stop(context: Context) {
            running = false
            context.stopService(Intent(context, WatchService::class.java))
        }

        /** Precise location, all the time. */
        fun allowed(context: Context): Boolean {
            val needed = mutableListOf(Manifest.permission.ACCESS_FINE_LOCATION)
            if (Build.VERSION.SDK_INT >= 29) needed += Manifest.permission.ACCESS_BACKGROUND_LOCATION
            return needed.all { context.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }
        }

        private fun locationOn(context: Context): Boolean {
            val manager = context.getSystemService(LocationManager::class.java)
            return if (Build.VERSION.SDK_INT >= 28) {
                manager.isLocationEnabled
            } else {
                manager.isProviderEnabled(LocationManager.GPS_PROVIDER) ||
                    manager.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
            }
        }

        /** Throws when watching cannot work at all. */
        fun check(context: Context) {
            if (!allowed(context)) throw WatchError("location_permission", "Location must be allowed all the time.")
            if (!locationOn(context)) throw WatchError("location_off", "Location is turned off.")
            if (GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(context) != ConnectionResult.SUCCESS) {
                throw WatchError("watch_failed", "Google Play services is not available on this phone.")
            }
        }

        /** The current position, else the last known one. Blocks, so call it off the main thread. */
        @SuppressLint("MissingPermission") // check() runs first.
        fun locate(context: Context): Fix? {
            val client = LocationServices.getFusedLocationProviderClient(context)
            val cancel = CancellationTokenSource()
            val location: Location? = try {
                Tasks.await(client.getCurrentLocation(Priority.PRIORITY_HIGH_ACCURACY, cancel.token), 10, TimeUnit.SECONDS)
            } catch (_: Exception) {
                cancel.cancel()
                null
            } ?: try {
                Tasks.await(client.lastLocation, 2, TimeUnit.SECONDS)
            } catch (_: Exception) {
                null
            }
            return location?.toFix()
        }

        /** Applies one fix to the visit and returns the running clocks. Needs Store.lock. */
        fun follow(context: Context, store: Store, fix: Fix, clocks: Map<String, Long>, dwellMs: Long): Map<String, Long> {
            val sound = Sound(context, store)
            val next = observe(store.places, store.presence, clocks, store.notHere, sound.audible(), fix, dwellMs)
            sound.apply(next.presence, next.action, next.post)
            store.centre = fix.lat to fix.lng
            return next.clocks
        }

        private fun Location.toFix() = Fix(
            latitude,
            longitude,
            if (hasAccuracy()) accuracy else Float.MAX_VALUE,
            elapsedRealtimeNanos / 1_000_000,
        )
    }
}
