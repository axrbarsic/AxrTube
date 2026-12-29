package app.axrtube.android.torrent

import android.content.Context
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import java.net.Inet4Address
import java.net.Inet6Address

/**
 * Следит за сетью всё время, пока жив движок, даже без экрана. Система сама говорит, через что идёт интернет именно
 * нашего приложения: если VPN включён, но нас обходит, туннеля здесь не будет.
 */
class TorrentGate(context: Context, private val tell: (isOnWifi: Boolean, tunnel: List<String>) -> Unit) :
    ConnectivityManager.NetworkCallback() {
    private var able: Pair<Network, NetworkCapabilities>? = null
    private var link: Pair<Network, LinkProperties>? = null

    init {
        runCatching { context.getSystemService(ConnectivityManager::class.java).registerDefaultNetworkCallback(this) }
    }

    override fun onCapabilitiesChanged(network: Network, able: NetworkCapabilities) {
        this.able = network to able
        look()
    }

    override fun onLinkPropertiesChanged(network: Network, link: LinkProperties) {
        this.link = network to link
        look()
    }

    override fun onLost(network: Network) {
        able = null
        link = null
        look()
    }

    private fun look() {
        val (network, able) = able ?: return tell(true, emptyList())
        val link = link?.takeIf { it.first == network }?.second
        val isVpn = able.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
        tell(!able.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR), if (isVpn && link != null) addresses(link) else emptyList())
    }

    companion object {
        fun addresses(link: LinkProperties): List<String> = link.linkAddresses.map { it.address }
            .filter { it is Inet4Address || it is Inet6Address && !it.isLinkLocalAddress }
            .mapNotNull { it.hostAddress?.substringBefore('%') }

        /** Имя туннеля, через который сейчас идёт интернет приложения. */
        fun tunnel(context: Context): String? {
            val net = context.getSystemService(ConnectivityManager::class.java)
            val now = net.activeNetwork ?: return null
            if (net.getNetworkCapabilities(now)?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) != true) return null
            return net.getLinkProperties(now)?.interfaceName ?: "vpn"
        }
    }
}
