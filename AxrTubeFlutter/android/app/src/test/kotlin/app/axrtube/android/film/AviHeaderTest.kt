package app.axrtube.android.film

import org.junit.Assert.assertArrayEquals
import org.junit.Test

class AviHeaderTest {
    private fun chunk(name: String, size: Int, body: ByteArray) =
        name.toByteArray() + List(4) { (size shr (8 * it)).toByte() } + body

    private fun header(odd: Int) = chunk("avih", 4, ByteArray(4)) +
        chunk("LIST", 26, "strl".toByteArray() + chunk("strf", odd, ByteArray(6)) + chunk("strn", 0, ByteArray(0)))

    @Test
    fun `лишний байт после нечётного куска становится его частью`() {
        val data = header(odd = 5)
        AviHeader.smooth(data, 0, data.size)
        assertArrayEquals(header(odd = 6), data)
    }

    @Test
    fun `ровный заголовок и чужие данные не меняются`() {
        val even = header(odd = 6)
        AviHeader.smooth(even, 0, even.size)
        assertArrayEquals(header(odd = 6), even)
        val other = chunk("01wb", 5, ByteArray(6))
        AviHeader.smooth(other, 0, other.size)
        assertArrayEquals(chunk("01wb", 5, ByteArray(6)), other)
    }
}
