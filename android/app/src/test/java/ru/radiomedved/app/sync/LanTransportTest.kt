package ru.radiomedved.app.sync

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress

class LanTransportTest {
    private fun samplePacket(
        deviceId: String = "peer-a",
        rev: Long = 3L,
        addresses: List<String> = emptyList(),
        listenPort: Int = LAN_PORT,
    ): LanStatePacket = LanStatePacket(
        v = 2,
        type = "state",
        deviceId = deviceId,
        deviceName = "Android · Test",
        platform = "android",
        rev = rev,
        sentAt = rev * 1000L,
        activeDeviceId = null,
        volume = 0.5f,
        muted = false,
        playback = LanPlayback(station = "medved", quality = "320", playing = true),
        equalizer = LanEqualizer(),
        nowPlaying = null,
        addresses = addresses,
        listenPort = listenPort,
    )

    @Test
    fun stateRoundTripsAddressesAndListenPortWithV2() {
        val original = samplePacket(
            addresses = listOf("192.168.1.20", "10.0.0.5"),
            listenPort = 49000,
        )
        val json = LanProtocol.encodeState(original)
        assertTrue(json.contains("\"v\":2"))
        assertTrue(json.contains("\"addresses\":[\"192.168.1.20\",\"10.0.0.5\"]"))
        assertTrue(json.contains("\"listenPort\":49000"))
        val decoded = LanProtocol.decode(json)
        assertTrue(decoded is LanMessage.State)
        val packet = (decoded as LanMessage.State).packet
        assertEquals(2, packet.v)
        assertEquals(listOf("192.168.1.20", "10.0.0.5"), packet.addresses)
        assertEquals(49000, packet.listenPort)
        assertEquals(original.volume, packet.volume, 0f)
        assertEquals(original.playback, packet.playback)
    }

    @Test
    fun addressesFilterUnusableValuesDedupeAndCapAtEight() {
        val normalized = LanProtocol.normalizeAddresses(
            listOf(
                "127.0.0.1",
                "127.10.20.30",
                "0.0.0.0",
                "224.0.0.1",
                "239.255.77.77",
                "255.255.255.255",
                "192.168.1.10",
                "192.168.1.10",
                "not-an-ip",
                "192.168.1.999",
                "192.168.1",
                "192.168.1.2.3",
                "10.0.0.1",
                "172.16.0.5",
                "192.168.2.3",
                "192.168.2.4",
                "192.168.2.5",
                "192.168.2.6",
                "192.168.2.7",
                "192.168.2.8",
                "192.168.2.9",
            ),
        )
        assertEquals(
            listOf(
                "192.168.1.10",
                "10.0.0.1",
                "172.16.0.5",
                "192.168.2.3",
                "192.168.2.4",
                "192.168.2.5",
                "192.168.2.6",
                "192.168.2.7",
            ),
            normalized,
        )
        assertEquals(8, normalized.size)
        assertEquals("192.168.1.5", LanEnvironment.parseIpv4(" 192.168.001.005 "))
        assertNull(LanEnvironment.parseIpv4("256.0.0.1"))
        assertNull(LanEnvironment.parseIpv4("1.2.3.-4"))
    }

