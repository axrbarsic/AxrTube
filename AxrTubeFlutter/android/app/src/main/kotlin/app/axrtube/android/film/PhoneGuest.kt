package app.axrtube.android.film

import android.annotation.SuppressLint
import android.content.Context
import android.net.wifi.p2p.WifiP2pConfig
import android.net.wifi.p2p.WifiP2pGroup
import android.net.wifi.p2p.WifiP2pManager
import android.os.Handler
import android.os.Looper
import androidx.annotation.RequiresApi
import java.net.Inet4Address
import java.net.InetAddress
import java.net.NetworkInterface

/** Телефон входит в сеть телевизора по имени и паролю: без поиска и вопросов. Обычный Wi-Fi остаётся. */
@SuppressLint("MissingPermission")
@RequiresApi(33)
class PhoneGuest(private val context: Context) {
    class Place(val address: InetAddress, val frequency: Int)

    private val clock = Handler(Looper.getMainLooper())
    private val manager = context.getSystemService(WifiP2pManager::class.java)
    private var channel: WifiP2pManager.Channel? = null
    private var isIn = false

    /** Если телефон уже там, отвечает сразу. */
    fun join(name: String, secret: String, frequency: Int, done: (Place?, String?) -> Unit) {
        val manager = manager ?: return done(null, "телефон не умеет Wi-Fi Direct")
        val channel = channel ?: manager.initialize(context, Looper.getMainLooper()) { channel = null }
            ?: return done(null, "Wi-Fi Direct не открылся")
        this.channel = channel
        attempt(done) {
            manager.requestGroupInfo(channel) { group ->
                val place = group?.let { place(it, name) }
                when {
                    place != null -> done(place, null)
                    // Телефон остался в другой такой сети: из двух сразу не бывает.
                    group != null -> leave { attempt(done) { enter(channel, name, secret, frequency, done) } }
                    else -> attempt(done) { enter(channel, name, secret, frequency, done) }
                }
            }
        }
    }

    private fun enter(
        channel: WifiP2pManager.Channel, name: String, secret: String, frequency: Int, done: (Place?, String?) -> Unit,
    ) {
        val config = WifiP2pConfig.Builder().setNetworkName(name).setPassphrase(secret)
        // Канал роутера: на нём обоим не надо прыгать между двумя сетями.
        if (frequency > 0) config.setGroupOperatingFrequency(frequency)
        fun again(reason: String) =
            if (frequency > 0) leave { attempt(done) { enter(channel, name, secret, 0, done) } } else done(null, reason)
        manager?.connect(channel, config.build(), object : WifiP2pManager.ActionListener {
            override fun onSuccess() = wait(channel, name, System.nanoTime()) { place ->
                if (place != null) {
                    isIn = true
                    done(place, null)
                } else {
                    again("телефон не вошёл в сеть телевизора: поднесите его ближе")
                }
            }

            override fun onFailure(reason: Int) = again("телефон не вошёл в сеть телевизора: $reason")
        })
    }

    private fun wait(channel: WifiP2pManager.Channel, name: String, since: Long, done: (Place?) -> Unit) {
        manager?.requestGroupInfo(channel) { group ->
            val place = group?.let { place(it, name) }
            when {
                place != null -> done(place)
                System.nanoTime() - since > PATIENCE -> done(null)
                else -> clock.postDelayed({ wait(channel, name, since, done) }, 300)
            }
        }
    }

    private fun place(group: WifiP2pGroup, name: String): Place? {
        if (group.isGroupOwner || group.networkName != name) return null
        val own = runCatching { NetworkInterface.getByName(group.`interface`) }.getOrNull() ?: return null
        val address = own.inetAddresses.asSequence().firstOrNull { it is Inet4Address } ?: return null
        return Place(address, group.frequency)
    }

    fun close() {
        if (isIn) leave {}
        isIn = false
    }

    private fun leave(then: () -> Unit) {
        val channel = channel ?: return then()
        val listener = object : WifiP2pManager.ActionListener {
            override fun onSuccess() {
                clock.postDelayed(then, 500)
            }

            override fun onFailure(reason: Int) {
                clock.postDelayed(then, 500)
            }
        }
        // Недоделанный вход отменяется отдельно.
        runCatching { manager?.cancelConnect(channel, null) }
        runCatching { manager?.removeGroup(channel, listener) }.onFailure { then() }
    }

    private fun attempt(done: (Place?, String?) -> Unit, work: () -> Unit) = try {
        work()
    } catch (error: RuntimeException) {
        done(null, "$error")
    }

    private companion object {
        const val PATIENCE = 15_000_000_000
    }
}
