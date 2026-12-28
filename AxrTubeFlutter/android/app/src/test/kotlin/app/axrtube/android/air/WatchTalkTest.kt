package app.axrtube.android.air

import java.io.IOException
import java.util.Base64
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/** Посылку сделал `air.dart`, подпись посчитана по правилу из `seal.dart` с настоящим SHA-256. */
class WatchTalkTest {
    private val parcel = Base64.getDecoder().decode("AAAANx+LCAAAAAAAABMBIADf/9C/0YDQuNCy0LXRgiwg0YLQtdC70LXQstC40LfQvtGA8U4HzSAAAAA=")
    private val sign = "862ce7ff1c282ed510f557079d83b0dd8fca3e8be186cd550754249162c5962e"
    private val sent = 1_700_000_000_000L

    @Test
    fun `посылка приложения собирается из кусков`() {
        val desk = WatchTalk.Desk()
        val two = parcel + WatchTalk.wrap("ещё")
        val heard = two.toList().chunked(7).flatMap { desk.take(it.toByteArray()) }
        assertEquals(listOf("привет, телевизор", "ещё"), heard)
        assertEquals(0, desk.rest.size)
    }

    @Test
    fun `начало посылки остаётся для приложения`() {
        val desk = WatchTalk.Desk()
        assertTrue(desk.take(parcel.copyOf(10)).isEmpty())
        assertEquals(parcel.take(10), desk.rest.toList())
    }

    @Test
    fun `подпись та же, чужая и старая не проходят`() {
        fun isOurs(key: String = "ключ", what: String = "ask 7", at: Long = sent, now: Long = sent) =
            WatchTalk.isOurs(key, what, "$at", """{"do":"wake"}""", sign, now)
        assertTrue(isOurs())
        assertFalse(isOurs(key = "чужой"))
        assertFalse(isOurs(what = "ask 8"))
        assertFalse(isOurs(at = sent + 1))
        assertFalse(isOurs(now = sent + 6 * 60 * 1000))
    }

    @Test
    fun `мусор и бомба отвергаются`() {
        assertThrows(IOException::class.java) { WatchTalk.Desk().take(byteArrayOf(-1, -1, -1, -1)) }
        assertThrows(IOException::class.java) { WatchTalk.Desk().take(byteArrayOf(0, 0, 0, 2, 1, 2)) }
        assertThrows(IOException::class.java) { WatchTalk.Desk().take(WatchTalk.wrap("0".repeat(8 shl 20))) }
    }
}