    @Test
    fun missingOrInvalidMetadataNormalizesToDefaults() {
        val cases = listOf(
            """{"v":2,"type":"state","deviceId":"old","deviceName":"Old","platform":"windows","rev":3}""",
            """{"v":2,"type":"state","deviceId":"old","deviceName":"Old","platform":"windows","rev":3,"addresses":null,"listenPort":null}""",
            """{"v":2,"type":"state","deviceId":"old","deviceName":"Old","platform":"windows","rev":3,"addresses":"192.168.1.5","listenPort":"49000"}""",
            """{"v":2,"type":"state","deviceId":"old","deviceName":"Old","platform":"windows","rev":3,"addresses":["127.0.0.1",4,null,"10.0.0.4"],"listenPort":"bad"}""",
            """{"v":2,"type":"state","deviceId":"old","deviceName":"Old","platform":"windows","rev":3,"listenPort":0}""",
            """{"v":2,"type":"state","deviceId":"old","deviceName":"Old","platform":"windows","rev":3,"listenPort":70000}""",
            """{"v":2,"type":"state","deviceId":"old","deviceName":"Old","platform":"windows","rev":3,"listenPort":-1}""",
            """{"v":2,"type":"state","deviceId":"old","deviceName":"Old","platform":"windows","rev":3,"listenPort":47820.5}""",
        )
        for (json in cases) {
            val decoded = LanProtocol.decode(json)
            assertNotNull(json, decoded)
            val packet = (decoded as LanMessage.State).packet
            assertEquals(LAN_PORT, packet.listenPort)
            assertTrue(packet.addresses.none { it == "127.0.0.1" || it == "4" })
        }
        val withAddresses = (LanProtocol.decode(cases[3]) as LanMessage.State).packet
        assertEquals(listOf("10.0.0.4"), withAddresses.addresses)
    }

    @Test
    fun oldV2PacketsWithoutNewFieldsStillDecodeAndReencodeAsV2() {
        val old = """{"v":2,"type":"state","deviceId":"legacy","deviceName":"Legacy Peer","platform":"linux","rev":7,"sentAt":123,"activeDeviceId":null,"volume":0.6,"muted":true,"playback":{"station":"medved","quality":"128","playing":false},"equalizer":{"enabled":false,"gains":[0,0,0,0,0,0,0,0,0,0],"preampDb":0,"preset":"Flat"},"nowPlaying":{"title":"T","artist":"A"}}"""
        val decoded = LanProtocol.decode(old)
        assertTrue(decoded is LanMessage.State)
        val packet = (decoded as LanMessage.State).packet
        assertEquals("legacy", packet.deviceId)
        assertEquals(emptyList<String>(), packet.addresses)
        assertEquals(LAN_PORT, packet.listenPort)
        assertEquals(0.6f, packet.volume, 0f)
        assertTrue(packet.muted)
        assertEquals(LanPlayback("medved", "128", false), packet.playback)
        val core = LanSyncCore("self", "Self", "android", nowMs = 0L)
        val result = core.onState(
            packet,
            LanSyncPayload(
                volume = 0.1f,
                muted = false,
                playback = null,
                equalizer = LanEqualizer(),
                activeDeviceId = null,
            ),
            nowMs = 10L,
        )
        assertTrue(result.accepted)
        assertTrue(result.payloadChanged)
        val reencoded = LanProtocol.encodeState(packet)
        assertTrue(reencoded.contains("\"v\":2"))
        assertTrue(reencoded.contains("\"addresses\":[]"))
        assertTrue(reencoded.contains("\"listenPort\":47820"))
    }

    @Test
    fun transportMetadataIsExcludedFromPayloadEqualityAndDirtyLogic() {
        val base = samplePacket(deviceId = "peer-a", rev = 2, addresses = emptyList(), listenPort = LAN_PORT)
        val annotated = base.copy(addresses = listOf("192.168.1.50"), listenPort = 50000)
        assertEquals(base.syncPayload(), annotated.syncPayload())
        assertTrue(base.syncPayload().matches(annotated.syncPayload()))

        val core = LanSyncCore("self", "Self", "android", nowMs = 0L)
        val localPayload = annotated.syncPayload()
        val firstHello = core.onState(
            annotated.copy(deviceId = "peer-b", rev = 1, addresses = emptyList(), listenPort = 47820),
            localPayload,
            nowMs = 50L,
        )
        assertTrue(firstHello.accepted)
        assertTrue(firstHello.isNewPeer)
        val acceptedSamePayload = core.onState(
            annotated.copy(deviceId = "peer-b", rev = 5, addresses = listOf("10.0.0.9"), listenPort = 47821),
            localPayload,
            nowMs = 100L,
        )
        assertTrue(acceptedSamePayload.accepted)
        assertFalse(acceptedSamePayload.payloadChanged)
        assertFalse(acceptedSamePayload.isNewPeer)
        assertFalse(acceptedSamePayload.shouldSendOwnState)

        val staleDifferentMetadata = base.copy(
            deviceId = "peer-b",
            rev = 4,
            addresses = listOf("10.0.0.10"),
            listenPort = 47822,
        )
        val rejected = core.onState(staleDifferentMetadata, localPayload, 200L)
        assertFalse(rejected.accepted)
        assertFalse(rejected.payloadChanged)
        assertFalse(rejected.shouldSendOwnState)

        // Real payload differences still trigger dirty responses.
        val staleDifferentPayload = staleDifferentMetadata.copy(
            volume = 0.9f,
            addresses = listOf("10.0.0.10"),
            listenPort = 47822,
        )
        val rejectedChanged = core.onState(staleDifferentPayload, localPayload, 300L)
        assertFalse(rejectedChanged.accepted)
        assertTrue(rejectedChanged.payloadChanged.not())
        assertTrue(rejectedChanged.shouldSendOwnState)
    }

