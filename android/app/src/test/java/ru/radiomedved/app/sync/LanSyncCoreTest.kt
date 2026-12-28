package ru.radiomedved.app.sync

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class LanSyncCoreTest {
    private fun payload(
        volume: Float = 0.5f,
        muted: Boolean = false,
        playback: LanPlayback? = LanPlayback("medved", "320", true),
        equalizer: LanEqualizer = LanEqualizer(),
    ): LanSyncPayload = LanSyncPayload(volume, muted, playback, equalizer)

    private fun state(
        deviceId: String,
        rev: Long,
        payload: LanSyncPayload,
        name: String = "Device $deviceId",
        nowPlaying: LanNowPlaying? = null,
    ): LanStatePacket = LanStatePacket(
        v = 1,
        type = "state",
        deviceId = deviceId,
        deviceName = name,
        platform = "android",
        rev = rev,
        sentAt = rev * 1_000L,
        volume = payload.volume,
        muted = payload.muted,
        playback = payload.playback,
        equalizer = payload.equalizer,
        nowPlaying = nowPlaying,
    )

    private fun newCore(selfId: String = "self"): LanSyncCore =
        LanSyncCore(selfId = selfId, selfName = "Self", selfPlatform = "android", nowMs = 0L)

    @Test
    fun biggerRevWinsAndClocksMerge() {
        val core = newCore()
        val local = payload(volume = 0.5f)
        val remote = payload(volume = 0.2f)
        val result = core.onState(state("other", 5L, remote), local, nowMs = 100L)
        assertTrue(result.accepted)
        assertTrue(result.payloadChanged)
        assertTrue(result.shouldSendOwnState) // new peer hello
        assertEquals(5L, core.localRev)
        assertEquals(5L, core.maxSeenRev)

        val stale = core.onState(state("other", 4L, payload(volume = 0.9f)), remote, nowMs = 200L)
        assertFalse(stale.accepted)
        assertTrue(stale.shouldSendOwnState)
        assertEquals(5L, core.localRev)
        assertEquals(5L, core.maxSeenRev)
    }

    @Test
    fun equalRevTieBreakUsesLexicographicallyLargerDeviceId() {
        // Local "aaa" receives equal rev from larger remote id "zzz" -> accepted.
        val lower = newCore(selfId = "aaa")
        lower.nextLocalRev()
        val local = payload(volume = 0.5f)
        val accepted = lower.onState(state("zzz", 1L, payload(volume = 0.9f)), local, nowMs = 10L)
        assertTrue(accepted.accepted)
        assertTrue(accepted.payloadChanged)
        assertEquals(1L, lower.localRev)

        // Local "zzz" receives equal rev from smaller remote id "aaa" -> rejected,
        // and because the payload differs, it immediately resends its own state.
        val higher = newCore(selfId = "zzz")
        higher.nextLocalRev()
        val rejected = higher.onState(state("aaa", 1L, payload(volume = 0.9f)), local, nowMs = 10L)
        assertFalse(rejected.accepted)
        assertTrue(rejected.shouldSendOwnState)
        assertEquals(1L, higher.localRev)
        assertEquals(1L, higher.maxSeenRev)
    }

    @Test
    fun ownDeviceIdIsIgnored() {
        val core = newCore(selfId = "self")
        val result = core.onState(state("self", 9L, payload(volume = 0.1f)), payload(), nowMs = 50L)
        assertTrue(result.ignored)
        assertFalse(result.accepted)
        assertEquals(0L, core.localRev)
        assertEquals(0L, core.maxSeenRev)
        assertEquals(setOf("self"), core.peersSnapshot().keys)
    }

    @Test
    fun echoDoesNotCreateNewRevAndLocalChangeAfterRemoteGetsRevPlusOne() {
        val core = newCore()
        val remote = payload(volume = 0.3f, muted = true)
        val result = core.onState(state("other", 7L, remote), payload(), nowMs = 10L)
        assertTrue(result.accepted)
        // Receiving/applying a remote state never bumps rev beyond remote.rev.
        assertEquals(7L, core.localRev)
        assertEquals(7L, core.maxSeenRev)
        // A subsequent local user change increments exactly once: rev + 1.
        assertEquals(8L, core.nextLocalRev())
        assertEquals(8L, core.localRev)
        assertEquals(8L, core.maxSeenRev)
    }

    @Test
    fun equalRevAcceptedAtZeroDoesNotBumpClock() {
        val core = newCore(selfId = "aaa")
        val result = core.onState(state("bbb", 0L, payload(volume = 0.8f)), payload(), nowMs = 10L)
        assertTrue(result.accepted)
        assertTrue(result.payloadChanged)
        assertEquals(0L, core.localRev)
        assertEquals(0L, core.maxSeenRev)
        assertEquals(1L, core.nextLocalRev())
    }

    @Test
    fun rejectedButDifferentTriggersImmediateOwnSend_idempotentRejectedDoesNot() {
        val core = newCore(selfId = "zzz")
        core.nextLocalRev()
        val local = payload(volume = 0.5f)
        val different = core.onState(state("aaa", 1L, payload(volume = 0.9f)), local, nowMs = 10L)
        assertFalse(different.accepted)
        assertTrue(different.shouldSendOwnState)

        val same = core.onState(state("aaa", 1L, local), local, nowMs = 20L)
        assertFalse(same.accepted)
        assertFalse(same.shouldSendOwnState)
    }

    @Test
    fun newPeerRequestsImmediateHelloOnlyOnce() {
        val core = newCore(selfId = "aaa")
        val local = payload(volume = 0.5f)
        val first = core.onState(state("bbb", 0L, local), local, nowMs = 10L)
        assertTrue(first.isNewPeer)
        assertTrue(first.accepted)
        assertTrue(first.shouldSendOwnState)
        assertFalse(first.payloadChanged)

        val second = core.onState(state("bbb", 0L, local), local, nowMs = 20L)
        assertFalse(second.isNewPeer)
        assertFalse(second.shouldSendOwnState)
    }

    @Test
    fun byeAndTimeoutRemovePeers() {
        val core = newCore()
        core.onState(state("p1", 0L, payload()), payload(), nowMs = 1_000L)
        core.onState(state("p2", 0L, payload()), payload(), nowMs = 2_000L)
        assertTrue(core.peersSnapshot().containsKey("p1"))
        assertTrue(core.peersSnapshot().containsKey("p2"))

        assertTrue(core.onBye("p1"))
        assertFalse(core.peersSnapshot().containsKey("p1"))
        assertFalse(core.onBye("self"))

        assertTrue(core.expirePeers(nowMs = 7_000L).isEmpty())
        assertTrue(core.peersSnapshot().containsKey("p2"))
        assertEquals(listOf("p2"), core.expirePeers(nowMs = 8_001L))
        assertFalse(core.peersSnapshot().containsKey("p2"))
        assertTrue(core.peersSnapshot().containsKey("self"))
    }

    @Test
    fun peerMetadataAndNowPlayingUpdate() {
        val core = newCore()
        val remote = state(
            deviceId = "peer",
            rev = 2L,
            payload = payload(volume = 0.6f),
            name = "iPad · Test",
            nowPlaying = LanNowPlaying("Song", "Artist"),
        )
        core.onState(remote, payload(), nowMs = 111L)
        val peer = core.peersSnapshot()["peer"]!!
        assertEquals("iPad · Test", peer.deviceName)
        assertEquals("android", peer.platform)
        assertEquals(111L, peer.lastSeen)
        assertEquals(2L, peer.rev)
        assertEquals(LanNowPlaying("Song", "Artist"), peer.nowPlaying)
        assertFalse(peer.isSelf)
        assertTrue(peer.online)
        val self = core.peersSnapshot()["self"]!!
        assertTrue(self.isSelf)
        assertTrue(self.online)
    }

    @Test
    fun playbackNullNeverChangesLocalPlaybackButAppliesVolumeMutedEqualizer() {
        val equalizer = LanEqualizer(
            enabled = true,
            gains = listOf(1f, 2f, 3f, 4f, 5f, 6f, 7f, 8f, 9f, 10f),
            preampDb = -3f,
            preset = "Rock",
        )
        val nullPlayback = state(
            deviceId = "podcast-peer",
            rev = 4L,
            payload = payload(volume = 0.35f, muted = true, playback = null, equalizer = equalizer),
        )

        val localLive = LanProtocol.planRemoteApply(nullPlayback, localAllowsPlayback = true)
        assertNull(localLive.playback)
        assertEquals(0.35f, localLive.volume, 0f)
        assertTrue(localLive.muted)
        assertEquals(equalizer, localLive.equalizer)

        val localNone = LanProtocol.planRemoteApply(nullPlayback, localAllowsPlayback = true)
        assertNull(localNone.playback)

        // Local podcast/preview ignores remote playback but still applies volume/mute/EQ.
        val liveRemote = state(
            deviceId = "live-peer",
            rev = 5L,
            payload = payload(
                volume = 0.7f,
                muted = false,
                playback = LanPlayback("zoomer", "128", true),
                equalizer = equalizer,
            ),
        )
        val skipped = LanProtocol.planRemoteApply(liveRemote, localAllowsPlayback = false)
        assertNull(skipped.playback)
        assertEquals(0.7f, skipped.volume, 0f)
        assertFalse(skipped.muted)
        assertEquals(equalizer, skipped.equalizer)

        val applied = LanProtocol.planRemoteApply(liveRemote, localAllowsPlayback = true)
        assertEquals(LanPlayback("zoomer", "320", true), applied.playback)
    }

    @Test
    fun payloadMatchingIsTolerantForFloats() {
        val a = payload(
            volume = 0.5f,
            equalizer = LanEqualizer(gains = listOf(1.5f, 0f, 0f, 0f, 0f, 0f, 0f, 0f, 0f, 0f)),
        )
        val b = payload(
            volume = 0.50001f,
            equalizer = LanEqualizer(gains = listOf(1.50001f, 0f, 0f, 0f, 0f, 0f, 0f, 0f, 0f, 0f)),
        )
        assertTrue(a.matches(b))
        assertFalse(a.matches(payload(volume = 0.6f)))
        assertFalse(a.matches(payload(muted = true)))
        assertFalse(a.matches(payload(playback = LanPlayback("zoomer", "320", true))))
    }
}
