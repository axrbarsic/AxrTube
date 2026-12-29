package app.axrtube.android.parcel

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File
import java.net.ServerSocket
import java.util.UUID
import kotlin.concurrent.thread

/** Договориться по Bluetooth о прямом Wi-Fi (`ShortcutCrossTests.swift`); вместо Wi-Fi и Bluetooth обычные соединения. */
class ShortcutCrossTest {
    private val desk = System.getenv("PARCEL_DESK")?.let(::File)
    private val secret = Secret("дом")
    private var isOpen = false
    private val wifi = object : Wifi {
        override fun open(name: String, secret: String, done: (host: String?) -> Unit) {
            isOpen = true
            thread { done("127.0.0.1") }
        }

        override fun close() {
            isOpen = false
        }
    }

    @Test
    fun большоеИдётМимоBluetooth() {
        assumeTrue(desk != null)
        val air = ServerSocket(0)
        val door = ServerSocket(0)
        File(desk, "short.new").apply { writeText("${air.localPort}") }.renameTo(File(desk, "short.port"))
        val talk = air.accept().let { AirTalk(it.getInputStream(), it.getOutputStream(), it) }
        val peer = talk.meet("pixel", "Pixel", secret)!!
        val shortcut = Shortcut(wifi, "pixel", secret, door.localPort) { _, word, text -> talk.tell(word, text) }
        thread { talk.serve(door.localPort) { word, text -> shortcut.heard(peer.id, word, text) } }

        val socket = shortcut.call(peer.id)!!
        Sending(Line(socket, secret, isCaller = true), Hello("pixel", "Pixel", null), gather(UUID.randomUUID().toString(), listOf("$desk/Дом"))).run()
        socket.close()

        // Пробный стук той стороны разговора не начинает; берём первый настоящий.
        var got: List<File>? = null
        while (got == null) {
            got = runCatching {
                Receiving(Line(door.accept(), secret, isCaller = false), Places(File(desk, "s-notes"), File(desk, "s-yard"), File(desk, "short-android"))).apply {
                    onHello = { _, _ -> "pass" }
                    freeSpace = { Long.MAX_VALUE }
                }.run()
            }.getOrNull()
        }
        assertEquals("Дом", got.single().name)
        shortcut.rest(isBusy = false)
        assertEquals("сеть ещё пригодится", true, isOpen)
        shortcut.close()
        assertEquals(false, isOpen)
    }

    @Test
    fun отказНеЖдём() {
        lateinit var shortcut: Shortcut
        val asked = mutableListOf<Char>()
        shortcut = Shortcut(wifi, "pixel", secret, 1) { id, word, _ ->
            asked += word
            thread { shortcut.heard(id, 'X', "") }
            true
        }
        assertNull(shortcut.call("mac"))
        assertNull("второй раз не спрашиваем", shortcut.call("mac"))
        assertEquals(listOf('N'), asked)
        assertEquals("тайна", secret.unwrap(secret.wrap("тайна")))
    }
}
