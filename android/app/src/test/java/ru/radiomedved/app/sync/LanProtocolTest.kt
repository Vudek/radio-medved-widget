package ru.radiomedved.app.sync

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class LanProtocolTest {
    private fun sampleState(): LanStatePacket = LanStatePacket(
        v = 1,
        type = "state",
        deviceId = "0f5d5f9e-4f3e-4d2a-9c7f-1c2d3e4f5a6b",
        deviceName = "Android · Pixel 6",
        platform = "android",
        rev = 12L,
        sentAt = 1_730_000_000_000L,
        volume = 0.8f,
        muted = true,
        playback = LanPlayback(station = "medved", quality = "320", playing = true),
        equalizer = LanEqualizer(
            enabled = true,
            gains = listOf(7f, 6f, 4.5f, 2f, 0f, 0f, 0f, 0f, 0f, 0f),
            preampDb = -2f,
            preset = "Bass Boost",
        ),
        nowPlaying = LanNowPlaying(title = "Love Out Loud", artist = "DASH BERLIN"),
    )

    @Test
    fun stateSerializationRoundTripsAllFields() {
        val original = sampleState()
        val json = LanProtocol.encodeState(original)
        assertFalse("Packet must be compact single-line JSON", json.contains('\n'))
        assertTrue(json.contains("\"v\":1"))
        assertTrue(json.contains("\"type\":\"state\""))

        val decoded = LanProtocol.decode(json)
        assertTrue(decoded is LanMessage.State)
        val packet = (decoded as LanMessage.State).packet
        assertEquals(original.deviceId, packet.deviceId)
        assertEquals(original.deviceName, packet.deviceName)
        assertEquals(original.platform, packet.platform)
        assertEquals(original.rev, packet.rev)
        assertEquals(original.sentAt, packet.sentAt)
        assertEquals(0.8f, packet.volume, 0.0001f)
        assertEquals(true, packet.muted)
        assertEquals(LanPlayback("medved", "320", true), packet.playback)
        assertEquals(original.equalizer, packet.equalizer)
        assertEquals(original.nowPlaying, packet.nowPlaying)
    }

    @Test
    fun byeSerializationRoundTrips() {
        val json = LanProtocol.encodeBye("device-a")
        assertEquals("""{"v":1,"type":"bye","deviceId":"device-a"}""", json)
        val decoded = LanProtocol.decode(json)
        assertTrue(decoded is LanMessage.Bye)
        assertEquals("device-a", (decoded as LanMessage.Bye).packet.deviceId)
    }

    @Test
    fun malformedAndWrongVersionPacketsAreDropped() {
        assertNull(LanProtocol.decode(""))
        assertNull(LanProtocol.decode("not json"))
        assertNull(LanProtocol.decode("[]"))
        assertNull(LanProtocol.decode("""{"v":2,"type":"bye","deviceId":"x"}"""))
        assertNull(LanProtocol.decode("""{"v":"1","type":"bye","deviceId":"x"}"""))
        assertNull(LanProtocol.decode("""{"type":"bye","deviceId":"x"}"""))
        assertNull(LanProtocol.decode("""{"v":1,"type":"unknown","deviceId":"x"}"""))
        assertNull(LanProtocol.decode("""{"v":1,"type":"bye","deviceId":""}"""))
        assertNull(LanProtocol.decode("""{"v":1,"type":"state","deviceId":"x","rev":-1}"""))
        assertNull(LanProtocol.decode("""{"v":1,"type":"state","deviceId":"x"}"""))
        assertNull(LanProtocol.decode("""{"v":1,"type":"state","deviceId":"x","rev":1,"volume":"loud"}"""))
    }

    @Test
    fun unknownFieldsAreIgnored() {
        val json = """{"v":1,"type":"state","deviceId":"d","deviceName":"Peer","platform":"linux","rev":3,"sentAt":0,"volume":0.5,"muted":false,"playback":null,"equalizer":{"enabled":false,"gains":[0,0,0,0,0,0,0,0,0,0],"preampDb":0,"preset":"Flat"},"futureField":{"x":1}}"""
        val decoded = LanProtocol.decode(json)
        assertNotNull(decoded)
        val packet = (decoded as LanMessage.State).packet
        assertEquals("d", packet.deviceId)
        assertEquals(3L, packet.rev)
        assertEquals(false, packet.muted)
    }

    @Test
    fun normalizationClampsAndSanitizesValues() {
        val rawName = "  A\u0001B\u0007C " + "x".repeat(80)
        val json = """{"v":1,"type":"state","deviceId":" d ","deviceName":"$rawName","platform":"ANDROID","rev":3,"sentAt":0,"volume":9,"muted":true,"playback":{"station":"zoomer","quality":"128","playing":true},"equalizer":{"enabled":true,"gains":[20,-20,1,2,3,4,5,6,7,8,9,10],"preampDb":30,"preset":"Unknown"},"nowPlaying":{"title":" T ","artist":" A "}}"""
        val decoded = LanProtocol.decode(json)
        assertTrue(decoded is LanMessage.State)
        val packet = (decoded as LanMessage.State).packet
        assertEquals("d", packet.deviceId)
        assertEquals("android", packet.platform)
        assertTrue(packet.deviceName.length <= LAN_MAX_DEVICE_NAME)
        assertTrue(packet.deviceName.none { it.isISOControl() })
        assertTrue(packet.deviceName.startsWith("ABC"))
        assertEquals(1f, packet.volume, 0f)
        assertEquals(true, packet.muted)
        assertEquals("zoomer", packet.playback?.station)
        assertEquals("320", packet.playback?.quality)
        assertEquals(true, packet.playback?.playing)
        assertEquals(10, packet.equalizer.gains.size)
        assertEquals(12f, packet.equalizer.gains[0], 0f)
        assertEquals(-12f, packet.equalizer.gains[1], 0f)
        assertEquals(6f, packet.equalizer.preampDb, 0f)
        assertEquals("Custom", packet.equalizer.preset)
        assertEquals(LanNowPlaying("T", "A"), packet.nowPlaying)
    }

    @Test
    fun stationQualityAndPresetNormalization() {
        assertEquals("medved", LanProtocol.normalizeStation(" MEDVED "))
        assertEquals("zoomer", LanProtocol.normalizeStation("zoomer"))
        assertNull(LanProtocol.normalizeStation("other"))
        assertNull(LanProtocol.normalizeStation(null))

        assertEquals("128", LanProtocol.normalizeQuality("128", "medved"))
        assertEquals("320", LanProtocol.normalizeQuality("128", "zoomer"))
        assertEquals("320", LanProtocol.normalizeQuality("999", "medved"))
        assertEquals("320", LanProtocol.normalizeQuality(null, "medved"))

        assertEquals("Bass Boost", LanProtocol.normalizePreset("Bass Boost"))
        assertEquals("Lo-fi", LanProtocol.normalizePreset("lo-fi"))
        assertEquals("Custom", LanProtocol.normalizePreset("Unknown"))
        assertEquals("Custom", LanProtocol.normalizePreset(null))

        assertEquals(
            LanPlayback(station = null, quality = "320", playing = false),
            LanProtocol.normalizePlayback(LanPlayback(station = "mystery", quality = "128", playing = true)),
        )
        assertEquals(
            LanPlayback(station = "zoomer", quality = "320", playing = false),
            LanProtocol.normalizePlayback(LanPlayback(station = "zoomer", quality = "128", playing = false)),
        )
    }

    @Test
    fun equalizerGainsAreAlwaysTenAndClamped() {
        val short = LanProtocol.normalizeEqualizer(LanEqualizer(gains = listOf(1f, 2f), preampDb = -50f, preset = "Nope"))
        assertEquals(10, short.gains.size)
        assertEquals(1f, short.gains[0], 0f)
        assertEquals(2f, short.gains[1], 0f)
        assertEquals(0f, short.gains[2], 0f)
        assertEquals(-12f, short.preampDb, 0f)
        assertEquals("Custom", short.preset)

        val long = LanProtocol.normalizeEqualizer(
            LanEqualizer(
                gains = listOf(Float.NaN, 100f, -100f, 1f, 2f, 3f, 4f, 5f, 6f, 7f, 8f, 9f),
                preampDb = 99f,
                preset = "Rock",
            ),
        )
        assertEquals(10, long.gains.size)
        assertEquals(0f, long.gains[0], 0f)
        assertEquals(12f, long.gains[1], 0f)
        assertEquals(-12f, long.gains[2], 0f)
        assertEquals(7f, long.gains[9], 0f)
        assertEquals(6f, long.preampDb, 0f)
        assertEquals("Rock", long.preset)
    }

    @Test
    fun playbackNullAndMissingBothDecodeToNull() {
        val explicitNull = """{"v":1,"type":"state","deviceId":"a","deviceName":"Peer","platform":"android","rev":1,"sentAt":0,"volume":0.4,"muted":true,"playback":null,"equalizer":{"enabled":false,"gains":[0,0,0,0,0,0,0,0,0,0],"preampDb":0,"preset":"Flat"}}"""
        val missing = """{"v":1,"type":"state","deviceId":"a","deviceName":"Peer","platform":"android","rev":1,"sentAt":0,"volume":0.4,"muted":true,"equalizer":{"enabled":false,"gains":[0,0,0,0,0,0,0,0,0,0],"preampDb":0,"preset":"Flat"}}"""
        val p1 = (LanProtocol.decode(explicitNull) as LanMessage.State).packet
        val p2 = (LanProtocol.decode(missing) as LanMessage.State).packet
        assertNull(p1.playback)
        assertNull(p2.playback)
        assertEquals(0.4f, p1.volume, 0f)
        assertTrue(p1.muted)
        val encoded = LanProtocol.encodeState(p1)
        assertTrue("Optional playback null must be explicit on the wire", encoded.contains("\"playback\":null"))
    }

    @Test
    fun deviceNameSanitizationRemovesControlsAndLimitsLength() {
        val name = LanProtocol.sanitizeDeviceName("A\u0000B\u000aC" + "z".repeat(100))
        assertEquals(48, name.length)
        assertFalse(name.any { it.isISOControl() })
        assertEquals("ABC" + "z".repeat(45), name)
        assertEquals("Android", LanProtocol.sanitizeDeviceName(" \u0001 "))
    }

    @Test
    fun lamportAcceptanceRules() {
        assertEquals(1L, LanProtocol.nextLocalRev(0L, 0L))
        assertEquals(6L, LanProtocol.nextLocalRev(2L, 5L))
        assertTrue(LanProtocol.shouldAcceptRemote("self", "peer", 5L, 4L))
        assertFalse(LanProtocol.shouldAcceptRemote("self", "peer", 4L, 5L))
        assertTrue(LanProtocol.shouldAcceptRemote("aaa", "bbb", 5L, 5L))
        assertFalse(LanProtocol.shouldAcceptRemote("bbb", "aaa", 5L, 5L))
        assertFalse(LanProtocol.shouldAcceptRemote("same", "same", 5L, 1L))
        assertFalse(LanProtocol.shouldAcceptRemote("self", "peer", -1L, 0L))
        assertEquals(5L to 5L, LanProtocol.mergeClock(2L, 1L, 5L))
        assertEquals(7L to 7L, LanProtocol.mergeClock(7L, 7L, 5L))
    }
}
