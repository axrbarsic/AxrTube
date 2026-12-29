package app.axrtube.android.parcel

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothServerSocket
import android.bluetooth.BluetoothSocket
import android.bluetooth.le.AdvertiseCallback
import android.bluetooth.le.AdvertiseData
import android.bluetooth.le.AdvertiseSettings
import android.bluetooth.le.BluetoothLeAdvertiser
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.ParcelUuid
import android.util.Log
import java.net.Socket
import java.util.concurrent.ConcurrentHashMap
import kotlin.concurrent.thread

/**
 * Дорога к iPhone и Mac по Bluetooth: телефон объявляет себя, а они его находят и держат связь, пока открыты.
 * Роутер может не пускать устройства друг к другу, а прямая связь Apple с Android не говорит.
 */
@SuppressLint("MissingPermission")
class AirRoad(private val context: Context) : Road {
    private val manager = context.getSystemService(BluetoothManager::class.java)
    private var shift: Shift? = null

    @Synchronized
    override fun start(me: String, name: String, secret: Secret, port: Int, onPeers: (List<Peer>) -> Unit, onNote: (String, Char, String) -> Unit) {
        stop()
        // Раньше Android 10 таких дорог нет.
        if (Build.VERSION.SDK_INT >= 29 && manager?.adapter != null) shift = Shift(me, name, secret, port, onPeers, onNote)
    }

    @Synchronized
    override fun stop() {
        shift?.end()
        shift = null
    }

    override fun call(id: String): Socket? = synchronized(this) { shift }?.call(id)
    override fun tell(id: String, word: Char, text: String) = synchronized(this) { shift }?.tell(id, word, text) ?: false

    private inner class Shift(val me: String, val name: String, val secret: Secret, val port: Int, val onPeers: (List<Peer>) -> Unit,
        val onNote: (String, Char, String) -> Unit) {
        private val guests = ConcurrentHashMap<String, Pair<Peer, AirTalk>>()
        private val open = ConcurrentHashMap.newKeySet<BluetoothSocket>()
        @Volatile private var door: BluetoothServerSocket? = null
        @Volatile private var isOver = false

        init {
            thread(name = "parcel-road", isDaemon = true) {
                while (!isOver) {
                    // Bluetooth могли выключить или ещё не разрешить.
                    if (isReady()) runCatching(::work).onFailure { if (!isOver) Log.w("AxrTube", "Передача по Bluetooth: $it") }
                    if (!isOver) Thread.sleep(3000)
                }
            }
        }

        fun call(id: String) = guests[id]?.second?.call()
        fun tell(id: String, word: Char, text: String) = guests[id]?.second?.tell(word, text) ?: false

        fun end() {
            isOver = true
            runCatching { door?.close() }
            open.forEach { runCatching { it.close() } }
        }

        @SuppressLint("NewApi")
        private fun work() {
            val adapter = manager.adapter
            val door = adapter.listenUsingInsecureL2capChannel().also { door = it }
            val lamp = adapter.bluetoothLeAdvertiser ?: return door.close()
            val shining = object : AdvertiseCallback() {
                override fun onStartFailure(code: Int) {
                    Log.w("AxrTube", "Передача по Bluetooth: объявление не вышло, $code")
                    runCatching { door.close() }
                }
            }
            shine(lamp, door.psm, shining)
            try {
                while (!isOver) welcome(door.accept())
            } finally {
                runCatching { lamp.stopAdvertising(shining) }
                runCatching { door.close() }
            }
        }

        /** Ни имени, ни аккаунта в объявлении нет, только служба и номер дороги. */
        private fun shine(lamp: BluetoothLeAdvertiser, road: Int, news: AdvertiseCallback) {
            val how = AdvertiseSettings.Builder().setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_BALANCED)
                .setTxPowerLevel(AdvertiseSettings.ADVERTISE_TX_POWER_HIGH).setConnectable(true).build()
            val who = AdvertiseData.Builder().addServiceUuid(SERVICE).build()
            val where = AdvertiseData.Builder().addServiceData(SERVICE, byteArrayOf((road shr 8).toByte(), road.toByte())).build()
            lamp.startAdvertising(how, who, where, news)
        }

        private fun welcome(socket: BluetoothSocket) = thread(name = "parcel-guest", isDaemon = true) {
            open += socket
            val talk = AirTalk(socket.inputStream, socket.outputStream, socket)
            var peer: Peer? = null
            try {
                // Молчаливого гостя не держим.
                val watch = thread(isDaemon = true) { runCatching { Thread.sleep(10_000); socket.close() } }
                peer = talk.meet(me, name, secret)
                watch.interrupt()
                if (peer != null && !isOver) {
                    guests.put(peer.id, peer to talk)?.second?.close()
                    tell()
                    val id = peer.id
                    talk.serve(port) { word, text -> onNote(id, word, text) }
                }
            } catch (_: Exception) {
                // Гость ушёл.
            }
            talk.close()
            open -= socket
            // Новую дорогу кладут сразу: из-за секунды без неё устройство из списка не убираем.
            if (!isOver) Thread.sleep(4000)
            if (peer != null && guests[peer.id]?.second === talk) {
                guests -= peer.id
                tell()
            }
        }

        private fun tell() {
            if (!isOver) onPeers(guests.values.map { it.first })
        }

        private fun isReady() = manager.adapter.isEnabled && (
            Build.VERSION.SDK_INT < 31 || listOf(Manifest.permission.BLUETOOTH_ADVERTISE, Manifest.permission.BLUETOOTH_CONNECT)
                .all { context.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }
            )
    }

    private companion object {
        val SERVICE: ParcelUuid = ParcelUuid.fromString("5B0F7C1E-3D52-4B8A-9E36-A1C47D20F6C1")
    }
}
