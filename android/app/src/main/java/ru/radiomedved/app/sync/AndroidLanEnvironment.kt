package ru.radiomedved.app.sync

import android.content.Context
import android.net.ConnectivityManager
import android.net.LinkAddress
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import java.net.Inet4Address
import java.net.MulticastSocket
import java.net.NetworkInterface
import java.util.Collections

/** Result of probing Android connectivity for the physical LAN transport. */
data class AndroidLanSnapshot(
    val network: Network?,
    val addresses: List<String>,
    val broadcastAddresses: List<String>,
    val preferredInterfaceNames: Set<String>,
)

/**
 * Android transport probing: selects a non-VPN physical Wi-Fi/Ethernet network via
 * ConnectivityManager, binds the UDP socket to it, collects local IPv4/broadcast
 * addresses from LinkProperties + NetworkInterface, and exposes preferred
 * interface names for multicast joins.
 */
object AndroidLanEnvironment {
    @Suppress("DEPRECATION")
    fun snapshot(context: Context): AndroidLanSnapshot {
        val cm = runCatching {
            context.applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
        }.getOrNull()

        val entries = ArrayList<Pair<Network, LanNetworkDescriptor>>()
        if (cm != null) {
            val activeNetwork = runCatching { cm.activeNetwork }.getOrNull()
            val allNetworks = runCatching { cm.allNetworks?.toList().orEmpty() }.getOrDefault(emptyList())
            for (network in allNetworks) {
                val caps = runCatching { cm.getNetworkCapabilities(network) }.getOrNull() ?: continue
                val linkProperties = runCatching { cm.getLinkProperties(network) }.getOrNull()
                val hasWifi = runCatching { caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) }.getOrDefault(false)
                val hasEthernet = runCatching {
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
                }.getOrDefault(false)
                val isVpn = runCatching {
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN) ||
                        !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
                }.getOrDefault(false)
                val addresses = ArrayList<String>()
                val broadcasts = ArrayList<String>()
                collectFromLinkProperties(linkProperties, isVpn, addresses, broadcasts)
                val interfaceName = runCatching { linkProperties?.interfaceName }.getOrNull()
                    ?.trim()
                    ?.takeIf { it.isNotEmpty() }
                entries += network to LanNetworkDescriptor(
                    networkId = runCatching { network.toString() }.getOrDefault(""),
                    interfaceName = interfaceName,
                    hasWifi = hasWifi,
                    hasEthernet = hasEthernet,
                    isVpn = isVpn,
                    isActive = network == activeNetwork,
                    addresses = LanEnvironment.normalizeAddresses(addresses),
                    broadcastAddresses = LanEnvironment.normalizeBroadcastTargets(broadcasts),
                )
            }
        }

        val descriptors = entries.map { it.second }
        val selected = LanEnvironment.selectPhysicalNetwork(descriptors)
        val selectedNetwork = if (selected == null) {
            null
        } else {
            entries.firstOrNull { it.second === selected }?.first
        }
        val physicalDescriptors = descriptors.filter {
            !it.isVpn && (it.hasWifi || it.hasEthernet)
        }
        val preferredNames = physicalDescriptors.mapNotNull { it.interfaceName }.toSet()

        val addresses = ArrayList<String>()
        val broadcasts = ArrayList<String>()
        physicalDescriptors.forEach { descriptor ->
            addresses += descriptor.addresses
            broadcasts += descriptor.broadcastAddresses
        }
        collectFromInterfaces(preferredNames, addresses, broadcasts)

        return AndroidLanSnapshot(
            network = selectedNetwork,
            addresses = LanEnvironment.normalizeAddresses(addresses),
            broadcastAddresses = LanEnvironment.normalizeBroadcastTargets(broadcasts),
            preferredInterfaceNames = preferredNames,
        )
    }

    fun bindSocketToNetwork(socket: MulticastSocket, network: Network?): Boolean {
        if (network == null) return false
        return runCatching { network.bindSocket(socket) }.isSuccess
    }

    private fun collectFromLinkProperties(
        linkProperties: LinkProperties?,
        isVpn: Boolean,
        addresses: MutableList<String>,
        broadcasts: MutableList<String>,
    ) {
        if (linkProperties == null || isVpn) return
        val linkAddresses = runCatching { linkProperties.linkAddresses }.getOrNull().orEmpty()
        for (linkAddress in linkAddresses) {
            collectLinkAddress(linkAddress, addresses, broadcasts)
        }
    }

    private fun collectLinkAddress(
        linkAddress: LinkAddress,
        addresses: MutableList<String>,
        broadcasts: MutableList<String>,
    ) {
        val inet = linkAddress.address as? Inet4Address ?: return
        val host = LanEnvironment.parseIpv4(inet.hostAddress) ?: return
        if (LanEnvironment.isAdvertisableIpv4(host)) addresses += host
        val iface = runCatching { NetworkInterface.getByInetAddress(inet) }.getOrNull()
        val ifaceBroadcast = runCatching {
            iface?.interfaceAddresses
                ?.firstOrNull { it.address == inet }
                ?.broadcast
                ?.hostAddress
        }.getOrNull()
        val broadcast = LanEnvironment.parseIpv4(ifaceBroadcast)
            ?: LanEnvironment.directedBroadcast(host, linkAddress.prefixLength)
        if (broadcast != null) broadcasts += broadcast
    }

    private fun collectFromInterfaces(
        preferredNames: Set<String>,
        addresses: MutableList<String>,
        broadcasts: MutableList<String>,
    ) {
        val interfaces = runCatching {
            NetworkInterface.getNetworkInterfaces()?.let { Collections.list(it) }.orEmpty()
        }.getOrDefault(emptyList())
        for (iface in interfaces) {
            val name = runCatching { iface.name }.getOrNull() ?: continue
            if (LanEnvironment.isLikelyVpnInterface(name)) continue
            if (preferredNames.isNotEmpty() && name !in preferredNames) continue
            val isUp = runCatching { iface.isUp }.getOrDefault(false)
            if (!isUp) continue
            val isLoopback = runCatching { iface.isLoopback }.getOrDefault(false)
            if (isLoopback) continue
            val interfaceAddresses = runCatching { iface.interfaceAddresses }.getOrNull().orEmpty()
            for (interfaceAddress in interfaceAddresses) {
                val inet = interfaceAddress.address as? Inet4Address ?: continue
                val host = LanEnvironment.parseIpv4(inet.hostAddress) ?: continue
                if (LanEnvironment.isAdvertisableIpv4(host)) addresses += host
                val broadcast = LanEnvironment.parseIpv4(interfaceAddress.broadcast?.hostAddress)
                if (broadcast != null) broadcasts += broadcast
            }
        }
    }
}
