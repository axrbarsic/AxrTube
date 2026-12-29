package app.axrtube.android.parcel

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File
import java.net.ServerSocket
import java.util.UUID
import kotlin.concurrent.thread

/** Дорога Bluetooth между движками Android и Apple (`AirCrossTests.swift`), вместо самого Bluetooth обычное соединение. */
class AirCrossTest {
    private val desk = System.getenv("PARCEL_DESK")?.let(::File)
    private val secret = Secret("дом")

    @Test
    fun вОбеСтороныПоОднойДороге() {
        assumeTrue(desk != null)
        val air = ServerSocket(0)
        val door = ServerSocket(0)
        File(desk, "air.new").apply { writeText("${air.localPort}") }.renameTo(File(desk, "air.port"))

        val first = air.accept().let { AirTalk(it.getInputStream(), it.getOutputStream(), it) }
        assertEquals("Mac", first.meet("pixel", "Pixel", secret)!!.name)
        val serving = thread { first.serve(door.localPort) }
        val socket = first.call()
        assertNotNull(socket)
        assertNull("вторая посылка ждёт своей очереди", first.call())
        Sending(Line(socket!!, secret, isCaller = true), Hello("pixel", "Pixel", null), gather(UUID.randomUUID().toString(), listOf("$desk/Дом"))).run()
        socket.close()
        serving.join(10_000)

        val second = air.accept().let { AirTalk(it.getInputStream(), it.getOutputStream(), it) }
        second.meet("pixel", "Pixel", secret)
        thread { second.serve(door.localPort) }
        Receiving(Line(door.accept(), secret, isCaller = false), Places(File(desk, "air-notes"), File(desk, "air-yard"), File(desk, "air-android"))).apply {
            onHello = { _, _ -> "pass" }
            freeSpace = { Long.MAX_VALUE }
        }.run()
    }
}