    @Test
    fun endpointValidationAndLearningHelpers() {
        assertEquals(LanEndpoint("192.168.1.5", 47820), LanEnvironment.lanEndpointOrNull("192.168.1.5", 47820))
        assertNull(LanEnvironment.lanEndpointOrNull("bad", 47820))
        assertNull(LanEnvironment.lanEndpointOrNull("192.168.1.5", 0))
        assertNull(LanEnvironment.lanEndpointOrNull("192.168.1.5", 65536))
        assertNull(LanEnvironment.lanEndpointOrNull("0.0.0.0", 47820))
        assertNull(LanEnvironment.lanEndpointOrNull("239.1.1.1", 47820))
        assertNull(LanEnvironment.lanEndpointOrNull("255.255.255.255", 47820))
        assertEquals(LanEndpoint("127.0.0.1", 5000), LanEnvironment.lanEndpointOrNull("127.0.0.1", 5000))

        val packet = samplePacket(addresses = listOf("192.168.1.9", "127.0.0.1", "192.168.1.9"), listenPort = 49000)
        val learned = LanEnvironment.endpointsFromState(LanEndpoint("192.168.1.5", 50000), packet)
        assertEquals(
            listOf(LanEndpoint("192.168.1.5", 50000), LanEndpoint("192.168.1.9", 49000)),
            learned,
        )
        val merged = LanEnvironment.mergeEndpoints(
            existing = listOf(LanEndpoint("192.168.1.20", 47820), LanEndpoint("192.168.1.21", 47820)),
            incoming = listOf(LanEndpoint("192.168.1.5", 50000)),
            limit = 2,
        )
        assertEquals(
            listOf(LanEndpoint("192.168.1.5", 50000), LanEndpoint("192.168.1.20", 47820)),
            merged,
        )
        val targets = LanEnvironment.unicastTargets(
            nsdEndpoints = listOf(LanEndpoint("192.168.1.30", 47820), LanEndpoint("192.168.1.30", 47820)),
            knownPeers = listOf(
                LanKnownPeer(
                    deviceId = "p1",
                    endpoints = listOf(
                        LanEndpoint("192.168.1.31", 47820),
                        LanEndpoint("192.168.1.32", 50001),
                    ),
                    lastSeenMs = 100L,
                ),
            ),
            excludeAddresses = setOf("192.168.1.32"),
        )
        assertEquals(
            listOf(LanEndpoint("192.168.1.30", 47820), LanEndpoint("192.168.1.31", 47820)),
            targets,
        )
    }

