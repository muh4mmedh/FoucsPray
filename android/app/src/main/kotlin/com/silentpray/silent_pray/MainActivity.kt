package com.silentpray.silent_pray

import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import com.google.android.gms.common.api.ResolvableApiException
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.LocationSettingsRequest
import com.google.android.gms.location.Priority
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private var turnOnResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val app = applicationContext
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "silent_pray/quiet")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "configure", "status", "restore", "quietNow" -> worker.execute { answer(app, call, result) }
                    "turnOnLocation" -> turnOnLocation(result)
                    "openShortcuts", "runShortcut" -> result.success(false) // iPhone only.
                    else -> result.notImplemented()
                }
            }
    }

    /** Shows Google's own dialog that turns on location and Location Accuracy. */
    private fun turnOnLocation(result: MethodChannel.Result) {
        val request = LocationSettingsRequest.Builder()
            .addLocationRequest(LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, 10_000).build())
            .setAlwaysShow(true)
            .build()
        LocationServices.getSettingsClient(this).checkLocationSettings(request)
            .addOnSuccessListener { result.success(true) }
            .addOnFailureListener { error ->
                try {
                    (error as ResolvableApiException).startResolutionForResult(this, TURN_ON_LOCATION)
                    turnOnResult?.success(false)
                    turnOnResult = result
                } catch (_: Exception) {
                    result.success(false) // No dialog on this phone.
                }
            }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != TURN_ON_LOCATION) return
        turnOnResult?.success(resultCode == RESULT_OK)
        turnOnResult = null
    }

    private fun answer(context: Context, call: MethodCall, result: MethodChannel.Result) {
        val main = Handler(Looper.getMainLooper())
        try {
            val store = Store(context)
            when (call.method) {
                "configure" -> configure(context, store, call)
                "restore" -> synchronized(Store.lock) { Sound(context, store).run(store.visit.turnSoundBackOn()) }
                "quietNow" -> synchronized(Store.lock) {
                    val (next, action) = store.presence.goQuiet()
                    Sound(context, store).apply(next, action)
                }
            }
            val status = synchronized(Store.lock) { status(context, store) }
            main.post { result.success(status) }
        } catch (e: WatchError) {
            main.post { result.error(e.code, e.message, null) }
        } catch (e: Exception) {
            main.post { result.error("watch_failed", e.message, null) }
        }
    }

    private fun configure(context: Context, store: Store, call: MethodCall) {
        val places = call.argument<List<Map<String, Any>>>("places")!!.map {
            Place(
                it["id"] as String,
                it["name"] as String,
                (it["lat"] as Number).toDouble(),
                (it["lng"] as Number).toDouble(),
                (it["radius"] as Number).toFloat(),
                it["remind"] == true,
            )
        }.distinctBy { it.id }
        val mode = call.argument<String>("mode")!!
        synchronized(Store.lock) {
            // Saved first, so the list is kept even when watching fails below.
            store.places = places
            // Reminders switched off and on again: "Not here" is forgotten.
            if (places.none { it.remind }) store.notHere = emptySet()
            val sound = Sound(context, store)
            val (next, action) = store.presence.keepOnly(places)
            sound.apply(next, action)
            sound.changeMode(mode)
            if (places.isEmpty()) {
                WatchService.stop(context)
                sound.refreshNotification()
            }
        }
        if (places.isEmpty()) return
        WatchService.check(context)
        // Outside the lock: finding the position can take seconds.
        val fix = WatchService.locate(context)
        if (fix != null && isFresh(fix, SystemClock.elapsedRealtime())) {
            // The person is looking at the app: no minute of waiting.
            synchronized(Store.lock) { WatchService.follow(context, store, fix, emptyMap(), 0) }
        }
        WatchService.start(context)
    }

    private fun status(context: Context, store: Store): Map<String, Any?> {
        val presence = store.presence
        val visit = presence.visit
        val working = WatchService.running && try {
            WatchService.check(context)
            true
        } catch (_: WatchError) {
            false
        }
        val places = store.places
        // A quiet place is named before a reminder place the person chose to be quiet at.
        val visiting = places.filter { it.id in visit.inside }
        val inside = visiting.firstOrNull { !it.remind }
            ?: visiting.firstOrNull()
            ?: places.firstOrNull { it.id in presence.reminding }
        val remind = visiting.isEmpty() && inside != null && Sound(context, store).audible()
        return mapOf(
            "watching" to if (working) places.size else 0,
            "insideName" to inside?.name,
            "quieted" to visit.quieted,
            "remind" to remind,
            "lat" to store.centre?.first,
            "lng" to store.centre?.second,
        )
    }

    private companion object {
        val worker = Executors.newSingleThreadExecutor()
        const val TURN_ON_LOCATION = 71
    }
}
