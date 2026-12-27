package app.axrtube.android.air

import android.annotation.SuppressLint
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid

/** Телефон: ищет телевизор с AxrTube и держит с ним связь, пока приложение на экране. */
@SuppressLint("MissingPermission")
@Suppress("DEPRECATION")
class AirSeeker(private val context: Context, private val manager: BluetoothManager, private val news: AirNews) : AirRole {
    private val main = Handler(Looper.getMainLooper())
    private var gatt: BluetoothGatt? = null
    private var ask: BluetoothGattCharacteristic? = null
    private var mtu = AirNames.SHORTEST_MTU
    private val waiting = ArrayDeque<ByteArray>()
    private var isSending = false
    private var isNear = false
    private var isSeeking = false
    private var isOver = false

    override fun begin() = seek()

    override fun end() {
        isOver = true
        main.removeCallbacksAndMessages(null)
        rest()
        gatt?.disconnect()
        gatt?.close()
        gatt = null
    }

    override fun send(peer: String, data: ByteArray) {
        if (!isNear || gatt?.device?.address != peer) return
        waiting += AirNames.pieces(data, mtu)
        next()
    }

    private fun next() {
        val to = gatt ?: return
        val place = ask ?: return
        if (isSending) return
        val piece = waiting.removeFirstOrNull() ?: return
        place.writeType = BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
        place.value = piece
        isSending = to.writeCharacteristic(place)
        if (!isSending) leave(to)
    }

    private fun seek() {
        if (isSeeking || gatt != null) return
        val scanner = manager.adapter.bluetoothLeScanner ?: return
        isSeeking = true
        val whom = ScanFilter.Builder().setServiceUuid(ParcelUuid(AirNames.service)).build()
        // Бережливый режим: телефон слушает лишь малую часть времени.
        val how = ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_POWER).build()
        scanner.startScan(listOf(whom), how, found)
    }

    private fun rest() {
        if (!isSeeking) return
        isSeeking = false
        runCatching { manager.adapter.bluetoothLeScanner?.stopScan(found) }
    }

    private val found = object : ScanCallback() {
        override fun onScanResult(kind: Int, result: ScanResult) = later { meet(result.device) }
        override fun onScanFailed(code: Int) = later {
            isSeeking = false
            news.failed("поиск по Bluetooth не начался: $code")
        }
    }

    private fun meet(device: BluetoothDevice) {
        if (gatt != null) return
        rest()
        mtu = AirNames.SHORTEST_MTU
        val link = device.connectGatt(context, false, Calls(), BluetoothDevice.TRANSPORT_LE)
        gatt = link
        // Знакомство зависло: начинаем сначала.
        main.postDelayed({ if (gatt === link && !isNear) leave(link) }, MEETING)
    }

    /** Связи больше нет. Ищем снова, но не сразу: частые поиски Android запрещает. */
    private fun leave(link: BluetoothGatt) {
        link.disconnect()
        link.close()
        if (gatt !== link) return
        gatt = null
        ask = null
        waiting.clear()
        isSending = false
        if (isNear) news.near(link.device.address, false)
        isNear = false
        main.postDelayed(::seek, PAUSE)
    }

    private fun later(work: () -> Unit) {
        main.post { if (!isOver) work() }
    }

    private inner class Calls : BluetoothGattCallback() {
        override fun onConnectionStateChange(link: BluetoothGatt, status: Int, state: Int) = later {
            if (state != BluetoothProfile.STATE_CONNECTED) leave(link)
            else if (!link.requestMtu(AirNames.LONGEST + AirNames.OVERHEAD)) link.discoverServices()
        }

        override fun onMtuChanged(link: BluetoothGatt, size: Int, status: Int) = later {
            if (status == BluetoothGatt.GATT_SUCCESS) mtu = size
            if (ask == null) link.discoverServices()
        }

        override fun onServicesDiscovered(link: BluetoothGatt, status: Int) = later {
            val service = link.getService(AirNames.service)
            val answer = service?.getCharacteristic(AirNames.answer)
            val switch = answer?.getDescriptor(AirNames.listening)
            ask = service?.getCharacteristic(AirNames.ask)
            if (ask == null || switch == null) return@later leave(link)
            link.setCharacteristicNotification(answer, true)
            switch.value = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
            if (!link.writeDescriptor(switch)) leave(link)
        }

        override fun onDescriptorWrite(link: BluetoothGatt, descriptor: BluetoothGattDescriptor, status: Int) = later {
            if (status != BluetoothGatt.GATT_SUCCESS) return@later leave(link)
            if (isNear || gatt !== link) return@later
            isNear = true
            news.near(link.device.address, true)
        }

        override fun onCharacteristicWrite(link: BluetoothGatt, place: BluetoothGattCharacteristic, status: Int) = later {
            if (gatt !== link) return@later
            isSending = false
            if (status == BluetoothGatt.GATT_SUCCESS) next() else leave(link)
        }

        /** До Android 13 кусок лежит в самой характеристике, и забрать его надо сразу. */
        @Deprecated("Нужен старым Android")
        override fun onCharacteristicChanged(link: BluetoothGatt, place: BluetoothGattCharacteristic) {
            if (Build.VERSION.SDK_INT < 33) heard(link, place.value)
        }

        override fun onCharacteristicChanged(link: BluetoothGatt, place: BluetoothGattCharacteristic, value: ByteArray) =
            heard(link, value)

        private fun heard(link: BluetoothGatt, value: ByteArray?) {
            val piece = value?.copyOf() ?: return
            later { if (gatt === link) news.heard(link.device.address, piece) }
        }
    }

    private companion object {
        const val PAUSE = 7_000L
        const val MEETING = 15_000L
    }
}