    @Test
    fun physicalNetworkSelectionAndMulticastInterfacesSkipVpn() {
        val vpn = LanNetworkDescriptor(
            networkId = "vpn",
            interfaceName = "tun0",
            hasWifi = true,
            isVpn = true,
            isActive = true,
            addresses = listOf("10.8.0.2"),
        )
        val wifi = LanNetworkDescriptor(
            networkId = "wifi",
            interfaceName = "wlan0",
            hasWifi = true,
            isActive = false,
            addresses = listOf("192.168.1.20"),
            broadcastAddresses = listOf("192.168.1.255"),
        )
        val ethernet = LanNetworkDescriptor(
            networkId = "eth",
            interfaceName = "eth0",
            hasEthernet = true,
            isActive = false,
            addresses = listOf("192.168.2.20"),
            broadcastAddresses = listOf("192.168.2.255"),
        )
        assertEquals("wifi", LanEnvironment.selectPhysicalNetwork(listOf(vpn, ethernet, wifi))?.networkId)
        assertEquals("eth", LanEnvironment.selectPhysicalNetwork(listOf(vpn, ethernet))?.networkId)
        assertNull(LanEnvironment.selectPhysicalNetwork(listOf(vpn)))

        val interfaces = listOf(
            LanInterfaceDescriptor("tun0"),
            LanInterfaceDescriptor("ppp0"),
            LanInterfaceDescriptor("wg0"),
            LanInterfaceDescriptor("ipsec0"),
            LanInterfaceDescriptor("lo", isLoopback = true),
            LanInterfaceDescriptor("rmnet0", supportsMulticast = false),
            LanInterfaceDescriptor("eth0"),
            LanInterfaceDescriptor("wlan0"),
        )
        val ordered = LanEnvironment.selectMulticastInterfaces(
            interfaces,
            preferredNames = setOf("wlan0"),
        )
        assertEquals(listOf("wlan0", "eth0"), ordered.map { it.name })
        assertEquals(
            listOf("eth0", "wlan0"),
            LanEnvironment.selectMulticastInterfaces(interfaces).map { it.name },
        )

        assertEquals("192.168.1.255", LanEnvironment.directedBroadcast("192.168.1.42", 24))
        assertEquals("10.0.255.255", LanEnvironment.directedBroadcast("10.0.5.9", 16))
        assertNull(LanEnvironment.directedBroadcast("192.168.1.42", 32))
        assertNull(LanEnvironment.directedBroadcast("192.168.1.42", 31))
        assertNull(LanEnvironment.directedBroadcast("bad", 24))
    }

