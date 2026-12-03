package com.quizradar.app.core

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Build
import java.net.Inet4Address
import java.net.NetworkInterface
import java.nio.charset.StandardCharsets
import java.util.Base64
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean

data class DiscoveredLanPeer(
    val serviceName: String,
    val displayName: String,
    val host: String,
    val port: Int,
    val fingerprintB64Url: String,
)

/**
 * Ephemeral mDNS/NSD discovery (`_quizradar._tcp.`) helper for Wi-Fi Sync
 * ([ADR-0005](docs/adr/0005-mobile-lan-nsd-and-nfc-sync.md)).
 *
 * Security invariant: TXT attributes advertise ONLY non-secret public metadata
 * (`v=1`, 32-byte cert `fp`, `name`). Auth tokens and 6-digit PINs are NEVER placed
 * on mDNS — peers authenticate with the host's on-screen PIN over pinned TLS.
 */
object LanNsdManager {
    const val SERVICE_TYPE = "_quizradar._tcp."

    fun registerHost(
        context: Context,
        port: Int,
        fingerprintB64Url: String,
        deviceLabel: String = Build.MODEL?.takeIf { it.isNotBlank() } ?: "Android Device",
    ): AutoCloseable {
        val nsd =
            context.applicationContext.getSystemService(Context.NSD_SERVICE) as? NsdManager
                ?: return AutoCloseable {}
        val cleanName =
            deviceLabel
                .replace(Regex("[^A-Za-z0-9 _-]"), "")
                .trim()
                .ifBlank { "QuizRadar" }
                .take(24)
        val info =
            NsdServiceInfo().apply {
                serviceName = "QuizRadar-${cleanName.take(12)}-${port % 10000}"
                serviceType = SERVICE_TYPE
                setPort(port)
                setAttribute("v", "1")
                setAttribute("fp", fingerprintB64Url)
                setAttribute("name", cleanName)
            }
        val registered = AtomicBoolean(false)
        val closed = AtomicBoolean(false)
        val listener =
            object : NsdManager.RegistrationListener {
                override fun onServiceRegistered(serviceInfo: NsdServiceInfo) {
                    if (closed.get()) {
                        try {
                            nsd.unregisterService(this)
                        } catch (_: Exception) {
                        }
                        return
                    }
                    registered.set(true)
                }

                override fun onRegistrationFailed(
                    serviceInfo: NsdServiceInfo,
                    errorCode: Int,
                ) {
                    registered.set(false)
                }

                override fun onServiceUnregistered(serviceInfo: NsdServiceInfo) {
                    registered.set(false)
                }

                override fun onUnregistrationFailed(
                    serviceInfo: NsdServiceInfo,
                    errorCode: Int,
                ) {
                    registered.set(false)
                }
            }
        try {
            nsd.registerService(info, NsdManager.PROTOCOL_DNS_SD, listener)
        } catch (_: Exception) {
            return AutoCloseable {}
        }
        return AutoCloseable {
            closed.set(true)
            if (registered.compareAndSet(true, false)) {
                try {
                    nsd.unregisterService(listener)
                } catch (_: Exception) {
                }
            }
        }
    }

