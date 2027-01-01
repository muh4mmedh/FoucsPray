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

/** [remind]: another religion's place, which only sends a reminder. */
data class Place(
    val id: String,
    val name: String,
    val lat: Double,
    val lng: Double,
    val radius: Float,
    val remind: Boolean = false,
)

data class Fix(val lat: Double, val lng: Double, val accuracyM: Float, val timeMs: Long)

/** [clocks]: since when the phone has been seen inside each place not yet arrived at. */
data class Step(val clocks: Map<String, Long>, val arrived: Set<String>, val left: Set<String>)

const val DWELL_MS = 60_000L
/** How often to look while moving near a place, and while waiting out [DWELL_MS]. */
const val OFTEN_MS = 20_000L
private const val GOOD_ACCURACY_M = 100
private const val LEAVE_MARGIN_M = 50
private const val MAX_AGE_MS = 120_000

/** Great circle distance in metres. */
fun distanceM(lat1: Double, lng1: Double, lat2: Double, lng2: Double): Double {
    val dLat = Math.toRadians(lat2 - lat1)
    val dLng = Math.toRadians(lng2 - lng1)
    val a = sin(dLat / 2) * sin(dLat / 2) +
        cos(Math.toRadians(lat1)) * cos(Math.toRadians(lat2)) * sin(dLng / 2) * sin(dLng / 2)
    return 2 * 6_371_000 * asin(min(1.0, sqrt(a)))
}

/** How far the phone is from the edge of the nearest place; negative when inside one. */
fun nearestEdgeM(places: List<Place>, lat: Double, lng: Double): Double =
    places.minOfOrNull { distanceM(lat, lng, it.lat, it.lng) - it.radius } ?: Double.POSITIVE_INFINITY

/** Milliseconds until the next position is wanted. [movedM]: the distance since the fix before. */
fun nextCheck(edgeM: Double, movedM: Double): Long = when {
    edgeM <= 500 && movedM >= 30 -> OFTEN_MS
    edgeM <= 3_000 -> 60_000
    // No sooner than the place could be reached at 25 m/s.
    else -> (edgeM / 25 * 1000).coerceIn(60_000.0, 300_000.0).toLong()
}

fun isFresh(fix: Fix, nowMs: Long) = nowMs - fix.timeMs <= MAX_AGE_MS

/**
 * What one fix means. A place is arrived at when the phone is still inside [dwellMs] after it was
 * first seen there, and left when the phone is well outside. A vague fix decides nothing.
 */
