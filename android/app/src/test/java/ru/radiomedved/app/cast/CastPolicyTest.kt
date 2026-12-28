package ru.radiomedved.app.cast

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CastPolicyTest {
    @Test
    fun defaultReceiverAndStreamMediaConstants() {
        assertEquals("CC1AD845", CAST_RECEIVER_APP_ID)
        assertEquals("audio/aac", CastPolicy.contentType())
    }

    @Test
    fun statusLabelTrimsAndHandlesBlank() {
        assertEquals("Трансляция: Гостиная", CastPolicy.statusLabel("  Гостиная "))
        assertNull(CastPolicy.statusLabel(null))
        assertNull(CastPolicy.statusLabel("   "))
        val state = CastUiState(
            availability = CastAvailability.READY,
            connectedDevice = CastDeviceInfo(id = "1", name = "ТВ на кухне", description = "Google Cast"),
        )
        assertTrue(state.isCasting)
        assertEquals("Трансляция: ТВ на кухне", state.statusLabel)
        assertFalse(state.isUnavailable)
        assertTrue(CastUiState(availability = CastAvailability.UNAVAILABLE).isUnavailable)
        assertTrue(CastUiState(availability = CastAvailability.ERROR).isUnavailable)
    }

    @Test
    fun artworkUrlOnlyAllowsRemoteHttp() {
        assertEquals(
            "https://www.radiomedved.ru/logo.png",
            CastPolicy.artworkUrl(" https://www.radiomedved.ru/logo.png "),
        )
        assertEquals("http://example.com/a.jpg", CastPolicy.artworkUrl("http://example.com/a.jpg"))
        assertNull(CastPolicy.artworkUrl(null))
        assertNull(CastPolicy.artworkUrl(""))
        assertNull(CastPolicy.artworkUrl("android.resource://ru.radiomedved.app/213123"))
        assertNull(CastPolicy.artworkUrl("file:///sdcard/cover.jpg"))
    }

    @Test
    fun connectDecisionBlocksLocalOnlyAndRemoteLanOwners() {
        assertEquals(
            CastPolicy.ConnectDecision.ALLOW,
            CastPolicy.decideConnect(isLocalOnly = false, isLive = true, isLanAudioOwner = true),
        )
        assertEquals(
            CastPolicy.ConnectDecision.ALLOW,
            CastPolicy.decideConnect(isLocalOnly = false, isLive = false, isLanAudioOwner = false),
        )
        assertEquals(
            CastPolicy.ConnectDecision.BLOCK_LOCAL_ONLY,
            CastPolicy.decideConnect(isLocalOnly = true, isLive = false, isLanAudioOwner = true),
        )
        assertEquals(
            CastPolicy.ConnectDecision.BLOCK_REMOTE_LAN,
            CastPolicy.decideConnect(isLocalOnly = false, isLive = true, isLanAudioOwner = false),
        )
        assertNull(CastPolicy.connectBlockedMessage(CastPolicy.ConnectDecision.ALLOW))
        assertNotNull(CastPolicy.connectBlockedMessage(CastPolicy.ConnectDecision.BLOCK_LOCAL_ONLY))
        assertNotNull(CastPolicy.connectBlockedMessage(CastPolicy.ConnectDecision.BLOCK_REMOTE_LAN))
    }

    @Test
    fun disconnectRestorePlanCoversLocalMirrorAndStoppedCases() {
        assertEquals(
            CastPolicy.DisconnectRestore.NONE,
            CastPolicy.planDisconnect(
                wasCastingLive = false,
                isLiveKind = true,
                hasStation = true,
                wasPlaying = true,
                isLanAudioOwner = true,
            ),
        )
        assertEquals(
            CastPolicy.DisconnectRestore.NONE,
            CastPolicy.planDisconnect(
                wasCastingLive = true,
                isLiveKind = false,
                hasStation = false,
                wasPlaying = true,
                isLanAudioOwner = true,
            ),
        )
        assertEquals(
            CastPolicy.DisconnectRestore.LOCAL_PLAYING,
            CastPolicy.planDisconnect(
                wasCastingLive = true,
                isLiveKind = true,
                hasStation = true,
                wasPlaying = true,
                isLanAudioOwner = true,
            ),
        )
        assertEquals(
            CastPolicy.DisconnectRestore.LOCAL_PAUSED,
            CastPolicy.planDisconnect(
                wasCastingLive = true,
                isLiveKind = true,
                hasStation = true,
                wasPlaying = false,
                isLanAudioOwner = true,
            ),
        )
        assertEquals(
            CastPolicy.DisconnectRestore.MIRROR_LIVE,
            CastPolicy.planDisconnect(
                wasCastingLive = true,
                isLiveKind = true,
                hasStation = true,
                wasPlaying = true,
                isLanAudioOwner = false,
            ),
        )
        assertEquals(
            CastPolicy.DisconnectRestore.MIRROR_STOPPED,
            CastPolicy.planDisconnect(
                wasCastingLive = true,
                isLiveKind = true,
                hasStation = false,
                wasPlaying = false,
                isLanAudioOwner = false,
            ),
        )
        assertEquals(
            CastPolicy.DisconnectRestore.NONE,
            CastPolicy.planDisconnect(
                wasCastingLive = true,
                isLiveKind = true,
                hasStation = false,
                wasPlaying = false,
                isLanAudioOwner = true,
            ),
        )
    }

    @Test
    fun sessionMessagesIncludeErrorCodesOnlyWhenNeeded() {
        assertTrue(CastPolicy.startFailedMessage(15).contains("15"))
        assertNull(CastPolicy.sessionEndedMessage(0))
        assertTrue(CastPolicy.sessionEndedMessage(7)?.contains("7") == true)
        assertEquals("Google Cast", CastPolicy.deviceDescription("  "))
        assertEquals("Chromecast Ultra", CastPolicy.deviceDescription(" Chromecast Ultra "))
    }
}
