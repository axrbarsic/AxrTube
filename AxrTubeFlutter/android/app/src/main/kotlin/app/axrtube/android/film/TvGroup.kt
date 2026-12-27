package app.axrtube.android.film

import android.annotation.SuppressLint
import android.content.Context
import android.net.wifi.WifiManager
import android.net.wifi.p2p.WifiP2pGroup
import android.net.wifi.p2p.WifiP2pManager
import android.os.Handler
import android.os.Looper

/**
 * Маленькая сеть телевизора (Wi-Fi Direct): роутер не пускает устройства друг к другу, а фильм для Bluetooth велик.
 * Обычный Wi-Fi телевизора остаётся, интернет идёт через него.
 */
@SuppressLint("MissingPermission")
class TvGroup(private val context: Context) {
    private val clock = Handler(Looper.getMainLooper())
    private val manager = context.getSystemService(WifiP2pManager::class.java)
    private var channel: WifiP2pManager.Channel? = null
    private var isOurs = false

    /** Имя и пароль сети для телефона либо причина отказа. */
    fun open(done: (Map<String, Any>?, String?) -> Unit) {
        val manager = manager ?: return done(null, "телевизор не умеет Wi-Fi Direct")
        val channel = channel ?: manager.initialize(context, Looper.getMainLooper()) { channel = null }
            ?: return done(null, "Wi-Fi Direct не открылся")
        this.channel = channel
        attempt(done) {
            manager.requestGroupInfo(channel) { group ->
                if (group?.isGroupOwner == true) wait(done) else attempt(done) { create(channel, 0, done) }
            }
        }
    }

    private fun create(channel: WifiP2pManager.Channel, turn: Int, done: (Map<String, Any>?, String?) -> Unit) {
        manager?.createGroup(channel, object : WifiP2pManager.ActionListener {
            override fun onSuccess() {
                isOurs = true
                wait(done)
            }

            override fun onFailure(reason: Int) {
                if (turn >= TURNS) return done(null, "сеть телевизора не создалась: $reason")
                clock.postDelayed({ attempt(done) { create(channel, turn + 1, done) } }, 1000L shl turn)
            }
        })
    }

    /** «Создана» означает лишь «просьба принята»: имя и пароль появляются чуть позже. */
    private fun wait(done: (Map<String, Any>?, String?) -> Unit, since: Long = System.nanoTime()) {
        val channel = channel ?: return done(null, "Wi-Fi Direct закрылся")
        attempt(done) {
            manager?.requestGroupInfo(channel) { group ->
                val about = group?.let(::about)
                when {
                    about != null -> done(about, null)
                    System.nanoTime() - since > PATIENCE -> done(null, "сеть телевизора не ответила")
                    else -> clock.postDelayed({ wait(done, since) }, 300)
                }
            }
        }
    }

    private fun about(group: WifiP2pGroup): Map<String, Any>? {
        val name = group.networkName ?: return null
        val secret = group.passphrase ?: return null
        @Suppress("DEPRECATION")
        val frequency = runCatching {
            context.applicationContext.getSystemService(WifiManager::class.java).connectionInfo.frequency
        }.getOrDefault(0)
        return mapOf("name" to name, "secret" to secret, "frequency" to frequency)
    }

    /** Чужую сеть не трогаем. */
    fun close() {
        val channel = channel ?: return
        if (isOurs) runCatching { manager?.removeGroup(channel, null) }
        isOurs = false
    }

    private fun attempt(done: (Map<String, Any>?, String?) -> Unit, work: () -> Unit) = try {
        work()
    } catch (error: RuntimeException) {
        done(null, "$error")
    }

    private companion object {
        const val TURNS = 3
        const val PATIENCE = 8_000_000_000
    }
}
