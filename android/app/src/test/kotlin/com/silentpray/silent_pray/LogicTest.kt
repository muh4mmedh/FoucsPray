package com.silentpray.silent_pray

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class LogicTest {
    private val normal = SoundState(RINGER_NORMAL, FILTER_ALL)
    private val vibrate = SoundState(RINGER_VIBRATE, FILTER_ALL)
    private val silent = SoundState(RINGER_SILENT, FILTER_ALL)
    private val dnd = SoundState(RINGER_NORMAL, FILTER_PRIORITY)

    // Arrives at "a" and records that the app changed the sound.
    private fun quietedAtA() = Visit().arrive(setOf("a")).first.copy(quieted = true)

    @Test fun alreadyQuieterChangesNothing() {
        assertNull(soundToApply("vibrate", vibrate))
        assertNull(soundToApply("vibrate", silent))
        assertNull(soundToApply("silent", silent))
        assertNull(soundToApply("dnd", silent))
        for (mode in listOf("vibrate", "silent", "dnd")) assertNull(soundToApply(mode, dnd))
        // Nothing was changed, so leaving restores nothing.
        val visit = Visit().arrive(setOf("a")).first
        assertEquals(Action.NONE, visit.leave(setOf("a")).second)
    }

    @Test fun appliesEachMode() {
        assertEquals(vibrate, soundToApply("vibrate", normal))
        assertEquals(silent, soundToApply("silent", vibrate))
        assertEquals(dnd, soundToApply("dnd", normal))
    }

    @Test fun handChangeIsLeftAlone() {
        assertEquals(normal, soundToRestore("vibrate", normal, vibrate))
        assertNull(soundToRestore("vibrate", normal, normal))
        assertNull(soundToRestore("vibrate", normal, silent))
        assertNull(soundToRestore("vibrate", normal, SoundState(RINGER_VIBRATE, FILTER_PRIORITY)))
        assertNull(soundToRestore("dnd", normal, normal))
        assertEquals(normal, soundToRestore("dnd", normal, dnd))
    }

    @Test fun silentThatAlsoTurnedDndOnIsUndone() {
        val readBack = SoundState(RINGER_SILENT, FILTER_PRIORITY)
        assertEquals(normal, soundToRestore("silent", normal, readBack, readBack))
    }

    @Test fun turnSoundBackOnStaysUntilEveryPlaceIsLeft() {
        val (dismissed, action) = quietedAtA().arrive(setOf("b")).first.turnSoundBackOn()
        assertEquals(Action.RESTORE, action)
        assertTrue(dismissed.dismissed)
        val (again, second) = dismissed.arrive(setOf("c"))
        assertEquals(Action.NONE, second)
        val oneLeft = again.leave(setOf("a", "b")).first
        assertTrue(oneLeft.dismissed)
        val (gone, leaving) = oneLeft.leave(setOf("c"))
        assertEquals(Action.NONE, leaving)
        assertFalse(gone.dismissed)
        assertEquals(Action.QUIET, gone.arrive(setOf("a")).second)
    }

    @Test fun overlappingPlacesStayQuietUntilTheLastIsLeft() {
        val both = quietedAtA().arrive(setOf("b")).first
        val (one, first) = both.leave(setOf("a"))
        assertEquals(Action.NONE, first)
        assertTrue(one.quieted)
        assertEquals(Action.RESTORE, one.leave(setOf("b")).second)
    }

    @Test fun droppingThePlaceRestores() {
        val (visit, action) = quietedAtA().keepOnly(setOf("z"))
        assertEquals(Action.RESTORE, action)
        assertEquals(Visit(), visit)
        assertEquals(Action.NONE, quietedAtA().keepOnly(setOf("a", "z")).second)
    }

    @Test fun arrivingTwiceQuietsOnce() {
        val (visit, first) = Visit().arrive(setOf("a"))
        assertEquals(Action.QUIET, first)
        assertEquals(Action.NONE, visit.arrive(setOf("a")).second)
        assertEquals(Action.NONE, Visit().arrive(emptySet()).second)
        assertEquals(Action.NONE, Visit().leave(setOf("a")).second)
    }

    // 0.001 degrees of latitude is about 111 m.
    private val a = Place("a", "A", 0.0, 0.0, 100f)
    private val b = Place("b", "B", 0.01, 0.0, 100f)
    private val places = listOf(a, b)
    private fun fix(lat: Double, timeMs: Long = 0, accuracy: Float = 10f) = Fix(lat, 0.0, accuracy, timeMs)

    @Test fun distanceIsInMetres() {
        assertEquals(111_195.0, distanceM(0.0, 0.0, 1.0, 0.0), 100.0)
    }

    @Test fun nearestEdgeIsDistanceLessRadius() {
        assertEquals(-100.0, nearestEdgeM(places, 0.0, 0.0), 0.1)
        assertEquals(distanceM(0.007, 0.0, 0.01, 0.0) - 100, nearestEdgeM(places, 0.007, 0.0), 0.1)
    }

    @Test fun checksMoreOftenWhenNearAndMoving() {
        assertEquals(20_000L, nextCheck(500.0, 30.0))
        assertEquals(20_000L, nextCheck(-50.0, 200.0))
        assertEquals(60_000L, nextCheck(500.0, 29.0))
        assertEquals(60_000L, nextCheck(501.0, 200.0))
        assertEquals(60_000L, nextCheck(3_000.0, 0.0))
    }

    @Test fun checksLessOftenFarAway() {
        assertEquals(120_040L, nextCheck(3_001.0, 0.0))
        assertEquals(200_000L, nextCheck(5_000.0, 0.0))
        assertEquals(300_000L, nextCheck(50_000.0, 500.0))
    }

    @Test fun arrivesAfterAMinuteInside() {
        val first = step(places, emptySet(), emptyMap(), fix(0.0, 1_000))
        assertEquals(mapOf("a" to 1_000L), first.clocks)
        assertEquals(emptySet<String>(), first.arrived)
        val early = step(places, emptySet(), first.clocks, fix(0.0, 60_999))
        assertEquals(emptySet<String>(), early.arrived)
        assertEquals(first.clocks, early.clocks)
        val later = step(places, emptySet(), early.clocks, fix(0.0, 61_000))
        assertEquals(setOf("a"), later.arrived)
        assertEquals(emptyMap<String, Long>(), later.clocks)
    }

    @Test fun drivingPastClearsTheClock() {
        val inside = step(places, emptySet(), emptyMap(), fix(0.0, 0))
        val past = step(places, emptySet(), inside.clocks, fix(0.002, 20_000))
        assertEquals(emptyMap<String, Long>(), past.clocks)
        assertEquals(emptySet<String>(), step(places, emptySet(), past.clocks, fix(0.0, 90_000)).arrived)
    }

    @Test fun vagueFixesDecideNothing() {
        assertEquals(emptyMap<String, Long>(), step(places, emptySet(), emptyMap(), fix(0.0, 0, 101f)).clocks)
        val running = mapOf("a" to 0L)
        assertEquals(running, step(places, emptySet(), running, fix(0.002, 90_000, 101f)).clocks)
        assertEquals(emptySet<String>(), step(places, emptySet(), running, fix(0.0, 90_000, 101f)).arrived)
        assertEquals(emptySet<String>(), step(places, setOf("a"), emptyMap(), fix(0.005, 0, 101f)).left)
    }

    @Test fun leavesOnlyWellOutside() {
        // 0.0012 degrees is 133 m, inside the 50 m margin; 0.0015 is 167 m.
        assertEquals(emptySet<String>(), step(places, setOf("a"), emptyMap(), fix(0.0012)).left)
        assertEquals(setOf("a"), step(places, setOf("a"), emptyMap(), fix(0.0015)).left)
    }

    @Test fun noWaitWhenTheAppIsOpen() {
        assertEquals(setOf("a"), step(places, emptySet(), emptyMap(), fix(0.0), dwellMs = 0).arrived)
    }

    @Test fun forgetsClocksOfDroppedPlaces() {
        assertEquals(emptyMap<String, Long>(), step(places, emptySet(), mapOf("z" to 0L), fix(0.005)).clocks)
    }

    @Test fun oldFixesAreNotUsed() {
        assertTrue(isFresh(fix(0.0, 1_000), 121_000))
        assertFalse(isFresh(fix(0.0, 1_000), 121_001))
    }

    // A temple about 1.1 km north of "a", and one whose circle holds "a".
    private val temple = Place("t", "T", 0.02, 0.0, 100f, remind = true)
    private val around = Place("r", "R", 0.0, 0.0, 300f, remind = true)

    private fun look(
        list: List<Place>,
        presence: Presence,
        lat: Double,
        notHere: Set<String> = emptySet(),
        audible: Boolean = true,
        clocks: Map<String, Long> = emptyMap(),
        timeMs: Long = 0,
        dwellMs: Long = 0,
    ) = observe(list, presence, clocks, notHere, audible, fix(lat, timeMs), dwellMs)

    @Test fun reminderPlaceRemindsButDoesNotQuiet() {
        val there = look(listOf(a, temple), Presence(), 0.02)
        assertEquals(Action.NONE, there.action)
        assertEquals(temple, there.post)
        assertEquals(setOf("t"), there.presence.reminding)
        assertEquals(Visit(), there.presence.visit)
        assertEquals("t", there.presence.reminded)
    }

    @Test fun oneReminderPerVisit() {
        val other = Place("u", "U", 0.02, 0.0, 200f, remind = true)
        val list = listOf(temple, other)
        val first = look(list, Presence(), 0.02)
        assertNull(look(list, first.presence, 0.02).post)
        assertEquals("t", look(list, first.presence, 0.02).presence.reminded)
        val gone = look(list, first.presence, 0.03)
        assertEquals(Presence(), gone.presence)
        assertEquals(temple, look(list, gone.presence, 0.02).post)
    }

    @Test fun noReminderWhenAlreadyQuiet() {
        assertTrue(audible(normal))
        assertFalse(audible(vibrate))
        assertFalse(audible(silent))
        assertFalse(audible(dnd))
        val there = look(listOf(temple), Presence(), 0.02, audible = false)
        assertNull(there.post)
        assertNull(there.presence.reminded)
    }

    @Test fun noReminderAfterNotHere() {
        assertNull(look(listOf(temple), Presence(), 0.02, notHere = setOf("t")).post)
    }

    @Test fun mosqueAfterReminderStillGoesQuiet() {
        val list = listOf(a, around)
        val temple = look(list, Presence(), 0.002)
        assertEquals(around, temple.post)
        val mosque = look(list, temple.presence, 0.0)
        assertEquals(Action.QUIET, mosque.action)
        assertNull(mosque.post)
        assertNull(mosque.presence.reminded)
        assertEquals(setOf("a"), mosque.presence.visit.inside)
    }

    @Test fun noReminderAtAQuietPlace() {
        val there = look(listOf(a, around), Presence(), 0.0)
        assertEquals(Action.QUIET, there.action)
        assertNull(there.post)
        // Leaving the mosque restores, though the temple's circle is still around the phone.
        val quieted = there.presence.copy(visit = there.presence.visit.copy(quieted = true))
        val left = look(listOf(a, around), quieted, 0.002)
        assertEquals(Action.RESTORE, left.action)
        assertEquals(setOf("r"), left.presence.reminding)
    }

    @Test fun goQuietLastsUntilThePlaceIsLeft() {
        val there = look(listOf(temple), Presence(), 0.02)
        val (chosen, action) = there.presence.goQuiet()
        assertEquals(Action.QUIET, action)
        assertEquals(setOf("t"), chosen.visit.inside)
        assertEquals(emptySet<String>(), chosen.reminding)
        assertNull(chosen.reminded)
        val quieted = chosen.copy(visit = chosen.visit.copy(quieted = true))
        // The app sending the list again does not end the visit.
        assertEquals(quieted to Action.NONE, quieted.keepOnly(listOf(temple)))
        val stay = look(listOf(temple), quieted, 0.02)
        assertNull(stay.post)
        assertEquals(quieted, stay.presence)
        val gone = look(listOf(temple), quieted, 0.03)
        assertEquals(Action.RESTORE, gone.action)
        assertEquals(Presence(), gone.presence)
        assertEquals(Action.RESTORE, quieted.keepOnly(emptyList()).second)
    }

    @Test fun switchingAReligionOffWhileInsideRestores() {
        val quiet = Presence(Visit(setOf("t"), quieted = true))
        val (next, action) = quiet.keepOnly(listOf(temple))
        assertEquals(Action.RESTORE, action)
        assertEquals(Visit(), next.visit)
    }

    @Test fun twoFixesAMinuteApartArriveAtAReminderPlace() {
        val first = look(listOf(temple), Presence(), 0.02, timeMs = 1_000, dwellMs = DWELL_MS)
        assertNull(first.post)
        val second = look(listOf(temple), first.presence, 0.02, clocks = first.clocks, timeMs = 61_000, dwellMs = DWELL_MS)
        assertEquals(temple, second.post)
    }

    @Test fun drivingPastAReminderPlaceSendsNothing() {
        val first = look(listOf(temple), Presence(), 0.02, dwellMs = DWELL_MS)
        val past = look(listOf(temple), first.presence, 0.023, clocks = first.clocks, timeMs = 60_000, dwellMs = DWELL_MS)
        assertNull(past.post)
        assertEquals(emptyMap<String, Long>(), past.clocks)
    }

    @Test fun reminderPlacesNeverAskForMoreThanAFixAMinute() {
        assertEquals(60_000L, plan(listOf(temple), 0.02, 0.0, 100.0, emptySet()))
        assertEquals(60_000L, plan(listOf(temple), 0.02, 0.0, 100.0, setOf("t")))
        assertEquals(300_000L, plan(listOf(temple), 1.0, 0.0, 100.0, emptySet()))
        // A quiet place far away does not slow the reminders down.
        val far = Place("f", "F", 1.0, 0.0, 100f)
        assertEquals(60_000L, plan(listOf(far, temple), 0.02, 0.0, 100.0, emptySet()))
        // Lying still, the reminders ask less often.
        assertEquals(180_000L, plan(listOf(far, temple), 0.02, 0.0, 0.0, emptySet()))
        // Near a quiet place, its own quick checks win.
        assertEquals(20_000L, plan(listOf(a, temple), 0.0, 0.0, 100.0, emptySet()))
        assertEquals(20_000L, plan(listOf(far, temple), 0.02, 0.0, 0.0, setOf("f")))
        assertEquals(20_000L, plan(listOf(a), 0.0, 0.0, 100.0, emptySet()))
    }

    @Test fun memoReadsOnceAndWritesOnlyChanges() {
        var reads = 0
        val writes = mutableListOf<String>()
        val memo = Memo<String>()
        val read = { reads++; "saved" }
        assertEquals("saved", memo.get(read))
        assertEquals("saved", memo.get(read))
        memo.set("saved", read) { writes += it }
        memo.set("new", read) { writes += it }
        assertEquals("new", memo.get(read))
        assertEquals(1, reads)
        assertEquals(listOf("new"), writes)
    }
}
