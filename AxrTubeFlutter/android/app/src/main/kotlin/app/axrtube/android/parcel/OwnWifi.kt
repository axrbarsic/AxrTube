package app.axrtube.android.parcel

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.net.wifi.WifiManager
import android.net.wifi.p2p.WifiP2pConfig
import android.net.wifi.p2p.WifiP2pManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.annotation.RequiresApi
import java.net.Inet4Address
import java.net.NetworkInterface

/** Маленькая сеть телефона (Wi-Fi Direct) с нашим именем и паролем. Обычный Wi-Fi и интернет телефона остаются. */
@SuppressLint("MissingPermission")
class OwnWifi(private val context: Context) : Wifi {
    private val main = Handler(Looper.getMainLooper())
    private val manager = context.getSystemService(WifiP2pManager::class.java)
    private var channel: WifiP2pManager.Channel? = null
    private var isOurs = false

    override fun open(name: String, secret: String, done: (host: String?) -> Unit) {
        // Раньше Android 13 для этого пришлось бы спрашивать, где человек находится.
        if (Build.VERSION.SDK_INT < 33 || manager == null) return done(null)
        if (context.checkSelfPermission(Manifest.permission.NEARBY_WIFI_DEVICES) != PackageManager.PERMISSION_GRANTED) return done(fail("не разрешено"))
        main.post {
            attempt(done) {
                val channel = channel ?: manager.initialize(context, Looper.getMainLooper()) { channel = null }.also { channel = it }
                manager.requestGroupInfo(channel) { group ->
                    when {
                        group == null -> create(channel, name, secret, 0, done)
                        group.isGroupOwner && group.networkName == name -> wait(channel, name, done)
                        // Осталась от показа на телевизоре: двух таких сетей сразу не бывает.
                        else -> manager.removeGroup(channel, heard { main.postDelayed({ create(channel, name, secret, 0, done) }, 700) })
                    }
                }
            }
        }
    }

    /** Сначала канал домашнего Wi-Fi: на нём телефону не надо прыгать между сетями. Не вышло — любой быстрый, потом любой. */
    @RequiresApi(33)
    private fun create(channel: WifiP2pManager.Channel, name: String, secret: String, turn: Int, done: (String?) -> Unit): Unit = attempt(done) {
        val config = WifiP2pConfig.Builder().setNetworkName(name).setPassphrase(secret)
        @Suppress("DEPRECATION")
        val home = context.getSystemService(WifiManager::class.java).connectionInfo.frequency
        when {
            turn == 0 && home > 5000 -> config.setGroupOperatingFrequency(home)
            turn <= 1 -> config.setGroupOperatingBand(WifiP2pConfig.GROUP_OWNER_BAND_5GHZ)
        }
        manager.createGroup(channel, config.build(), heard { problem ->
            if (problem == null) {
                isOurs = true
                wait(channel, name, done)
            } else if (turn < 3) {
                main.postDelayed({ create(channel, name, secret, turn + 1, done) }, 1000)
            } else {
                done(fail("не создалась: $problem"))
            }
        })
    }

    /** «Создана» значит лишь «просьба принята»: адрес появляется чуть позже. */
    private fun wait(channel: WifiP2pManager.Channel, name: String, done: (String?) -> Unit, turn: Int = 0): Unit = attempt(done) {
        manager.requestGroupInfo(channel) { group ->
            val own = group?.takeIf { it.networkName == name }?.`interface`?.let { runCatching { NetworkInterface.getByName(it) }.getOrNull() }
            val host = own?.inetAddresses?.asSequence()?.firstOrNull { it is Inet4Address }?.hostAddress
            when {
                host != null -> done(host)
                turn > 25 -> done(fail("не ответила"))
                else -> main.postDelayed({ wait(channel, name, done, turn + 1) }, 300)
            }
        }
    }

    override fun close() {
        main.post {
            if (isOurs) runCatching { manager.removeGroup(channel, null) }
            isOurs = false
        }
    }

    private fun heard(then: (problem: Int?) -> Unit) = object : WifiP2pManager.ActionListener {
        override fun onSuccess() = then(null)
        override fun onFailure(reason: Int) = then(reason)
    }

    private fun fail(why: String): String? {
        Log.w("AxrTube", "Своя сеть Wi-Fi: $why")
        return null
    }

    private fun attempt(done: (String?) -> Unit, work: () -> Unit) = try {
        work()
    } catch (error: RuntimeException) {
        done(fail("$error"))
    }
}
