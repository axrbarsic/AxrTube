package app.axrtube.android.air

import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import app.axrtube.android.Forward
import java.io.IOException
import org.json.JSONException
import org.json.JSONObject

/**
 * Bluetooth телевизора. Пока приложение открыто, говорит оно. Закрыто — телефонам отвечает сторож: телевизор здесь,
 * но AxrTube на нём спит. По просьбе он открывает приложение и отдаёт ему уже начатые разговоры, связь не рвётся.
 * Всё происходит на главном потоке.
 */
object Watchman : AirNews {
    /** Ключ аккаунта: чужой телефон приложение не откроет. `null` — сторожить не просили. */
    private var key: String? = null
    private var context: Context? = null
    private var server: AirServer? = null
    private var owner: AirNews? = null
    private val desks = HashMap<String, WatchTalk.Desk>()

    private val switched = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.getIntExtra(BluetoothAdapter.EXTRA_STATE, 0)) {
                BluetoothAdapter.STATE_ON -> settle()
                BluetoothAdapter.STATE_TURNING_OFF, BluetoothAdapter.STATE_OFF -> drop()
            }
        }
    }

    fun guard(context: Context, key: String?) {
        this.key = key
        settle(context)
    }

    /** Разговор для открытого приложения. */
    fun talk(context: Context, news: AirNews) = object : AirRole {
        override fun begin() {
            owner = news
            for ((peer, desk) in desks.toMap()) {
                news.near(peer, true)
                if (desk.rest.isNotEmpty()) news.heard(peer, desk.rest)
                desks[peer] = WatchTalk.Desk()
            }
            settle(context)
        }

        override fun end() {
            if (owner !== news) return
            owner = null
            settle(context)
        }

        override fun send(peer: String, data: ByteArray) {
            server?.send(peer, data)
        }
    }

    private fun settle(from: Context? = null) {
        val isNeeded = key != null || owner != null
        val context = context ?: from?.applicationContext ?: return
        if (isNeeded && this.context == null) {
            this.context = context
            context.registerReceiver(switched, IntentFilter(BluetoothAdapter.ACTION_STATE_CHANGED))
        }
        if (!isNeeded) {
            drop()
            if (this.context != null) context.unregisterReceiver(switched)
            this.context = null
            return
        }
        val manager = context.getSystemService(BluetoothManager::class.java)
        if (server != null || manager?.adapter?.isEnabled != true) return
        server = AirServer(context, manager, this).also { made ->
            runCatching { made.begin() }.onFailure { failed("$it") }
        }
    }

    private fun drop() {
        server?.end()
        server = null
        for (peer in desks.keys.toList()) near(peer, false)
    }

    // Новости

    override fun near(peer: String, isNear: Boolean) {
        if (isNear) desks[peer] = WatchTalk.Desk() else desks -= peer
        owner?.near(peer, isNear)
    }

    override fun heard(peer: String, data: ByteArray) {
        owner?.let { return it.heard(peer, data) }
        try {
            for (text in desks[peer]?.take(data).orEmpty()) read(peer, JSONObject(text))
        } catch (_: IOException) {
            desks[peer] = WatchTalk.Desk()
        } catch (_: JSONException) {
            // Не наше сообщение.
        }
    }

    override fun failed(reason: String) {
        owner?.failed(reason)
    }

    private fun read(peer: String, ask: JSONObject) {
        val key = key ?: return
        val number = ask.getInt("number")
        val body = ask.getString("body")
        val isOurs = WatchTalk.isOurs(key, "ask $number", ask.getString("at"), body, ask.getString("sign"), System.currentTimeMillis())
        if (ask.getString("what") != "ask" || !isOurs) return
        if (JSONObject(body).optString("do") == "wake") context?.let(Forward::come)
        val at = "${System.currentTimeMillis()}"
        val answer = JSONObject().put("what", "answer").put("number", number).put("at", at)
            .put("sign", WatchTalk.sign(key, "answer $number", at, ASLEEP)).put("body", ASLEEP)
        server?.send(peer, WatchTalk.wrap("$answer"))
    }

    /** Рассказ пустого экрана, как в `tv_news.dart`. */
    private const val ASLEEP = """{"asleep":true,"whose":"none","position":0,"buffered":0}"""
}
