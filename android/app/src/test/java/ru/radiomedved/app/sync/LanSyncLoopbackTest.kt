package ru.radiomedved.app.sync

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress

class LanSyncLoopbackTest {
    private fun payload(
        volume: Float,
        playback: LanPlayback?,
        gains: List<Float> = List(10) { 0f },
        activeDeviceId: String? = null,
    ): LanSyncPayload = LanSyncPayload(
        volume = volume,
        muted = false,
        playback = playback,
        equalizer = LanEqualizer(enabled = true, gains = gains, preampDb = -1f, preset = "Custom"),
        activeDeviceId = activeDeviceId,
    )

    private fun packet(
        deviceId: String,
        deviceName: String,
        rev: Long,
        payload: LanSyncPayload,
    ): LanStatePacket = LanStatePacket(
        v = 2,
        type = "state",
        deviceId = deviceId,
        deviceName = deviceName,
        platform = "android",
        rev = rev,
        sentAt = rev * 10L,
        activeDeviceId = payload.activeDeviceId,
        volume = payload.volume,
        muted = payload.muted,
        playback = payload.playback,
        equalizer = payload.equalizer,
    )

    private fun sendState(socket: DatagramSocket, toPort: Int, packet: LanStatePacket) {
        val bytes = LanProtocol.encodeState(packet).toByteArray(Charsets.UTF_8)
        socket.send(DatagramPacket(bytes, bytes.size, InetAddress.getByName("127.0.0.1"), toPort))
    }

    private fun sendBye(socket: DatagramSocket, toPort: Int, deviceId: String) {
        val bytes = LanProtocol.encodeBye(deviceId).toByteArray(Charsets.UTF_8)
        socket.send(DatagramPacket(bytes, bytes.size, InetAddress.getByName("127.0.0.1"), toPort))
    }

    private fun receiveMessage(socket: DatagramSocket): LanMessage {
        val buffer = ByteArray(2048)
        val datagram = DatagramPacket(buffer, buffer.size)
        socket.receive(datagram)
        val raw = String(datagram.data, datagram.offset, datagram.length, Charsets.UTF_8)
        return LanProtocol.decode(raw) ?: error("Failed to decode loopback packet")
    }

    @Test
    fun twoPeersExchangeStateVolumeEqualizerAndByeOverLoopbackUdp() {
        val socketA = DatagramSocket(0, InetAddress.getByName("127.0.0.1"))
        val socketB = DatagramSocket(0, InetAddress.getByName("127.0.0.1"))
        socketA.soTimeout = 1_500
        socketB.soTimeout = 1_500
        try {
            val coreA = LanSyncCore("aaa", "Android · A", "android", nowMs = 0L)
            val coreB = LanSyncCore("bbb", "Android · B", "android", nowMs = 0L)
            val idleB = payload(1f, null, activeDeviceId = null)

            // A changes station/active and volume -> sends rev 1.
            val revA = coreA.nextLocalRev()
            val stateA = payload(
                volume = 0.4f,
                playback = LanPlayback("medved", "320", true),
                gains = listOf(4f, 2f, 0f, 0f, 0f, 0f, 0f, 0f, 0f, -2f),
                activeDeviceId = "aaa",
            )
            sendState(socketA, socketB.localPort, packet("aaa", "Android · A", revA, stateA))

            val msgAtB = receiveMessage(socketB)
            assertTrue(msgAtB is LanMessage.State)
            val packetAtB = (msgAtB as LanMessage.State).packet
            assertEquals(2, packetAtB.v)
            assertEquals("aaa", packetAtB.activeDeviceId)
            val decisionB = coreB.onState(packetAtB, idleB, nowMs = 100L)
            assertTrue(decisionB.accepted)
            assertTrue(decisionB.payloadChanged)
            assertEquals(1L, coreB.localRev)
            assertEquals(0.4f, packetAtB.volume, 0f)
            assertEquals("medved", packetAtB.playback?.station)
            assertEquals(4f, packetAtB.equalizer.gains[0], 0f)

            // B changes equalizer band and volume -> rev 2, sent back to A.
            val revB = coreB.nextLocalRev()
            assertEquals(2L, revB)
            val stateB = payload(
                volume = 0.25f,
                playback = LanPlayback("medved", "320", true),
                gains = listOf(7f, 0f, 0f, 0f, 0f, 0f, 0f, 0f, 0f, 0f),
                activeDeviceId = "aaa",
            )
            sendState(socketB, socketA.localPort, packet("bbb", "Android · B", revB, stateB))

            val msgAtA = receiveMessage(socketA)
            assertTrue(msgAtA is LanMessage.State)
            val packetAtA = (msgAtA as LanMessage.State).packet
            val decisionA = coreA.onState(packetAtA, stateA, nowMs = 200L)
            assertTrue(decisionA.accepted)
            assertEquals(2L, coreA.localRev)
            assertEquals(0.25f, packetAtA.volume, 0f)
            assertEquals(7f, packetAtA.equalizer.gains[0], 0f)
            assertEquals(packetAtA.volume, stateB.volume, 0f)
            assertEquals(packetAtA.equalizer.gains, stateB.equalizer.gains)

            // A local change after applying remote gets rev + 1 = 3.
            assertEquals(3L, coreA.nextLocalRev())

            // A cleanly stops and sends bye -> B removes the peer.
            sendBye(socketA, socketB.localPort, "aaa")
            val byeMsg = receiveMessage(socketB)
            assertTrue(byeMsg is LanMessage.Bye)
            assertEquals("aaa", (byeMsg as LanMessage.Bye).packet.deviceId)
            assertEquals(2, byeMsg.packet.v)
            assertTrue(coreB.onBye(byeMsg.packet.deviceId))
            assertFalse(coreB.peersSnapshot().containsKey("aaa"))

            // Unknown packet/version is ignored at the protocol boundary (v1 rejected in v2).
            assertNull(LanProtocol.decode("""{"v":99,"type":"bye","deviceId":"aaa"}"""))
            assertNull(LanProtocol.decode("""{"v":1,"type":"bye","deviceId":"aaa"}"""))
        } finally {
            socketA.close()
            socketB.close()
        }
    }

