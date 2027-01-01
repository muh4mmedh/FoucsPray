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
}