    fun startDiscovery(
        context: Context,
        excludeFingerprint: String? = null,
        onPeersChanged: (List<DiscoveredLanPeer>) -> Unit,
    ): AutoCloseable {
        val nsd =
            context.applicationContext.getSystemService(Context.NSD_SERVICE) as? NsdManager
                ?: return AutoCloseable {}
        val peers = ConcurrentHashMap<String, DiscoveredLanPeer>()
        val emitSnapshot = {
            onPeersChanged(peers.values.sortedBy { it.displayName.lowercase() })
        }

        val discoveryListener =
            object : NsdManager.DiscoveryListener {
                override fun onDiscoveryStarted(regType: String) {}

                override fun onServiceFound(serviceInfo: NsdServiceInfo) {
                    if (!serviceInfo.serviceType.contains("_quizradar._tcp")) return
                    @Suppress("DEPRECATION")
                    try {
                        nsd.resolveService(
                            serviceInfo,
                            object : NsdManager.ResolveListener {
                                override fun onResolveFailed(
                                    info: NsdServiceInfo,
                                    errorCode: Int,
                                ) {}

                                override fun onServiceResolved(resolved: NsdServiceInfo) {
                                    val peer = toDiscoveredPeer(resolved) ?: return
                                    if (excludeFingerprint != null && peer.fingerprintB64Url == excludeFingerprint) {
                                        return
                                    }
                                    peers[peer.serviceName] = peer
                                    emitSnapshot()
                                }
                            },
                        )
                    } catch (_: Exception) {
                    }
                }

                override fun onServiceLost(serviceInfo: NsdServiceInfo) {
                    if (peers.remove(serviceInfo.serviceName) != null) {
                        emitSnapshot()
                    }
                }

                override fun onDiscoveryStopped(serviceType: String) {}

                override fun onStartDiscoveryFailed(
                    serviceType: String,
                    errorCode: Int,
                ) {
                    try {
                        nsd.stopServiceDiscovery(this)
                    } catch (_: Exception) {
                    }
                }

                override fun onStopDiscoveryFailed(
                    serviceType: String,
                    errorCode: Int,
                ) {}
            }

        try {
            nsd.discoverServices(SERVICE_TYPE, NsdManager.PROTOCOL_DNS_SD, discoveryListener)
        } catch (_: Exception) {
            return AutoCloseable {}
        }

        return AutoCloseable {
            peers.clear()
            emitSnapshot()
            try {
                nsd.stopServiceDiscovery(discoveryListener)
            } catch (_: Exception) {
            }
        }
    }

    internal fun toDiscoveredPeer(resolved: NsdServiceInfo): DiscoveredLanPeer? {
        @Suppress("DEPRECATION")
        val addr = resolved.host as? Inet4Address ?: return null
        if (!isPrivateOrLinkLocalIpv4(addr)) return null
        val port = resolved.port
        if (port < 1024) return null

        val attrs = resolved.attributes
        val fpBytes = attrs["fp"] ?: return null
        val fp = String(fpBytes, StandardCharsets.UTF_8).trim()
        val decodedFp =
            try {
                Base64.getUrlDecoder().decode(fp)
            } catch (_: Exception) {
                return null
            }
        if (decodedFp.size != 32) return null

        val version = attrs["v"]?.let { String(it, StandardCharsets.UTF_8).trim() } ?: "1"
        if (version != "1") return null

        val displayName =
            attrs["name"]
                ?.let { String(it, StandardCharsets.UTF_8).trim() }
                ?.takeIf { it.isNotEmpty() }
                ?: resolved.serviceName
        return DiscoveredLanPeer(
            serviceName = resolved.serviceName,
            displayName = displayName,
            host = addr.hostAddress ?: return null,
            port = port,
            fingerprintB64Url = fp,
        )
    }

    fun detectDevicePrivateIpv4(): String? {
        val candidates = mutableListOf<Pair<Int, String>>()
        try {
            val interfaces = NetworkInterface.getNetworkInterfaces() ?: return null
            while (interfaces.hasMoreElements()) {
                val iface = interfaces.nextElement()
                if (!iface.isUp || iface.isLoopback) continue
                val ifaceName = iface.name.orEmpty().lowercase()
                val priority =
                    when {
                        ifaceName.startsWith("wlan") || ifaceName.startsWith("ap") -> 0
                        ifaceName.startsWith("eth") || ifaceName.startsWith("rndis") -> 1
                        else -> 2
                    }
                val addrs = iface.inetAddresses
                while (addrs.hasMoreElements()) {
                    val addr = addrs.nextElement() as? Inet4Address ?: continue
                    val ip = addr.hostAddress ?: continue
                    if (!addr.isLoopbackAddress && isPrivateOrLinkLocalIpv4(addr)) {
                        candidates.add(priority to ip)
                    }
                }
            }
        } catch (_: Exception) {
            return null
        }
        return candidates.minByOrNull { it.first }?.second
    }

    private fun isPrivateOrLinkLocalIpv4(addr: Inet4Address): Boolean =
        addr.isSiteLocalAddress || addr.isLinkLocalAddress || addr.isLoopbackAddress
}
