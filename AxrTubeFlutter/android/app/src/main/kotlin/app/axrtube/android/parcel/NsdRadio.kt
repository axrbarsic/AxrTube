package app.axrtube.android.parcel

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import java.net.Inet4Address

/** Объявление и поиск в домашней сети. Служба та же, что у соседей; от них отличает начало имени «file-». */
class NsdRadio(context: Context) : Radio {
    private val nsd = context.getSystemService(NsdManager::class.java)
    private val main = Handler(Looper.getMainLooper())
    private var talk: Talk? = null

    override fun start(me: String, name: String, tag: (String) -> String, port: Int, onPeers: (List<Peer>) -> Unit) {
        main.post { talk = Talk(me, tag, onPeers).also { it.begin(name, port) } }
    }

    override fun stop() {
        main.post {
            talk?.end()
            talk = null
        }
    }

    /** Система отвечает из своих потоков, поэтому всё переносим на главный. */
    private inner class Talk(private val me: String, private val tag: (String) -> String, private val onPeers: (List<Peer>) -> Unit) {
        private val waiting = ArrayDeque<NsdServiceInfo>()
        private val peers = mutableMapOf<String, Peer>()
        private var isResolving = false
        private var isOver = false

        private val own = object : NsdManager.RegistrationListener {
            override fun onServiceRegistered(info: NsdServiceInfo) = Unit
            override fun onServiceUnregistered(info: NsdServiceInfo) = Unit
            override fun onRegistrationFailed(info: NsdServiceInfo, code: Int) = warn("объявление не вышло: $code")
            override fun onUnregistrationFailed(info: NsdServiceInfo, code: Int) = Unit
        }
        private val search = object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(kind: String) = Unit
            override fun onDiscoveryStopped(kind: String) = Unit
            override fun onStopDiscoveryFailed(kind: String, code: Int) = Unit
            override fun onStartDiscoveryFailed(kind: String, code: Int) = warn("поиск не начался: $code")

            override fun onServiceLost(info: NsdServiceInfo) = later {
                if (peers.remove(info.serviceName.removePrefix(SIGN)) != null) onPeers(peers.values.toList())
            }

            override fun onServiceFound(info: NsdServiceInfo) = later {
                if (!info.serviceName.startsWith(SIGN) || info.serviceName == SIGN + me) return@later
                waiting += info
                resolve()
            }
        }

        fun begin(name: String, port: Int) = attempt {
            val info = NsdServiceInfo().apply {
                serviceName = SIGN + me
                serviceType = KIND
                setPort(port)
                // Ни имени человека, ни аккаунта в объявлении нет.
                setAttribute("k", name)
                setAttribute("t", tag(me))
            }
            nsd.registerService(info, NsdManager.PROTOCOL_DNS_SD, own)
            nsd.discoverServices(KIND, NsdManager.PROTOCOL_DNS_SD, search)
        }

        fun end() {
            isOver = true
            attempt { nsd.stopServiceDiscovery(search) }
            attempt { nsd.unregisterService(own) }
        }

        /** По одному: два вопроса сразу старые Android не понимают. */
        @Suppress("DEPRECATION")
        private fun resolve() {
            if (isResolving) return
            val next = waiting.removeFirstOrNull() ?: return
            isResolving = true
            nsd.resolveService(next, object : NsdManager.ResolveListener {
                override fun onResolveFailed(info: NsdServiceInfo, code: Int) = answered(null)
                override fun onServiceResolved(info: NsdServiceInfo) = answered(info)
            })
        }

        @Suppress("DEPRECATION")
        private fun answered(info: NsdServiceInfo?) = later {
            isResolving = false
            if (info != null) add(info)
            resolve()
        }

        @Suppress("DEPRECATION")
        private fun add(info: NsdServiceInfo) {
            val id = info.serviceName.removePrefix(SIGN)
            fun about(key: String) = info.attributes[key]?.let { String(it) }
            // Чужие аккаунты тоже могут быть рядом.
            if (about("t") != tag(id)) return
            val hosts = if (Build.VERSION.SDK_INT >= 34) info.hostAddresses else listOfNotNull(info.host)
            peers[id] = Peer(id, about("k") ?: "Устройство", hosts.sortedBy { it !is Inet4Address }, info.port)
            onPeers(peers.values.toList())
        }

        private fun later(work: () -> Unit) {
            main.post { if (!isOver) work() }
        }

        /** Служба соседства есть не на каждом телефоне, и без неё приложение работает как раньше. */
        private fun attempt(work: () -> Unit) = try {
            work()
        } catch (error: RuntimeException) {
            warn("$error")
        }
    }

    private fun warn(text: String) {
        Log.w("AxrTube", "Передача файлов: $text")
    }

    private companion object {
        const val KIND = "_axrtube._tcp"
        const val SIGN = "file-"
    }
}