fun step(
    places: List<Place>,
    inside: Set<String>,
    clocks: Map<String, Long>,
    fix: Fix,
    dwellMs: Long = DWELL_MS,
): Step {
    if (fix.accuracyM > GOOD_ACCURACY_M) return Step(clocks, emptySet(), emptySet())
    val running = mutableMapOf<String, Long>()
    val arrived = mutableSetOf<String>()
    val left = mutableSetOf<String>()
    for (place in places) {
        val distance = distanceM(fix.lat, fix.lng, place.lat, place.lng)
        if (place.id in inside) {
            if (distance > place.radius + LEAVE_MARGIN_M) left += place.id
        } else if (distance <= place.radius) {
            val since = clocks[place.id] ?: fix.timeMs
            if (fix.timeMs - since >= dwellMs) arrived += place.id else running[place.id] = since
        }
    }
    return Step(running, arrived, left)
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

/** The phone rings aloud: not silenced, not on vibrate, no Do Not Disturb. */
fun audible(now: SoundState) = now.ringer == RINGER_NORMAL && now.filter <= FILTER_ALL

/**
 * Where the phone is. Reminder places are kept in [reminding], apart from the visit, until the
 * person chooses to go quiet there; [chosen] remembers those. [reminded] is the place the reminder
 * on screen names.
 */
data class Presence(
    val visit: Visit = Visit(),
    val reminding: Set<String> = emptySet(),
    val chosen: Set<String> = emptySet(),
    val reminded: String? = null,
) {
    /** The person asked to go quiet at the reminder places they are in. */
    fun goQuiet(): Pair<Presence, Action> {
        if (reminding.isEmpty()) return copy(reminded = null) to Action.NONE
        val action = if (visit.quieted) Action.NONE else Action.QUIET
        val next = visit.copy(inside = visit.inside + reminding, dismissed = false)
        return Presence(next, emptySet(), chosen + reminding) to action
    }

    /** The list of places changed. A place that is no longer quiet by itself is left. */
    fun keepOnly(places: List<Place>): Pair<Presence, Action> {
        val (quiet, remind) = places.partition { !it.remind }
        val all = places.map { it.id }.toSet()
        val (next, action) = visit.keepOnly(quiet.map { it.id }.toSet() + (chosen intersect all))
        val still = reminding intersect remind.map { it.id }.toSet()
        return Presence(next, still, chosen intersect next.inside, reminded?.takeIf { it in still }) to action
    }
}

/** What one fix changes. [post]: the place to send a reminder for. */
data class Update(val presence: Presence, val action: Action, val post: Place?, val clocks: Map<String, Long>)

fun observe(
    places: List<Place>,
    presence: Presence,
    clocks: Map<String, Long>,
    notHere: Set<String>,
    audible: Boolean,
    fix: Fix,
    dwellMs: Long = DWELL_MS,
): Update {
    val next = step(places, presence.visit.inside + presence.reminding, clocks, fix, dwellMs)
    val arrived = places.filter { it.id in next.arrived }
    var (visit, action) = presence.visit.arrive(arrived.filter { !it.remind }.map { it.id }.toSet())
    if (next.left.isNotEmpty()) {
        val (after, leaving) = visit.leave(next.left)
        visit = after
        if (action == Action.NONE) action = leaving
    }
    val remind = arrived.filter { it.remind }
    val reminding = presence.reminding - next.left + remind.map { it.id }
    // One reminder per visit, and none while at a quiet place.
    val first = (presence.reminding - notHere).isEmpty() && visit.inside.isEmpty()
    val post = if (first && audible) remind.firstOrNull { it.id !in notHere } else null
    val reminded = post?.id ?: presence.reminded?.takeIf { it in reminding && visit.inside.isEmpty() }
    val result = Presence(visit, reminding, presence.chosen intersect visit.inside, reminded)
    return Update(result, action, post, next.clocks)
}

/** [precise]: GPS, else a balanced fix that costs little battery. */
data class Check(val ms: Long, val precise: Boolean)

private const val REMIND_MS = 60_000L

/**
 * When and how to look next. The fast, precise checks are for quiet places; reminder places are
 * thousands, so they never ask for more than one balanced fix a minute.
 */
fun plan(places: List<Place>, lat: Double, lng: Double, movedM: Double, running: Set<String>): Check {
    val (quiet, remind) = places.partition { !it.remind }
    val quietMs = if (quiet.any { it.id in running }) OFTEN_MS else nextCheck(nearestEdgeM(quiet, lat, lng), movedM)
    if (remind.isEmpty()) return Check(quietMs, true)
    val remindMs = if (remind.any { it.id in running }) {
        REMIND_MS
    } else {
        maxOf(REMIND_MS, nextCheck(nearestEdgeM(remind, lat, lng), movedM))
    }
    return if (quiet.isNotEmpty() && quietMs <= remindMs) Check(quietMs, true) else Check(remindMs, false)
}

/** Keeps a saved value in memory, so it is read once and written only when it changes. */
class Memo<T : Any> {
    private var value: T? = null

    fun get(read: () -> T): T = value ?: read().also { value = it }

    fun set(next: T, read: () -> T, write: (T) -> Unit) {
        if (next == get(read)) return
        write(next)
        value = next
    }
}