    private class Node(
        val id: String,
        val name: String,
        val core: LanSyncCore,
        val socket: DatagramSocket,
    ) {
        var activeDeviceId: String? = null
        var playback: LanPlayback? = null
        var volume: Float = 1f
        var muted: Boolean = false
        var gains: List<Float> = List(10) { 0f }
        var localSoundPlaying: Boolean = false
        var activeChangedEvents: Int = 0
        val onlinePeerIds: Set<String>
            get() = core.peersSnapshot().values
                .filter { !it.isSelf && it.online }
                .mapTo(HashSet()) { it.deviceId }

        fun currentPayload(): LanSyncPayload = LanSyncPayload(
            volume = volume,
            muted = muted,
            playback = playback,
            equalizer = LanEqualizer(enabled = true, gains = gains, preampDb = -1f, preset = "Custom"),
            activeDeviceId = activeDeviceId,
        )

        fun statePacket(): LanStatePacket = LanStatePacket(
            v = 2,
            type = "state",
            deviceId = id,
            deviceName = name,
            platform = "android",
            rev = core.localRev,
            sentAt = core.localRev * 10L,
            activeDeviceId = activeDeviceId,
            volume = volume,
            muted = muted,
            playback = playback,
            equalizer = LanEqualizer(enabled = true, gains = gains, preampDb = -1f, preset = "Custom"),
        )

        fun localLive(station: String, quality: String, playing: Boolean) {
            val decision = LanOwnershipPolicy.resolveLocalLiveCommand(
                activeDeviceId = activeDeviceId,
                selfDeviceId = id,
                onlinePeerIds = onlinePeerIds,
                resultingStation = station,
                resultingPlaying = playing,
            )
            val previousActive = activeDeviceId
            activeDeviceId = decision.activeDeviceId
            if (previousActive != activeDeviceId) activeChangedEvents += 1
            playback = if (station == "medved" || station == "zoomer") {
                LanPlayback(
                    station = station,
                    quality = if (station == "zoomer") "320" else quality,
                    playing = playing,
                )
            } else {
                LanPlayback(station = null, quality = "320", playing = false)
            }
            localSoundPlaying = decision.applyLocally && playing
        }

        fun selectDevice(targetId: String, targetPlayback: LanPlayback?) {
            val selection = LanOwnershipPolicy.resolveDeviceSelection(
                currentActiveDeviceId = activeDeviceId,
                targetDeviceId = targetId,
                selfDeviceId = id,
                onlinePeerIds = onlinePeerIds,
            )
            check(selection.valid)
            val previousActive = activeDeviceId
            activeDeviceId = selection.activeDeviceId
            if (previousActive != activeDeviceId) activeChangedEvents += 1
            if (selection.selfIsActive) {
                playback = targetPlayback
                localSoundPlaying = targetPlayback?.playing == true && targetPlayback.station != null
            } else {
                localSoundPlaying = false
            }
        }

        fun applyRemote(state: LanStatePacket, localAllowsPlayback: Boolean = true) {
            val plan = LanOwnershipPolicy.planRemoteSession(
                packet = state,
                selfDeviceId = id,
                currentActiveDeviceId = activeDeviceId,
                currentPlayback = playback,
                localAllowsPlayback = localAllowsPlayback,
            )
            volume = state.volume
            muted = state.muted
            gains = LanProtocol.normalizeEqualizer(state.equalizer).gains
            if (plan.applyActiveDeviceId) {
                val previousActive = activeDeviceId
                activeDeviceId = plan.activeDeviceId
                if (previousActive != activeDeviceId) activeChangedEvents += 1
            }
            if (plan.stopLocalLive) {
                localSoundPlaying = false
            }
            if (plan.applyPlayback) {
                playback = plan.playback
            }
            if (plan.applyLocalPlayback && plan.playback != null) {
                localSoundPlaying = plan.selfIsActive &&
                    plan.playback.playing &&
                    plan.playback.station != null
            } else if (plan.applyPlayback && !plan.selfIsActive) {
                localSoundPlaying = false
            }
        }
    }

