package com.silentpray.silent_pray

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import com.google.android.gms.location.Geofence
import com.google.android.gms.location.GeofenceStatusCodes
import com.google.android.gms.location.GeofencingEvent
import java.util.concurrent.Executors

/** Geofence events, the notification button, restart and app update. */
class EventReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val pending = goAsync()
        val app = context.applicationContext
        // One thread, so events are handled in the order they arrive.
        worker.execute {
            try {
                synchronized(Store.lock) { handle(app, intent) }
            } catch (e: Exception) {
                Log.w("SilentPray", "Event not handled", e)
            } finally {
                pending.finish()
            }
        }
    }

    private fun handle(context: Context, intent: Intent) {
        val store = Store(context)
        val sound = Sound(context, store)
        val fences = Fences(context, store)
        when (intent.action) {
            FENCE -> onFence(store, sound, fences, GeofencingEvent.fromIntent(intent) ?: return)
            RESTORE -> sound.run(store.visit.turnSoundBackOn())
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> {
                // The notification is gone after a restart, while the phone may still be quiet.
                sound.refreshNotification()
                store.watching = 0
                // No location request from the background: use the last centre.
                store.centre?.let { if (store.places.isNotEmpty()) fences.register(it) }
            }
        }
    }

    private fun onFence(store: Store, sound: Sound, fences: Fences, event: GeofencingEvent) {
        if (event.hasError()) {
            // Location was turned off: the geofences are gone. A visit in progress stays quiet.
            if (event.errorCode == GeofenceStatusCodes.GEOFENCE_NOT_AVAILABLE) store.watching = 0
            return
        }
        val ids = event.triggeringGeofences.orEmpty().map { it.requestId }.toSet()
        when (event.geofenceTransition) {
            Geofence.GEOFENCE_TRANSITION_DWELL -> {
                // Ignore places dropped since the geofences were registered.
                val known = store.places.map { it.id }.toSet()
                sound.run(store.visit.arrive(ids intersect known))
            }
            Geofence.GEOFENCE_TRANSITION_EXIT -> {
                sound.run(store.visit.leave(ids))
                if (Fences.PERIMETER in ids) {
                    val location = event.triggeringLocation
                    val centre = location?.let { it.latitude to it.longitude } ?: store.centre ?: return
                    fences.register(centre)
                }
            }
        }
    }

    companion object {
        const val FENCE = "com.silentpray.silent_pray.FENCE"
        const val RESTORE = "com.silentpray.silent_pray.RESTORE"
        private val worker = Executors.newSingleThreadExecutor()
    }
}
