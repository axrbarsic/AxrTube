package app.axrtube.android.air

import android.annotation.SuppressLint
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothGattServer
import android.bluetooth.BluetoothGattServerCallback
import android.bluetooth.BluetoothGattService
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.le.AdvertiseCallback
import android.bluetooth.le.AdvertiseData
import android.bluetooth.le.AdvertiseSettings
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid

/** Телевизор: объявляет себя, принимает просьбы телефонов и отвечает каждому своё. */
@SuppressLint("MissingPermission")
class AirServer(private val context: Context, private val manager: BluetoothManager, private val news: AirNews) : AirRole {
    private class Guest(val device: BluetoothDevice) {
        var mtu = AirNames.SHORTEST_MTU
        var isListening = false
        var isSending = false
        val waiting = ArrayDeque<ByteArray>()
    }

    private val main = Handler(Looper.getMainLooper())
    private val guests = HashMap<String, Guest>()
    private val answer = BluetoothGattCharacteristic(
        AirNames.answer,
        BluetoothGattCharacteristic.PROPERTY_NOTIFY,
        BluetoothGattCharacteristic.PERMISSION_READ,
    ).apply {
        addDescriptor(
            BluetoothGattDescriptor(
                AirNames.listening,
                BluetoothGattDescriptor.PERMISSION_READ or BluetoothGattDescriptor.PERMISSION_WRITE,
            ),
        )
    }
    private var server: BluetoothGattServer? = null
    private var isOver = false

    override fun begin() {
        val opened = manager.openGattServer(context, Calls()) ?: return news.failed("Bluetooth не открылся")
        server = opened
        val service = BluetoothGattService(AirNames.service, BluetoothGattService.SERVICE_TYPE_PRIMARY)
        service.addCharacteristic(
            BluetoothGattCharacteristic(
                AirNames.ask,
                BluetoothGattCharacteristic.PROPERTY_WRITE,
                BluetoothGattCharacteristic.PERMISSION_WRITE,
            ),
        )
        service.addCharacteristic(answer)
        opened.addService(service)
    }

    override fun end() {
        isOver = true
        runCatching { manager.adapter.bluetoothLeAdvertiser?.stopAdvertising(shining) }
        runCatching { server?.close() }
        server = null
        guests.clear()
    }

    override fun send(peer: String, data: ByteArray) {
        val guest = guests[peer] ?: return
        guest.waiting += AirNames.pieces(data, guest.mtu)
        next(guest)
    }

    /** По одному: следующий кусок уходит, когда система отправила прежний. */
    @Suppress("DEPRECATION")
    private fun next(guest: Guest) {
        if (guest.isSending) return
        val piece = guest.waiting.removeFirstOrNull() ?: return
        answer.value = piece
        guest.isSending = server?.notifyCharacteristicChanged(guest.device, answer, false) == true
        // Сообщение без середины бесполезно: пусть телефон переспросит.
        if (!guest.isSending) guest.waiting.clear()
    }

    private fun shine() {
        val how = AdvertiseSettings.Builder()
            .setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_BALANCED)
            .setTxPowerLevel(AdvertiseSettings.ADVERTISE_TX_POWER_HIGH)
            .setConnectable(true)
            .build()
        // Имени телевизора в объявлении нет, только служба.
        val what = AdvertiseData.Builder().addServiceUuid(ParcelUuid(AirNames.service)).build()
        manager.adapter.bluetoothLeAdvertiser?.startAdvertising(how, what, shining)
            ?: news.failed("телевизор не умеет объявлять себя по Bluetooth")
    }

    private val shining = object : AdvertiseCallback() {
        override fun onStartFailure(code: Int) = later { news.failed("объявление по Bluetooth не вышло: $code") }
    }

    private fun later(work: () -> Unit) {
        main.post { if (!isOver) work() }
    }

    /** Система зовёт из своих потоков. Ответить ей надо сразу, остальное переносим на главный. */
    private inner class Calls : BluetoothGattServerCallback() {
        override fun onServiceAdded(status: Int, service: BluetoothGattService) = later {
            if (status == BluetoothGatt.GATT_SUCCESS) shine() else news.failed("служба Bluetooth не открылась: $status")
        }

        /** Сюда попадает и пульт телевизора, поэтому гость считается гостем, только когда начал слушать. */
        override fun onConnectionStateChange(device: BluetoothDevice, status: Int, state: Int) = later {
            if (state == BluetoothProfile.STATE_CONNECTED) {
                guests.getOrPut(device.address) { Guest(device) }
            } else if (guests.remove(device.address)?.isListening == true) {
                news.near(device.address, false)
            }
        }

        override fun onMtuChanged(device: BluetoothDevice, mtu: Int) = later {
            guests.getOrPut(device.address) { Guest(device) }.mtu = mtu
        }

        override fun onDescriptorWriteRequest(
            device: BluetoothDevice, id: Int, descriptor: BluetoothGattDescriptor,
            isPrepared: Boolean, needsAnswer: Boolean, offset: Int, value: ByteArray,
        ) {
            if (needsAnswer) server?.sendResponse(device, id, BluetoothGatt.GATT_SUCCESS, 0, null)
            val isListening = value.firstOrNull() == 1.toByte()
            later {
                val guest = guests.getOrPut(device.address) { Guest(device) }
                if (guest.isListening == isListening) return@later
                guest.isListening = isListening
                news.near(device.address, isListening)
            }
        }

        override fun onDescriptorReadRequest(device: BluetoothDevice, id: Int, offset: Int, descriptor: BluetoothGattDescriptor) {
            server?.sendResponse(device, id, BluetoothGatt.GATT_SUCCESS, 0, BluetoothGattDescriptor.DISABLE_NOTIFICATION_VALUE)
        }

        override fun onCharacteristicWriteRequest(
            device: BluetoothDevice, id: Int, characteristic: BluetoothGattCharacteristic,
            isPrepared: Boolean, needsAnswer: Boolean, offset: Int, value: ByteArray,
        ) {
            // Длинные записи по частям не нужны: куски и так режет приложение.
            val isGood = !isPrepared && offset == 0 && characteristic.uuid == AirNames.ask
            val status = if (isGood) BluetoothGatt.GATT_SUCCESS else BluetoothGatt.GATT_REQUEST_NOT_SUPPORTED
            if (needsAnswer) server?.sendResponse(device, id, status, 0, null)
            if (isGood) later { news.heard(device.address, value) }
        }

        override fun onNotificationSent(device: BluetoothDevice, status: Int) = later {
            val guest = guests[device.address] ?: return@later
            guest.isSending = false
            if (status == BluetoothGatt.GATT_SUCCESS) next(guest) else guest.waiting.clear()
        }
    }
}