    private fun deliverUdp(
        from: Node,
        to: List<Node>,
        nowMs: Long,
        statePacket: LanStatePacket = from.statePacket(),
    ) {
        to.forEach { target ->
            sendState(from.socket, target.socket.localPort, statePacket)
            val msg = receiveMessage(target.socket)
            assertTrue(msg is LanMessage.State)
            val incoming = (msg as LanMessage.State).packet
            val decision = target.core.onState(incoming, target.currentPayload(), nowMs = nowMs)
            if (decision.accepted && decision.payloadChanged) {
                target.applyRemote(incoming)
            }
        }
    }

    @Test
    fun threePeersTransferActiveDeviceSyncCommandsAndHandleBye() {
        val nodes = listOf(
            Node("aaa", "Android · A", LanSyncCore("aaa", "Android · A", "android", nowMs = 0L), DatagramSocket(0, InetAddress.getByName("127.0.0.1"))),
            Node("bbb", "Android · B", LanSyncCore("bbb", "Android · B", "android", nowMs = 0L), DatagramSocket(0, InetAddress.getByName("127.0.0.1"))),
            Node("ccc", "Android · C", LanSyncCore("ccc", "Android · C", "android", nowMs = 0L), DatagramSocket(0, InetAddress.getByName("127.0.0.1"))),
        )
        nodes.forEach { it.socket.soTimeout = 1_500 }
        val (a, b, c) = nodes
        try {
            // 1. A starts live from active == null -> auto-assigns self and plays locally.
            a.localLive("medved", "320", playing = true)
            assertEquals("aaa", a.activeDeviceId)
            assertTrue(a.localSoundPlaying)
            a.core.nextLocalRev()
            deliverUdp(a, listOf(b, c), nowMs = 100L)

            assertEquals("aaa", b.activeDeviceId)
            assertEquals("aaa", c.activeDeviceId)
            assertFalse("Only the active device plays locally", b.localSoundPlaying)
            assertFalse("Only the active device plays locally", c.localSoundPlaying)
            assertEquals(LanPlayback("medved", "320", true), b.playback)
            assertEquals(LanPlayback("medved", "320", true), c.playback)

            // 2. B (not active) switches station -> does not steal ownership, A applies the command.
            val revB = b.core.nextLocalRev()
            assertEquals(2L, revB)
            b.localLive("zoomer", "320", playing = true)
            assertEquals("aaa", b.activeDeviceId)
            assertFalse("Non-active command must not start local sound", b.localSoundPlaying)
            deliverUdp(b, listOf(a, c), nowMs = 200L)

            assertEquals("aaa", a.activeDeviceId)
            assertTrue(a.localSoundPlaying)
            assertEquals(LanPlayback("zoomer", "320", true), a.playback)
            assertEquals(LanPlayback("zoomer", "320", true), c.playback)
            assertFalse(c.localSoundPlaying)

            // 3. C selects self -> sound transfers from A to C, A stops local audio.
            val revC = c.core.nextLocalRev()
            assertEquals(3L, revC)
            c.selectDevice("ccc", LanPlayback("zoomer", "320", true))
            assertEquals("ccc", c.activeDeviceId)
            assertTrue(c.localSoundPlaying)
            deliverUdp(c, listOf(a, b), nowMs = 300L)

            assertEquals("ccc", a.activeDeviceId)
            assertEquals("ccc", b.activeDeviceId)
            assertFalse("Old active device must stop local audio", a.localSoundPlaying)
            assertFalse(b.localSoundPlaying)
            assertTrue(c.localSoundPlaying)
            assertEquals(LanPlayback("zoomer", "320", true), a.playback)
            assertEquals(LanPlayback("zoomer", "320", true), b.playback)

            // 4. Volume/equalizer changes from B sync both ways and keep C as active.
            b.volume = 0.25f
            b.gains = listOf(7f, 0f, 0f, 0f, 0f, 0f, 0f, 0f, 0f, 0f)
            val revB2 = b.core.nextLocalRev()
            assertEquals(4L, revB2)
            deliverUdp(b, listOf(a, c), nowMs = 400L)
            assertEquals(0.25f, a.volume, 0f)
            assertEquals(0.25f, c.volume, 0f)
            assertEquals(b.gains, a.gains)
            assertEquals(b.gains, c.gains)
            assertEquals("ccc", a.activeDeviceId)
            assertTrue(c.localSoundPlaying)

            a.volume = 0.6f
            a.gains = listOf(4f, 2f, 0f, 0f, 0f, 0f, 0f, 0f, 0f, -2f)
            val revA2 = a.core.nextLocalRev()
            assertEquals(5L, revA2)
            deliverUdp(a, listOf(b, c), nowMs = 500L)
            assertEquals(0.6f, b.volume, 0f)
            assertEquals(0.6f, c.volume, 0f)
            assertEquals(a.gains, b.gains)
            assertEquals(a.gains, c.gains)
            assertTrue(c.localSoundPlaying)

            // 5. C says bye -> active disappears, nobody auto-starts sound.
            sendBye(c.socket, a.socket.localPort, "ccc")
            sendBye(c.socket, b.socket.localPort, "ccc")
            val byeA = receiveMessage(a.socket)
            val byeB = receiveMessage(b.socket)
            assertTrue(byeA is LanMessage.Bye)
            assertTrue(byeB is LanMessage.Bye)
            assertTrue(a.core.onBye((byeA as LanMessage.Bye).packet.deviceId))
            assertTrue(b.core.onBye((byeB as LanMessage.Bye).packet.deviceId))
            assertEquals("ccc", a.activeDeviceId)
            assertEquals(
                LanActiveDeviceState.UNAVAILABLE,
                LanOwnershipPolicy.activeDeviceInfo(
                    activeDeviceId = a.activeDeviceId,
                    selfDeviceId = a.id,
                    devices = a.core.peersSnapshot().values.toList(),
                ).state,
            )
            assertFalse(a.localSoundPlaying)
            assertFalse(b.localSoundPlaying)
            assertTrue("Bye must not auto-play on any node", !a.localSoundPlaying && !b.localSoundPlaying)

            // 6. Next local command on A picks a new owner (self) and transfers sound.
            val revA3 = a.core.nextLocalRev()
            assertEquals(6L, revA3)
            a.localLive("medved", "320", playing = true)
            assertEquals("aaa", a.activeDeviceId)
            assertTrue(a.localSoundPlaying)
            deliverUdp(a, listOf(b), nowMs = 600L)
            assertEquals("aaa", b.activeDeviceId)
            assertFalse(b.localSoundPlaying)
            assertEquals(LanPlayback("medved", "320", true), b.playback)
        } finally {
            nodes.forEach { runCatching { it.socket.close() } }
        }
    }
}
