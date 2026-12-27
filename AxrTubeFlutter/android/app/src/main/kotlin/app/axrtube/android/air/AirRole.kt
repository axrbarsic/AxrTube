package app.axrtube.android.air

import java.util.UUID

/** Одна из сторон разговора: телевизор ждёт гостей, телефон ищет телевизор. Всё происходит на главном потоке. */
interface AirRole {
    fun begin()
    fun end()
    fun send(peer: String, data: ByteArray)
}

/** Куда роль рассказывает новости. */
interface AirNews {
    fun near(peer: String, isNear: Boolean)
    fun heard(peer: String, data: ByteArray)
    fun failed(reason: String)
}

/** Имена службы общие с iPhone: `AirBridge.swift`. */
object AirNames {
    val service: UUID = UUID.fromString("5B0F7C1E-3D52-4B8A-9E36-A1C47D20F6B1")

    /** Сюда пишет телефон. */
    val ask: UUID = UUID.fromString("5B0F7C1E-3D52-4B8A-9E36-A1C47D20F6B2")

    /** Отсюда слушает ответы. */
    val answer: UUID = UUID.fromString("5B0F7C1E-3D52-4B8A-9E36-A1C47D20F6B3")

    /** Стандартный переключатель «присылай новости». */
    val listening: UUID = UUID.fromString("00002902-0000-1000-8000-00805F9B34FB")

    /** Служебные байты в каждом куске и самый большой кусок, который разрешает Bluetooth. */
    const val OVERHEAD = 3
    const val LONGEST = 512
    const val SHORTEST_MTU = 23

    /** Режет сообщение под собеседника. */
    fun pieces(data: ByteArray, mtu: Int): List<ByteArray> {
        val size = (mtu - OVERHEAD).coerceIn(SHORTEST_MTU - OVERHEAD, LONGEST)
        return (data.indices step size).map { data.copyOfRange(it, minOf(it + size, data.size)) }
    }
}
