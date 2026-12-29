package app.axrtube.android.parcel

import org.json.JSONObject
import java.io.IOException
import java.net.InetSocketAddress
import java.net.Socket

/** Своя сеть Wi-Fi этого телефона: роутер в ней не участвует. */
interface Wifi {
    /** В ответе наш адрес в этой сети либо `null`. */
    fun open(name: String, secret: String, done: (host: String?) -> Unit)
    fun close()
}

/**
 * Быстрая дорога для большого: телефон открывает свою сеть Wi-Fi, имя и пароль уходят по Bluetooth, iPhone в неё входит.
 * Слова по Bluetooth: «n» — открой сеть, «N» — вот она, «J» — я в ней, «X» — не выйдет. Близнец `Shortcut.swift`.
 */
class Shortcut(private val wifi: Wifi, private val me: String, private val secret: Secret, private val port: Int, private val tell: (id: String, word: Char, text: String) -> Boolean) {
    private val lock = Object()
    private val places = mutableMapOf<String, InetSocketAddress>()
    private val refused = mutableSetOf<String>()
    private var host: String? = null
    private var isOpening = false
    private var isOver = false
    private var keepUntil = 0L

    /** Имя и пароль всегда одни и те же: войдя однажды, iPhone эту сеть помнит. */
    val name = "DIRECT-AX-" + Secret.hmac(secret.key, "wifi $me".toByteArray()).copyOf(2).hex()
    private val word = Secret.hmac(secret.key, "wifi word $me".toByteArray()).copyOf(6).hex()

    /** Соединение мимо роутера. Ждёт, пока человек пустит iPhone в сеть; `null` — не вышло, есть Bluetooth. */
    fun call(id: String): Socket? {
        val end = System.nanoTime() + PATIENCE
        var isOffered = false
        while (System.nanoTime() < end) {
            val place = synchronized(lock) {
                if (isOver || id in refused) return null
                places[id]
            }
            if (place != null) connect(place)?.let { return it } ?: synchronized(lock) { places -= id }
            if (open() == null) return null
            if (place != null || !isOffered) isOffered = offer(id)
            synchronized(lock) { if (places[id] == null && id !in refused) lock.wait(2000) }
        }
        synchronized(lock) { refused += id }
        return null
    }

    fun heard(id: String, word: Char, text: String) {
        when (word) {
            'n' -> if (open() == null || !offer(id)) tell(id, 'X', "Телефон не открыл свою сеть Wi-Fi")
            'J' -> JSONObject(text).let { about ->
                synchronized(lock) {
                    refused -= id
                    if (host != null) places[id] = InetSocketAddress(about.getString("host"), about.getInt("port"))
                    lock.notifyAll()
                }
            }
            'X' -> synchronized(lock) {
                refused += id
                lock.notifyAll()
            }
        }
    }

    /** Человек просит ещё раз. */
    fun forgive(id: String) = synchronized(lock) { refused -= id; Unit }

    /** Раз в секунду: сеть без дела закрываем, и iPhone сам возвращается в домашнюю. */
    fun rest(isBusy: Boolean) {
        synchronized(lock) {
            if (isBusy) keepUntil = maxOf(keepUntil, System.nanoTime() + LINGER)
            if (host == null || System.nanoTime() < keepUntil) return
        }
        close()
    }

    /** Больше не понадобится: и ждущих отпускаем. */
    fun end() {
        synchronized(lock) {
            isOver = true
            lock.notifyAll()
        }
        close()
    }

    fun close() {
        synchronized(lock) {
            host = null
            places.clear()
        }
        wifi.close()
    }

    private fun offer(id: String): Boolean {
        synchronized(lock) { keepUntil = maxOf(keepUntil, System.nanoTime() + PATIENCE) }
        val about = JSONObject(mapOf("name" to name, "secret" to word, "host" to (host ?: return false), "port" to port))
        return tell(id, 'N', "$about")
    }

    private fun open(): String? = synchronized(lock) {
        while (isOpening) lock.wait()
        if (isOver) return null
        host?.let { return it }
        isOpening = true
        var isDone = false
        wifi.open(name, word) {
            synchronized(lock) {
                host = it
                isDone = true
                lock.notifyAll()
            }
        }
        val end = System.nanoTime() + OPENING
        while (!isDone && System.nanoTime() < end) lock.wait(500)
        isOpening = false
        lock.notifyAll()
        host
    }

    private fun connect(place: InetSocketAddress): Socket? {
        val socket = Socket()
        return try {
            // С адреса своей сети: иначе система повела бы через роутер.
            host?.let { socket.bind(InetSocketAddress(it, 0)) }
            socket.apply { connect(place, 4000) }
        } catch (_: IOException) {
            runCatching { socket.close() }
            null
        }
    }

    private companion object {
        const val PATIENCE = 200_000_000_000
        const val OPENING = 40_000_000_000
        const val LINGER = 60_000_000_000
    }
}
