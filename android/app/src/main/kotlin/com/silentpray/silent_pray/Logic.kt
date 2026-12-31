package com.silentpray.silent_pray

import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

// No Android imports here, so it can be unit tested. The numbers match Android's own constants.
const val RINGER_SILENT = 0
const val RINGER_VIBRATE = 1
const val RINGER_NORMAL = 2
const val FILTER_ALL = 1
const val FILTER_PRIORITY = 2

data class Place(val id: String, val name: String, val lat: Double, val lng: Double, val radius: Float)

data class Watch(val places: List<Place>, val perimeterM: Double)

/** Great circle distance in metres. */
fun distanceM(lat1: Double, lng1: Double, lat2: Double, lng2: Double): Double {
    val dLat = Math.toRadians(lat2 - lat1)
    val dLng = Math.toRadians(lng2 - lng1)
    val a = sin(dLat / 2) * sin(dLat / 2) +
        cos(Math.toRadians(lat1)) * cos(Math.toRadians(lat2)) * sin(dLng / 2) * sin(dLng / 2)
    return 2 * 6_371_000 * asin(min(1.0, sqrt(a)))
}

/** The nearest places, and how far the phone may move before the list must be rebuilt. */
fun chooseWatch(all: List<Place>, lat: Double, lng: Double, max: Int = 99): Watch {
    val sorted = all.map { it to distanceM(lat, lng, it.lat, it.lng) }.sortedBy { it.second }
    val perimeter = sorted.getOrNull(max)?.let { (it.second - 200).coerceIn(500.0, 50_000.0) } ?: 50_000.0
    return Watch(sorted.take(max).map { it.first }, perimeter)
}

enum class Action { NONE, QUIET, RESTORE }

/**
 * The places the phone is inside. [quieted]: the app changed the sound and owes a restore.
 * [dismissed]: the user turned the sound back on, so leave it alone until every place is left.
 */
data class Visit(val inside: Set<String> = emptySet(), val quieted: Boolean = false, val dismissed: Boolean = false) {
    /** The caller sets [quieted] once the sound has really changed. */
    fun arrive(ids: Set<String>): Pair<Visit, Action> {
        val action = if (inside.isEmpty() && ids.isNotEmpty() && !dismissed) Action.QUIET else Action.NONE
        return copy(inside = inside + ids) to action
    }

    fun leave(ids: Set<String>): Pair<Visit, Action> = keepOnly(inside - ids)

    fun keepOnly(ids: Set<String>): Pair<Visit, Action> {
        val left = inside intersect ids
        if (left.isNotEmpty()) return copy(inside = left) to Action.NONE
        return Visit() to if (quieted) Action.RESTORE else Action.NONE
    }

    fun turnSoundBackOn(): Pair<Visit, Action> =
        copy(quieted = false, dismissed = inside.isNotEmpty()) to if (quieted) Action.RESTORE else Action.NONE
}

data class SoundState(val ringer: Int, val filter: Int)

/** The sound [mode] asks for, or null when the phone is already as quiet. */
fun soundToApply(mode: String, now: SoundState): SoundState? {
    // Any Do Not Disturb (a filter above "all") is the user's own choice.
    if (now.filter > FILTER_ALL || now.ringer == RINGER_SILENT) return null
    return when (mode) {
        "dnd" -> now.copy(filter = FILTER_PRIORITY)
        "silent" -> now.copy(ringer = RINGER_SILENT)
        else -> if (now.ringer == RINGER_NORMAL) now.copy(ringer = RINGER_VIBRATE) else null
    }
}

/**
 * The sound to put back, or null when it was changed by hand. [applied] is what the phone reported
 * after the change, which may include Do Not Disturb switched on by silent.
 */
fun soundToRestore(
    mode: String,
    before: SoundState,
    now: SoundState,
    applied: SoundState? = soundToApply(mode, before),
): SoundState? {
    if (applied == null) return null
    // Do Not Disturb mode never sets the ringer, and some phones report it differently while on.
    if (mode == "dnd") return if (now.filter == applied.filter) now.copy(filter = before.filter) else null
    return if (now == applied) before else null
}
