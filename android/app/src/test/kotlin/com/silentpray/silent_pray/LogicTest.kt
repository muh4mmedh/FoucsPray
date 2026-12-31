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

    // i * 0.001 degrees of latitude is about i * 111 m.
    private fun line(count: Int, step: Double = 0.001) =
        (1..count).map { Place("n$it", "", it * step, 0.0, 100f) }

    @Test fun distanceIsInMetres() {
        assertEquals(111_195.0, distanceM(0.0, 0.0, 1.0, 0.0), 100.0)
    }

    @Test fun watchesTheNearest99() {
        val watch = chooseWatch(line(500).reversed(), 0.0, 0.0)
        assertEquals((1..99).map { "n$it" }, watch.places.map { it.id })
        assertEquals(distanceM(0.0, 0.0, 0.1, 0.0) - 200, watch.perimeterM, 0.001)
    }

    @Test fun perimeterStaysWithinItsLimits() {
        assertEquals(50_000.0, chooseWatch(line(99), 0.0, 0.0).perimeterM, 0.0)
        assertEquals(500.0, chooseWatch(line(100, 0.000001), 0.0, 0.0).perimeterM, 0.0)
        assertEquals(50_000.0, chooseWatch(line(100, 0.1), 0.0, 0.0).perimeterM, 0.0)
    }
}
