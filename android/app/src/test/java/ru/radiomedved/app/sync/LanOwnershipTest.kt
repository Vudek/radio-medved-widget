package ru.radiomedved.app.sync

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class LanOwnershipTest {
    private fun packet(
        deviceId: String = "remote",
        activeDeviceId: String? = "self",
        playback: LanPlayback? = LanPlayback("medved", "320", true),
        rev: Long = 1L,
        volume: Float = 0.5f,
        muted: Boolean = false,
        gains: List<Float> = List(10) { 0f },
    ): LanStatePacket = LanStatePacket(
        v = 2,
        type = "state",
        deviceId = deviceId,
        deviceName = "Peer",
        platform = "android",
        rev = rev,
        sentAt = rev * 1_000L,
        activeDeviceId = activeDeviceId,
        volume = volume,
        muted = muted,
        playback = playback,
        equalizer = LanEqualizer(enabled = true, gains = gains, preampDb = -1f, preset = "Custom"),
    )

    @Test
    fun resolveOwnershipStates() {
        assertEquals(
            LanOwnership.UNASSIGNED,
            LanOwnershipPolicy.resolve(null, "self", setOf("peer")),
        )
        assertEquals(
            LanOwnership.SELF,
            LanOwnershipPolicy.resolve("self", "self", setOf("peer")),
        )
        assertEquals(
            LanOwnership.REMOTE_ONLINE,
            LanOwnershipPolicy.resolve("peer", "self", setOf("peer")),
        )
        assertEquals(
            LanOwnership.REMOTE_OFFLINE,
            LanOwnershipPolicy.resolve("gone", "self", setOf("peer")),
        )
        assertTrue(LanOwnershipPolicy.isAudioOwner("SELF", "SELF"))
        assertFalse(LanOwnershipPolicy.isAudioOwner("self", "SELF"))
        assertFalse(LanOwnershipPolicy.isAudioOwner(null, "self"))
    }

    @Test
    fun localLiveCommandAutoAssignsSelfWhenUnassignedOrActivePeerOffline() {
        val fromNull = LanOwnershipPolicy.resolveLocalLiveCommand(
            activeDeviceId = null,
            selfDeviceId = "self",
            onlinePeerIds = setOf("peer"),
            resultingStation = "medved",
            resultingPlaying = true,
        )
        assertEquals("self", fromNull.activeDeviceId)
        assertTrue(fromNull.applyLocally)
        assertTrue(fromNull.autoAssignedSelf)

        val fromOfflinePaused = LanOwnershipPolicy.resolveLocalLiveCommand(
            activeDeviceId = "gone",
            selfDeviceId = "self",
            onlinePeerIds = setOf("peer"),
            resultingStation = "zoomer",
            resultingPlaying = false,
        )
        assertEquals("self", fromOfflinePaused.activeDeviceId)
        assertTrue(fromOfflinePaused.applyLocally)
        assertTrue(fromOfflinePaused.autoAssignedSelf)

        val fromOfflinePlayingFlagOnly = LanOwnershipPolicy.resolveLocalLiveCommand(
            activeDeviceId = "gone",
            selfDeviceId = "self",
            onlinePeerIds = setOf("peer"),
            resultingStation = null,
            resultingPlaying = true,
        )
        assertEquals("self", fromOfflinePlayingFlagOnly.activeDeviceId)
        assertTrue(fromOfflinePlayingFlagOnly.applyLocally)
    }

    @Test
    fun stoppedEmptyCommandNeverAutoAssignsOwner() {
        val fromNull = LanOwnershipPolicy.resolveLocalLiveCommand(
            activeDeviceId = null,
            selfDeviceId = "self",
            onlinePeerIds = setOf("peer"),
            resultingStation = null,
            resultingPlaying = false,
        )
        assertNull(fromNull.activeDeviceId)
        assertTrue(fromNull.applyLocally)
        assertFalse(fromNull.autoAssignedSelf)

        val fromOffline = LanOwnershipPolicy.resolveLocalLiveCommand(
            activeDeviceId = "gone",
            selfDeviceId = "self",
            onlinePeerIds = setOf("peer"),
            resultingStation = null,
            resultingPlaying = false,
        )
        assertEquals("gone", fromOffline.activeDeviceId)
        assertTrue(fromOffline.applyLocally)
        assertFalse(fromOffline.autoAssignedSelf)

        val fromSelf = LanOwnershipPolicy.resolveLocalLiveCommand(
            activeDeviceId = "self",
            selfDeviceId = "self",
            onlinePeerIds = setOf("peer"),
            resultingStation = null,
            resultingPlaying = false,
        )
        assertEquals("self", fromSelf.activeDeviceId)
        assertTrue(fromSelf.applyLocally)
        assertFalse(fromSelf.autoAssignedSelf)
    }

    @Test
    fun onlineRemoteKeepsOwnershipAndOnlyMirrorsLocalCommands() {
        val play = LanOwnershipPolicy.resolveLocalLiveCommand(
            activeDeviceId = "peer",
            selfDeviceId = "self",
            onlinePeerIds = setOf("peer"),
            resultingStation = "medved",
            resultingPlaying = true,
        )
        assertEquals("peer", play.activeDeviceId)
        assertFalse(play.applyLocally)
        assertFalse(play.autoAssignedSelf)

        val toggle = LanOwnershipPolicy.resolveLocalLiveCommand(
            activeDeviceId = "peer",
            selfDeviceId = "self",
            onlinePeerIds = setOf("peer"),
            resultingStation = "zoomer",
            resultingPlaying = false,
        )
        assertEquals("peer", toggle.activeDeviceId)
        assertFalse(toggle.applyLocally)

        val stop = LanOwnershipPolicy.resolveLocalLiveCommand(
            activeDeviceId = "peer",
            selfDeviceId = "self",
            onlinePeerIds = setOf("peer"),
            resultingStation = null,
            resultingPlaying = false,
        )
        assertEquals("peer", stop.activeDeviceId)
        assertFalse(stop.applyLocally)
    }

    @Test
    fun deviceSelectionValidatesSelfOrOnlinePeerAndTransfersOwnership() {
        val toSelf = LanOwnershipPolicy.resolveDeviceSelection(
            currentActiveDeviceId = "peer",
            targetDeviceId = "self",
            selfDeviceId = "self",
            onlinePeerIds = setOf("peer"),
        )
        assertTrue(toSelf.valid)
        assertTrue(toSelf.changed)
        assertEquals("self", toSelf.activeDeviceId)
        assertTrue(toSelf.selfIsActive)

        val toPeer = LanOwnershipPolicy.resolveDeviceSelection(
            currentActiveDeviceId = "self",
            targetDeviceId = "peer",
            selfDeviceId = "self",
            onlinePeerIds = setOf("peer"),
        )
        assertTrue(toPeer.valid)
        assertTrue(toPeer.changed)
        assertEquals("peer", toPeer.activeDeviceId)
        assertFalse(toPeer.selfIsActive)

        val same = LanOwnershipPolicy.resolveDeviceSelection(
            currentActiveDeviceId = "self",
            targetDeviceId = "self",
            selfDeviceId = "self",
            onlinePeerIds = setOf("peer"),
        )
        assertTrue(same.valid)
        assertFalse(same.changed)
        assertTrue(same.selfIsActive)

        val offline = LanOwnershipPolicy.resolveDeviceSelection(
            currentActiveDeviceId = "self",
            targetDeviceId = "gone",
            selfDeviceId = "self",
            onlinePeerIds = setOf("peer"),
        )
        assertFalse(offline.valid)
        assertFalse(offline.changed)
        assertEquals("self", offline.activeDeviceId)
        assertTrue(offline.selfIsActive)
    }

    @Test
    fun remoteActiveChangeToSelfStartsOrPausesLocalPlayback() {
        val playing = LanOwnershipPolicy.planRemoteSession(
            packet = packet(activeDeviceId = "self", playback = LanPlayback("medved", "320", true)),
            selfDeviceId = "self",
            currentActiveDeviceId = "peer",
            currentPlayback = LanPlayback("medved", "320", true),
            localAllowsPlayback = true,
        )
        assertTrue(playing.applyActiveDeviceId)
        assertEquals("self", playing.activeDeviceId)
        assertTrue(playing.activeChanged)
        assertTrue(playing.selfIsActive)
        assertTrue(playing.applyPlayback)
        assertFalse(playing.stopLocalLive)
        assertTrue(playing.applyLocalPlayback)
        assertTrue("Ownership transfer must force reconnect", playing.forceReconnect)

        val paused = LanOwnershipPolicy.planRemoteSession(
            packet = packet(activeDeviceId = "self", playback = LanPlayback("medved", "128", false)),
            selfDeviceId = "self",
            currentActiveDeviceId = "peer",
            currentPlayback = LanPlayback("medved", "320", true),
            localAllowsPlayback = true,
        )
        assertTrue(paused.applyLocalPlayback)
        assertFalse("Paused playback must not connect", paused.forceReconnect)
        assertEquals(LanPlayback("medved", "128", false), paused.playback)

        val stopped = LanOwnershipPolicy.planRemoteSession(
            packet = packet(activeDeviceId = "self", playback = LanPlayback(null, "320", false)),
            selfDeviceId = "self",
            currentActiveDeviceId = "peer",
            currentPlayback = LanPlayback("medved", "320", true),
            localAllowsPlayback = true,
        )
        assertTrue(stopped.applyLocalPlayback)
        assertFalse(stopped.forceReconnect)
        assertNull(stopped.playback?.station)
    }

    @Test
    fun remoteActiveChangeToOtherStopsLocalAudioAndRepeatedStateDoesNotRestart() {
        val toOther = LanOwnershipPolicy.planRemoteSession(
            packet = packet(activeDeviceId = "peer", playback = LanPlayback("medved", "320", true)),
            selfDeviceId = "self",
            currentActiveDeviceId = "self",
            currentPlayback = LanPlayback("medved", "320", true),
            localAllowsPlayback = true,
        )
        assertTrue(toOther.applyActiveDeviceId)
        assertEquals("peer", toOther.activeDeviceId)
        assertTrue(toOther.activeChanged)
        assertFalse(toOther.selfIsActive)
        assertTrue(toOther.applyPlayback)
        assertTrue(toOther.stopLocalLive)
        assertFalse(toOther.applyLocalPlayback)
        assertFalse(toOther.forceReconnect)

        val currentSelf = LanPlayback("medved", "320", true)
        val repeated = LanOwnershipPolicy.planRemoteSession(
            packet = packet(activeDeviceId = "self", playback = currentSelf),
            selfDeviceId = "self",
            currentActiveDeviceId = "self",
            currentPlayback = currentSelf,
            localAllowsPlayback = true,
        )
        assertFalse(repeated.activeChanged)
        assertFalse("Repeated identical state must not restart", repeated.applyLocalPlayback)
        assertFalse(repeated.forceReconnect)
        assertFalse(repeated.stopLocalLive)

        val changedQuality = LanOwnershipPolicy.planRemoteSession(
            packet = packet(activeDeviceId = "self", playback = LanPlayback("medved", "128", true)),
            selfDeviceId = "self",
            currentActiveDeviceId = "self",
            currentPlayback = currentSelf,
            localAllowsPlayback = true,
        )
        assertTrue(changedQuality.applyLocalPlayback)
        assertTrue(changedQuality.forceReconnect)
    }

    @Test
    fun playbackNullNeverChangesActiveOrPlaybackWhileVolumeEqApply() {
        val plan = LanOwnershipPolicy.planRemoteSession(
            packet = packet(
                activeDeviceId = "peer",
                playback = null,
                volume = 0.2f,
                gains = listOf(3f, 0f, 0f, 0f, 0f, 0f, 0f, 0f, 0f, 0f),
            ),
            selfDeviceId = "self",
            currentActiveDeviceId = "self",
            currentPlayback = LanPlayback("medved", "320", true),
            localAllowsPlayback = true,
        )
        assertFalse(plan.applyActiveDeviceId)
        assertEquals("self", plan.activeDeviceId)
        assertFalse(plan.activeChanged)
        assertFalse(plan.applyPlayback)
        assertFalse(plan.stopLocalLive)
        assertFalse(plan.applyLocalPlayback)

        val remotePacket = packet(deviceId = "podcast-peer", activeDeviceId = "self", playback = null)
        val apply = LanProtocol.planRemoteApply(remotePacket, localAllowsPlayback = true)
        assertEquals(0.5f, apply.volume, 0f)
        assertFalse(apply.applyActiveDeviceId)
        assertNull(apply.activeDeviceId)
        assertNull(apply.playback)
    }

    @Test
    fun localPodcastPreviewIgnoresRemoteLivePlaybackButTracksActiveId() {
        val plan = LanOwnershipPolicy.planRemoteSession(
            packet = packet(activeDeviceId = "self", playback = LanPlayback("zoomer", "320", true)),
            selfDeviceId = "self",
            currentActiveDeviceId = "peer",
            currentPlayback = LanPlayback("medved", "320", true),
            localAllowsPlayback = false,
        )
        assertTrue(plan.applyActiveDeviceId)
        assertEquals("self", plan.activeDeviceId)
        assertTrue(plan.activeChanged)
        assertFalse(plan.applyPlayback)
        assertFalse(plan.stopLocalLive)
        assertFalse(plan.applyLocalPlayback)
        assertFalse(plan.forceReconnect)
    }

    @Test
    fun byeAndTimeoutMakeActiveUnavailableWithoutAutoplayUntilNextCommand() {
        val core = LanSyncCore("self", "Self", "android", nowMs = 0L)
        val peerState = packet(deviceId = "peer", activeDeviceId = "peer")
        val current = LanSyncPayload(
            volume = 1f,
            muted = false,
            playback = LanPlayback("medved", "320", true),
            equalizer = LanEqualizer(),
            activeDeviceId = "peer",
        )
        core.onState(peerState, current, nowMs = 1_000L)
        assertTrue(core.peersSnapshot().containsKey("peer"))
        assertEquals(
            LanOwnership.REMOTE_ONLINE,
            LanOwnershipPolicy.resolve("peer", "self", core.peersSnapshot().keys),
        )

        assertTrue(core.onBye("peer"))
        val afterBye = core.peersSnapshot()
        assertFalse(afterBye.containsKey("peer"))
        assertEquals(
            LanOwnership.REMOTE_OFFLINE,
            LanOwnershipPolicy.resolve("peer", "self", afterBye.keys),
        )
        val stopWhileOffline = LanOwnershipPolicy.resolveLocalLiveCommand(
            activeDeviceId = "peer",
            selfDeviceId = "self",
            onlinePeerIds = afterBye.keys,
            resultingStation = null,
            resultingPlaying = false,
        )
        assertFalse(stopWhileOffline.autoAssignedSelf)
        assertEquals("peer", stopWhileOffline.activeDeviceId)
        assertTrue(stopWhileOffline.applyLocally)

        val info = LanOwnershipPolicy.activeDeviceInfo(
            activeDeviceId = "peer",
            selfDeviceId = "self",
            devices = listOf(
                LanPeer("self", "Self", "android", 0L, isSelf = true),
            ),
        )
        assertEquals(LanActiveDeviceState.UNAVAILABLE, info.state)
        assertEquals("Устройство недоступно", info.label)

        val nextLiveCommand = LanOwnershipPolicy.resolveLocalLiveCommand(
            activeDeviceId = "peer",
            selfDeviceId = "self",
            onlinePeerIds = afterBye.keys,
            resultingStation = "medved",
            resultingPlaying = true,
        )
        assertTrue(nextLiveCommand.autoAssignedSelf)
        assertEquals("self", nextLiveCommand.activeDeviceId)
        assertTrue(nextLiveCommand.applyLocally)

        // Timeout path: peer expires after > 6 s and local audio is not auto-started.
        val timedOutCore = LanSyncCore("self", "Self", "android", nowMs = 0L)
        timedOutCore.onState(packet(deviceId = "peer", activeDeviceId = "peer"), current, nowMs = 1_000L)
        assertTrue(timedOutCore.expirePeers(nowMs = 7_000L).isEmpty())
        assertEquals(listOf("peer"), timedOutCore.expirePeers(nowMs = 7_001L))
        val timeoutDecision = LanOwnershipPolicy.resolveLocalLiveCommand(
            activeDeviceId = "peer",
            selfDeviceId = "self",
            onlinePeerIds = timedOutCore.peersSnapshot().keys,
            resultingStation = "zoomer",
            resultingPlaying = true,
        )
        assertTrue(timeoutDecision.autoAssignedSelf)
        assertEquals("self", timeoutDecision.activeDeviceId)
    }

    @Test
    fun activeDeviceInfoLabelsSelfPeerUnavailableAndNone() {
        val devices = listOf(
            LanPeer("self", "Android · Self", "android", 0L, isSelf = true),
            LanPeer("peer", "Windows · PC", "windows", 0L),
        )
        val none = LanOwnershipPolicy.activeDeviceInfo(null, "self", devices)
        assertEquals(LanActiveDeviceState.NONE, none.state)
        assertEquals("Устройство не выбрано", none.label)

        val self = LanOwnershipPolicy.activeDeviceInfo("self", "self", devices)
        assertEquals(LanActiveDeviceState.SELF, self.state)
        assertEquals("Играет здесь", self.label)

        val peer = LanOwnershipPolicy.activeDeviceInfo("peer", "self", devices)
        assertEquals(LanActiveDeviceState.REMOTE, peer.state)
        assertEquals("Играет на: Windows · PC", peer.label)
        assertEquals("peer", peer.device?.deviceId)

        val unavailable = LanOwnershipPolicy.activeDeviceInfo("gone", "self", devices)
        assertEquals(LanActiveDeviceState.UNAVAILABLE, unavailable.state)
        assertEquals("Устройство недоступно", unavailable.label)
    }
}
