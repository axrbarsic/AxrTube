package app.axrtube.android.parcel

import org.junit.Assert.assertEquals
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File
import java.net.ServerSocket
import java.net.Socket
import java.util.UUID

/** Разговор с движком iPhone и Mac (`CrossTests.swift`): запускает `Tools/cross_parcels.sh`, без него проверка молчит. */
class CrossTest {
    private val desk = System.getenv("PARCEL_DESK")?.let(::File)

    @Test
    fun принимаемОтMacСОбрывом() {
        assumeTrue(desk != null)
        ServerSocket(0).use { door ->
            File(desk, "android.new").apply { writeText("${door.localPort}") }.renameTo(File(desk, "android.port"))
            val results = (1..2).map { turn ->
                val line = Line(door.accept(), Secret("дом"), isCaller = false)
                runCatching {
                    Receiving(line, Places(File(desk, "android-notes"), File(desk, "android-yard"), File(desk, "android-got"))).apply {
                        onHello = { _, _ -> "pass" }
                        freeSpace = { Long.MAX_VALUE }
                        if (turn == 1) every = 0
                        onProgress = { _, bytes -> if (turn == 1 && bytes > 20_000_000) line.close() }
                    }.run()
                }.isSuccess
            }
            assertEquals(listOf(false, true), results)
        }
    }

    @Test
    fun отправляемНаMacСОбрывом() {
        assumeTrue(desk != null)
        val file = File(desk, "apple.port")
        repeat(600) { if (!file.isFile) Thread.sleep(100) }
        val id = UUID.randomUUID().toString()
        val results = (1..2).map {
            val line = Line(Socket("127.0.0.1", file.readText().toInt()), Secret("дом"), isCaller = true)
            runCatching { Sending(line, Hello("pixel", "Pixel", null), gather(id, listOf("$desk/Дом"))).run() }.isSuccess.also { line.close() }
        }
        assertEquals(listOf(false, true), results)
    }
}