    @Test
    fun knownPeersStorePersistsBoundedPeersAndPrunesOldEntries() {
        var clock = 1_000L
        val store = KnownLanPeersStore(
            selfDeviceId = "self",
            clock = { clock },
        )
        assertTrue(
            store.upsert(
                "peer-a",
                "Android · A",
                listOf(LanEndpoint("192.168.1.5", 47820)),
                nowMs = 1_000L,
            ),
        )
        // Same endpoints within the persistence refresh interval do not write again.
        assertFalse(
            store.upsert(
                "peer-a",
                "Android · A",
                listOf(LanEndpoint("192.168.1.5", 47820)),
                nowMs = 2_000L,
            ),
        )
        // After the refresh interval the heartbeat refreshes lastSeen on disk.
        assertTrue(
            store.upsert(
                "peer-a",
                "Android · A",
                listOf(LanEndpoint("192.168.1.5", 47820)),
                nowMs = 31_000L,
            ),
        )
        // New endpoints persist immediately and are bounded per peer.
        assertTrue(
            store.upsert(
                "peer-a",
                "Android · A",
                listOf(LanEndpoint("192.168.1.6", 49000)),
                nowMs = 32_000L,
            ),
        )
        val peer = store.snapshot().single()
        assertEquals("peer-a", peer.deviceId)
        assertEquals(32_000L, peer.lastSeenMs)
        assertTrue(peer.endpoints.contains(LanEndpoint("192.168.1.6", 49000)))
        assertTrue(peer.endpoints.contains(LanEndpoint("192.168.1.5", 47820)))
        assertTrue(peer.endpoints.size <= LAN_MAX_ENDPOINTS_PER_PEER)

        val encoded = LanKnownPeersCodec.encode(store.snapshot())
        val decoded = LanKnownPeersCodec.decode(encoded)
        assertEquals(store.snapshot(), decoded)
        assertEquals(emptyList<LanKnownPeer>(), LanKnownPeersCodec.decode("not-json"))

        // Persist cap: 20 peers -> only the 16 newest remain.
        val many = KnownLanPeersStore(selfDeviceId = "self", clock = { 0L })
        for (index in 0 until 20) {
            many.upsert(
                "peer-$index",
                "Peer $index",
                listOf(LanEndpoint("192.168.1.${index + 10}", 47820)),
                nowMs = 1_000L + index * 10L,
            )
        }
        val bounded = many.snapshot()
        assertEquals(LAN_MAX_KNOWN_PEERS, bounded.size)
        assertFalse(bounded.any { it.deviceId == "peer-0" })
        assertTrue(bounded.any { it.deviceId == "peer-19" })

        // Remove on bye.
        assertTrue(store.remove("peer-a"))
        assertTrue(store.snapshot().isEmpty())
        assertFalse(store.remove("peer-a"))

        // Old entries are pruned after the max age.
        val oldClock = 100_000L
        val aging = KnownLanPeersStore(selfDeviceId = "self", clock = { oldClock })
        aging.upsert(
            "old-peer",
            "Old",
            listOf(LanEndpoint("192.168.1.44", 47820)),
            nowMs = oldClock,
        )
        assertEquals(1, aging.snapshot().size)
        val reloaded = KnownLanPeersStore(
            initial = aging.snapshot(),
            selfDeviceId = "self",
            clock = { oldClock + LAN_KNOWN_PEER_MAX_AGE_MS + 1L },
        )
        assertTrue(reloaded.snapshot().isEmpty())
        assertTrue(
            LanEnvironment.normalizeKnownPeers(
                aging.snapshot(),
                "self",
                oldClock + LAN_KNOWN_PEER_MAX_AGE_MS + 1L,
            ).isEmpty(),
        )
    }

    @Test
    fun loopbackDirectUnicastCarriesAdvertisedEndpointFields() {
        val server = DatagramSocket(0, InetAddress.getByName("127.0.0.1"))
        val client = DatagramSocket(0, InetAddress.getByName("127.0.0.1"))
        server.soTimeout = 1_500
        try {
            val serverEndpoint = LanEnvironment.lanEndpointOrNull("127.0.0.1", server.localPort)
            assertNotNull(serverEndpoint)
            val packet = samplePacket(
                deviceId = "peer-loop",
                addresses = listOf("192.168.1.77"),
                listenPort = 47820,
            )
            val bytes = LanProtocol.encodeState(packet).toByteArray(Charsets.UTF_8)
            client.send(
                DatagramPacket(
                    bytes,
                    bytes.size,
                    InetAddress.getByName(serverEndpoint!!.host),
                    serverEndpoint.port,
                ),
            )
            val buffer = ByteArray(2048)
            val datagram = DatagramPacket(buffer, buffer.size)
            server.receive(datagram)
            val sender = LanEnvironment.lanEndpointOrNull(
                datagram.address?.hostAddress,
                datagram.port,
            )
            assertNotNull(sender)
            val raw = String(datagram.data, datagram.offset, datagram.length, Charsets.UTF_8)
            val decoded = LanProtocol.decode(raw)
            assertTrue(decoded is LanMessage.State)
            val received = (decoded as LanMessage.State).packet
            assertEquals(2, received.v)
            assertEquals(listOf("192.168.1.77"), received.addresses)
            assertEquals(47820, received.listenPort)
            val learned = LanEnvironment.endpointsFromState(sender, received)
            assertTrue(learned.contains(LanEndpoint("127.0.0.1", client.localPort)))
            assertTrue(learned.contains(LanEndpoint("192.168.1.77", 47820)))
        } finally {
            server.close()
            client.close()
        }
    }
}
