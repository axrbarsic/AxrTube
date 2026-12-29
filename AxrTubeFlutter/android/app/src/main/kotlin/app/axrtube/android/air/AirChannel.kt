package app.axrtube.android.air

import android.Manifest
import android.app.Activity
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/** Bluetooth между телефоном и телевизором: разрешение, включение и выключение, нужная роль. */
class AirChannel(private val activity: Activity, messenger: BinaryMessenger) : EventChannel.StreamHandler, AirNews {
    private val manager = activity.getSystemService(BluetoothManager::class.java)
    private var sink: EventChannel.EventSink? = null
    private var role: AirRole? = null
    private var isTv = false

    init {
        EventChannel(messenger, "axrtube/air").setStreamHandler(this)
        MethodChannel(messenger, "axrtube/air/send").setMethodCallHandler { call, result ->
            if (call.method == "guard") attempt { WatchService.keep(activity.applicationContext, call.arguments as String?) }
            else attempt { role?.send(call.argument<String>("peer")!!, call.argument<ByteArray>("data")!!) }
            result.success(null)
        }
    }

    private val switched = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.getIntExtra(BluetoothAdapter.EXTRA_STATE, 0)) {
                BluetoothAdapter.STATE_ON -> start()
                BluetoothAdapter.STATE_TURNING_OFF, BluetoothAdapter.STATE_OFF -> stop()
            }
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        close()
        // До Android 12 поиск требует знать место человека. Ради значка телевизора спрашивать об этом не станем.
        isTv = arguments == true
        if (manager?.adapter == null || !isTv && Build.VERSION.SDK_INT < 31) return
        sink = events
        activity.registerReceiver(switched, IntentFilter(BluetoothAdapter.ACTION_STATE_CHANGED))
        if (isAllowed()) return start()
        if (wasAsked) return
        wasAsked = true
        activity.requestPermissions(needed(), REQUEST)
    }

    override fun onCancel(arguments: Any?) = close()

    /** `true`, если ответ был для нас. */
    fun answered(request: Int): Boolean {
        if (request != REQUEST) return false
        if (isAllowed()) start() else failed("Bluetooth не разрешён")
        return true
    }

    fun close() {
        if (sink == null) return
        sink = null
        activity.unregisterReceiver(switched)
        stop()
    }

    private fun needed(): Array<String> = when {
        // Объявляет себя и открывает свою сеть телефон ради передачи файлов: `parcel/AirRoad.kt`, `parcel/OwnWifi.kt`.
        !isTv && Build.VERSION.SDK_INT >= 33 -> arrayOf(
            Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT, Manifest.permission.BLUETOOTH_ADVERTISE,
            Manifest.permission.NEARBY_WIFI_DEVICES,
        )
        Build.VERSION.SDK_INT < 31 -> emptyArray()
        isTv -> arrayOf(Manifest.permission.BLUETOOTH_ADVERTISE, Manifest.permission.BLUETOOTH_CONNECT)
        else -> arrayOf(Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT, Manifest.permission.BLUETOOTH_ADVERTISE)
    }

    private fun isAllowed() = needed().all { activity.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }

    private fun start() {
        val manager = manager ?: return
        if (sink == null || role != null || !isAllowed() || !manager.adapter.isEnabled) return
        role = if (isTv) Watchman.talk(activity.applicationContext, this) else AirSeeker(activity.applicationContext, manager, this)
        attempt { role?.begin() }
    }

    private fun stop() {
        attempt { role?.end() }
        role = null
        for (peer in peers.toList()) near(peer, false)
    }

    /** Разрешение могут отобрать, а Bluetooth выключить в любой миг: приложение от этого падать не должно. */
    private fun attempt(work: () -> Unit) = try {
        work()
    } catch (error: RuntimeException) {
        failed("$error")
    }

    // Новости

    private val peers = mutableSetOf<String>()

    override fun near(peer: String, isNear: Boolean) {
        if (isNear) peers += peer else peers -= peer
        sink?.success(mapOf("peer" to peer, "isNear" to isNear))
    }

    override fun heard(peer: String, data: ByteArray) {
        sink?.success(mapOf("peer" to peer, "data" to data))
    }

    override fun failed(reason: String) {
        sink?.error("air", reason, null)
    }

    private companion object {
        const val REQUEST = 47

        /** Отказ уважаем: до следующего запуска не переспрашиваем. */
        var wasAsked = false
    }
}
