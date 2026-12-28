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
    ): LanSyncPayload = LanSyncPayload(
        volume = volume,
        muted = false,
        playback = playback,
        equalizer = LanEqualizer(enabled = true, gains = gains, preampDb = -1f, preset = "Custom"),
    )

    private fun packet(
        deviceId: String,
        deviceName: String,
        rev: Long,
        payload: LanSyncPayload,
    ): LanStatePacket = LanStatePacket(
        v = 1,
        type = "state",
        deviceId = deviceId,
        deviceName = deviceName,
        platform = "android",
        rev = rev,
        sentAt = rev * 10L,
        volume = payload.volume,
        muted = payload.muted,
        playback = payload.playback,
        equalizer = payload.equalizer,
    )

    private fun sendState(socket: DatagramSocket, toPort: Int, packet: LanStatePacket) {
        val bytes = LanProtocol.encodeState(packet).toByteArray(Charsets.UTF_8)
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
            val idleB = payload(1f, null)

            // A changes station and volume -> sends rev 1.
            val revA = coreA.nextLocalRev()
            val stateA = payload(
                volume = 0.4f,
                playback = LanPlayback("medved", "320", true),
                gains = listOf(4f, 2f, 0f, 0f, 0f, 0f, 0f, 0f, 0f, -2f),
            )
            sendState(socketA, socketB.localPort, packet("aaa", "Android · A", revA, stateA))

            val msgAtB = receiveMessage(socketB)
            assertTrue(msgAtB is LanMessage.State)
            val packetAtB = (msgAtB as LanMessage.State).packet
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
            val byeBytes = LanProtocol.encodeBye("aaa").toByteArray(Charsets.UTF_8)
            socketA.send(DatagramPacket(byeBytes, byeBytes.size, InetAddress.getByName("127.0.0.1"), socketB.localPort))
            val byeMsg = receiveMessage(socketB)
            assertTrue(byeMsg is LanMessage.Bye)
            assertTrue(coreB.onBye((byeMsg as LanMessage.Bye).packet.deviceId))
            assertFalse(coreB.peersSnapshot().containsKey("aaa"))

            // Unknown packet/version is ignored at the protocol boundary.
            assertNull(LanProtocol.decode("""{"v":99,"type":"bye","deviceId":"aaa"}"""))
        } finally {
            socketA.close()
            socketB.close()
        }
    }
}
