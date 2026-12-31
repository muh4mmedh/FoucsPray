package com.silentpray.silent_pray

import android.Manifest
import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationManager
import android.os.Build
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability
import com.google.android.gms.common.api.ApiException
import com.google.android.gms.location.Geofence
import com.google.android.gms.location.GeofenceStatusCodes
import com.google.android.gms.location.GeofencingRequest
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority
import com.google.android.gms.tasks.CancellationTokenSource
import com.google.android.gms.tasks.Tasks
import java.util.concurrent.TimeUnit

/** A failure with one of the channel contract's error codes. */
class WatchError(val code: String, message: String) : Exception(message)

/**
 * The geofences around the nearest places. Everything here blocks, so call it off the main thread.
 * [register] and [remove] also need Store.lock held.
 */
class Fences(private val context: Context, private val store: Store) {
    private val geofencing by lazy { LocationServices.getGeofencingClient(context) }

    private val pendingIntent by lazy {
        // Mutable: Play services adds the event to the intent.
        val mutable = if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
        PendingIntent.getBroadcast(
            context,
            1,
            Intent(context, EventReceiver::class.java).setAction(EventReceiver.FENCE),
            PendingIntent.FLAG_UPDATE_CURRENT or mutable,
        )
    }

    /** Throws when watching cannot work at all. */
    fun check() {
        val needed = mutableListOf(Manifest.permission.ACCESS_FINE_LOCATION)
        if (Build.VERSION.SDK_INT >= 29) needed += Manifest.permission.ACCESS_BACKGROUND_LOCATION
        if (needed.any { context.checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }) {
            throw WatchError("location_permission", "Location must be allowed all the time.")
        }
        if (!locationOn()) throw WatchError("location_off", "Location is turned off.")
        if (GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(context) != ConnectionResult.SUCCESS) {
            throw WatchError("watch_failed", "Google Play services is not available on this phone.")
        }
    }

    private fun locationOn(): Boolean {
        val manager = context.getSystemService(LocationManager::class.java)
        return if (Build.VERSION.SDK_INT >= 28) {
            manager.isLocationEnabled
        } else {
            manager.isProviderEnabled(LocationManager.GPS_PROVIDER) ||
                manager.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
        }
    }

    /** The current position, else the last known one, else the saved centre. */
    @SuppressLint("MissingPermission") // check() runs first.
    fun locate(): Pair<Double, Double>? {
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
        return location?.let { it.latitude to it.longitude } ?: synchronized(Store.lock) { store.centre }
    }

    /** Replaces all geofences with the ones nearest to [centre]. */
    @SuppressLint("MissingPermission") // check() runs first.
    fun register(centre: Pair<Double, Double>) {
        val (lat, lng) = centre
        val watch = chooseWatch(store.places, lat, lng)
        // A place no longer watched would never report that it was left.
        Sound(context, store).run(store.visit.keepOnly(watch.places.map { it.id }.toSet()))
        store.watching = 0
        store.centre = centre
        if (watch.places.isEmpty()) return remove()
        try {
            check()
            await(geofencing.removeGeofences(pendingIntent))
            val exitToo = if (store.visit.inside.isEmpty()) 0 else GeofencingRequest.INITIAL_TRIGGER_EXIT
            val places = watch.places.map {
                fence(it.id, it.lat, it.lng, it.radius)
                    .setTransitionTypes(Geofence.GEOFENCE_TRANSITION_DWELL or Geofence.GEOFENCE_TRANSITION_EXIT)
                    .setLoiteringDelay(DWELL_MS)
                    .build()
            }
            await(geofencing.addGeofences(request(places, GeofencingRequest.INITIAL_TRIGGER_DWELL or exitToo), pendingIntent))
            val perimeter = fence(PERIMETER, lat, lng, watch.perimeterM.toFloat())
                .setTransitionTypes(Geofence.GEOFENCE_TRANSITION_EXIT)
                .build()
            await(geofencing.addGeofences(request(listOf(perimeter), GeofencingRequest.INITIAL_TRIGGER_EXIT), pendingIntent))
            store.watching = watch.places.size
        } catch (e: WatchError) {
            throw e
        } catch (e: Exception) {
            val api = (e.cause ?: e) as? ApiException
            if (api?.statusCode == GeofenceStatusCodes.GEOFENCE_NOT_AVAILABLE) {
                // With location itself on, Google's Location Accuracy setting is off.
                val code = if (locationOn()) "location_accuracy" else "location_off"
                throw WatchError(code, "Geofencing is not available.")
            }
            throw WatchError("watch_failed", e.message ?: "Could not watch places.")
        }
    }

    fun remove() {
        store.watching = 0
        try {
            await(geofencing.removeGeofences(pendingIntent))
        } catch (_: Exception) {
            // No Play services means there is nothing to remove. Stray events are ignored by id.
        }
    }

    private fun <T> await(task: com.google.android.gms.tasks.Task<T>) {
        Tasks.await(task, 5, TimeUnit.SECONDS)
    }

    private fun fence(id: String, lat: Double, lng: Double, radius: Float) = Geofence.Builder()
        .setRequestId(id)
        .setCircularRegion(lat, lng, radius)
        .setExpirationDuration(Geofence.NEVER_EXPIRE)

    private fun request(fences: List<Geofence>, initialTrigger: Int) = GeofencingRequest.Builder()
        .setInitialTrigger(initialTrigger)
        .addGeofences(fences)
        .build()

    companion object {
        const val PERIMETER = "perimeter"
        private const val DWELL_MS = 90_000
    }
}
