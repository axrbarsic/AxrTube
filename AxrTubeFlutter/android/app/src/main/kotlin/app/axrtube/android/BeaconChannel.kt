package app.axrtube.android

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.EventChannel
import java.net.Inet4Address
import java.util.UUID

/** Голос в домашней сети: объявляет порт приложения и называет адреса таких же приложений рядом. */
class BeaconChannel(context: Context) : EventChannel.StreamHandler {
    private val nsd = context.getSystemService(NsdManager::class.java)
    private val main = Handler(Looper.getMainLooper())
    private var talk: Talk? = null

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        talk?.end()
        talk = Talk(events).also { it.begin((arguments as Number).toInt()) }
    }

    override fun onCancel(arguments: Any?) {
        talk?.end()
        talk = null
    }

    /** От подписки до отписки. Система отвечает из своих потоков, поэтому всё переносим на главный. */
    private inner class Talk(private val events: EventChannel.EventSink) {
        // Имя случайное: ни телефон, ни человека оно не называет.
        private val name = UUID.randomUUID().toString()
        private val waiting = ArrayDeque<NsdServiceInfo>()
        private var isResolving = false
        private var isOver = false

        private val own = object : NsdManager.RegistrationListener {
            override fun onServiceRegistered(info: NsdServiceInfo) = Unit
            override fun onServiceUnregistered(info: NsdServiceInfo) = Unit
            override fun onRegistrationFailed(info: NsdServiceInfo, code: Int) = fail("Объявление не вышло: $code")
            override fun onUnregistrationFailed(info: NsdServiceInfo, code: Int) = Unit
        }
        private val search = object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(kind: String) = Unit
            override fun onDiscoveryStopped(kind: String) = Unit
            override fun onServiceLost(info: NsdServiceInfo) = Unit
            override fun onStopDiscoveryFailed(kind: String, code: Int) = Unit
            override fun onStartDiscoveryFailed(kind: String, code: Int) = fail("Поиск не начался: $code")
            override fun onServiceFound(info: NsdServiceInfo) = later {
                // «file-» — это передача файлов, у неё свой разговор.
                if (info.serviceName == name || info.serviceName.startsWith("file-")) return@later
                waiting += info
                resolve()
            }
        }

        fun begin(port: Int) = attempt {
            val info = NsdServiceInfo().apply {
                serviceName = name
                serviceType = KIND
                setPort(port)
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
            val host = info?.host as? Inet4Address
            if (host != null) events.success(mapOf("host" to host.hostAddress, "port" to info.port))
            resolve()
        }

        private fun fail(reason: String) = later { events.error("beacon", reason, null) }

        private fun later(work: () -> Unit) {
            main.post { if (!isOver) work() }
        }

        /** Служба соседства есть не на каждом телефоне, и без неё приложение работает как раньше. */
        private fun attempt(work: () -> Unit) = try {
            work()
        } catch (error: RuntimeException) {
            Log.w("AxrTube", "Соседство: $error")
            Unit
        }
    }

    private companion object {
        const val KIND = "_axrtube._tcp"
    }
}
