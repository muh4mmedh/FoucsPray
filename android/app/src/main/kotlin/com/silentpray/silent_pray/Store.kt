package com.silentpray.silent_pray

import android.content.Context
import android.content.SharedPreferences
import org.json.JSONArray
import org.json.JSONObject

/** Saved state. Read and change it only inside synchronized(Store.lock). */
class Store(context: Context) {
    companion object {
        val lock = Any()

        // One process holds the activity, service and receiver, so one copy serves all three.
        private val saved = Memo<List<Place>>()
    }

    private val prefs = context.getSharedPreferences("silent_pray_native", Context.MODE_PRIVATE)

    // commit(), not apply(): Android may kill the process as soon as a receiver finishes.
    private fun save(change: SharedPreferences.Editor.() -> Unit) {
        prefs.edit().apply(change).commit()
    }

    var places: List<Place>
        get() = synchronized(lock) { saved.get(::readPlaces) }
        set(value) = synchronized(lock) { saved.set(value, ::readPlaces, ::writePlaces) }

    private fun readPlaces(): List<Place> {
        val array = JSONArray(prefs.getString("places", "[]"))
        return List(array.length()) {
            val p = array.getJSONObject(it)
            Place(
                p.getString("id"),
                p.getString("name"),
                p.getDouble("lat"),
                p.getDouble("lng"),
                p.getDouble("radius").toFloat(),
                p.optBoolean("remind"),
            )
        }
    }

    private fun writePlaces(value: List<Place>) {
        val array = JSONArray()
        for (p in value) {
            array.put(
                JSONObject().put("id", p.id).put("name", p.name).put("lat", p.lat).put("lng", p.lng)
                    .put("radius", p.radius.toDouble()).put("remind", p.remind),
            )
        }
        save { putString("places", array.toString()) }
    }

    /** The mode the user chose. */
    var mode: String
        get() = prefs.getString("mode", "vibrate")!!
        set(value) = save { putString("mode", value) }

    var visit: Visit
        get() = Visit(
            prefs.getStringSet("inside", emptySet())!!.toSet(),
            prefs.getBoolean("quieted", false),
            prefs.getBoolean("dismissed", false),
        )
        set(value) = save {
            putStringSet("inside", value.inside)
            putBoolean("quieted", value.quieted)
            putBoolean("dismissed", value.dismissed)
        }

    var presence: Presence
        get() = Presence(visit, strings("reminding"), strings("chosen"), prefs.getString("reminded", null))
        set(value) {
            visit = value.visit
            save {
                putStringSet("reminding", value.reminding)
                putStringSet("chosen", value.chosen)
                putString("reminded", value.reminded)
            }
        }

    /** Reminder places the person answered "Not here" to. */
    var notHere: Set<String>
        get() = strings("notHere")
        set(value) = save { putStringSet("notHere", value) }

    private fun strings(key: String) = prefs.getStringSet(key, emptySet())!!.toSet()

    /** The mode really used: vibrate when Do Not Disturb access is missing. */
    val appliedMode: String get() = prefs.getString("appliedMode", "vibrate")!!

    /** The sound before the app changed it, and as the phone reported it afterwards. */
    val before: SoundState get() = sound("before")
    val applied: SoundState get() = sound("applied")

    fun saveChange(mode: String, before: SoundState, applied: SoundState) = save {
        putString("appliedMode", mode)
        putInt("beforeRinger", before.ringer)
        putInt("beforeFilter", before.filter)
        putInt("appliedRinger", applied.ringer)
        putInt("appliedFilter", applied.filter)
    }

    private fun sound(key: String) =
        SoundState(prefs.getInt(key + "Ringer", RINGER_NORMAL), prefs.getInt(key + "Filter", FILTER_ALL))

    /** Where the phone was last seen. */
    var centre: Pair<Double, Double>?
        get() {
            val lat = prefs.getString("lat", null) ?: return null
            return lat.toDouble() to prefs.getString("lng", null)!!.toDouble()
        }
        set(value) = save {
            putString("lat", value?.first?.toString())
            putString("lng", value?.second?.toString())
        }
}
