package ru.radiomedved.app.ui

import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.LocalDate
import ru.radiomedved.app.ui.theme.isNewYearEvent

class UiFormattingTest {
    @Test
    fun pluralRuFollowsRussianGrammar() {
        assertEquals("1 трек", pluralRu(1, "трек", "трека", "треков"))
        assertEquals("2 трека", pluralRu(2, "трек", "трека", "треков"))
        assertEquals("5 треков", pluralRu(5, "трек", "трека", "треков"))
        assertEquals("11 треков", pluralRu(11, "трек", "трека", "треков"))
        assertEquals("21 трек", pluralRu(21, "трек", "трека", "треков"))
        assertEquals("24 трека", pluralRu(24, "трек", "трека", "треков"))
    }

    @Test
    fun durationUsesMinutesAndSeconds() {
        assertEquals("0:00", formatDurationMs(0))
        assertEquals("1:05", formatDurationMs(65_000))
        assertEquals("0:00", formatDurationMs(-5_000))
    }

    @Test
    fun cooldownUsesMinutesOnlyWhenNeeded() {
        assertEquals("Повторно через 5 сек.", formatCooldown(5))
        assertEquals("Повторно через 1:05", formatCooldown(65))
    }

    @Test
    fun loadingCatAppearsOnEveryTenthLoading() {
        LoadingEasterEgg.resetForTest()
        val flags = (1..20).map { LoadingEasterEgg.shouldShowCat() }
        assertEquals((1..20).map { it == 10 || it == 20 }, flags)
    }

    @Test
    fun newYearLogoWindowIsDecember25ToJanuary8() {
        assertEquals(false, isNewYearEvent(LocalDate.of(2026, 12, 24)))
        assertEquals(true, isNewYearEvent(LocalDate.of(2026, 12, 25)))
        assertEquals(true, isNewYearEvent(LocalDate.of(2026, 12, 31)))
        assertEquals(true, isNewYearEvent(LocalDate.of(2027, 1, 1)))
        assertEquals(true, isNewYearEvent(LocalDate.of(2027, 1, 8)))
        assertEquals(false, isNewYearEvent(LocalDate.of(2027, 1, 9)))
    }

    @Test
    fun largeCountsAreCompact() {
        assertEquals("999", formatCount(999))
        assertEquals("1.5K", formatCount(1_500))
        assertEquals("2.0M", formatCount(2_000_000))
    }

    @Test
    fun adaptiveBreakpointsCoverPhonesTabletsAndTv() {
        assertEquals(RmDeviceMode.PHONE, rmDeviceModeFor(390, 844, 390, isTelevision = false))
        assertEquals(RmDeviceMode.TABLET, rmDeviceModeFor(800, 1280, 800, isTelevision = false))
        assertEquals(RmDeviceMode.TABLET, rmDeviceModeFor(1280, 800, 800, isTelevision = false))
        assertEquals(RmDeviceMode.TV, rmDeviceModeFor(960, 540, 540, isTelevision = true))
    }

    @Test
    fun equalizerKeyboardStepClampsToRange() {
        assertEquals(0.5f, adjustEqualizerValue(0f, 0.5f, -12f, 12f))
        assertEquals(12f, adjustEqualizerValue(11.8f, 0.5f, -12f, 12f))
        assertEquals(-12f, adjustEqualizerValue(-11.8f, -0.5f, -12f, 12f))
    }
}
