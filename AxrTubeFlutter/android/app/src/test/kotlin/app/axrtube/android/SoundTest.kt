package app.axrtube.android

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.sin

class SoundTest {
    @Test fun floatingWindowKeepsWithinSystemLimits() {
        assertEquals(1777, FloatingWindow.thousandths(16.0 / 9))
        assertEquals(419, FloatingWindow.thousandths(0.2))
        assertEquals(2389, FloatingWindow.thousandths(4.0))
    }

    private fun tone(hertz: Double, rate: Int = 48_000) =
        FloatArray(Spectrum.SIZE) { sin(2 * PI * hertz * it / rate).toFloat() }

    @Test fun lowToneLiftsLowBandsAndHighToneLiftsHighOnes() {
        val spectrum = Spectrum(48_000)
        val low = spectrum.bands(tone(140.0))
        val high = spectrum.bands(tone(6000.0))
        assertTrue(low.indexOfMax() < 6 && high.indexOfMax() > 17)
        assertTrue(low.max() > 0.95f)
        assertEquals(0f, spectrum.bands(FloatArray(Spectrum.SIZE)).max(), 0f)
    }

    private fun FloatArray.indexOfMax() = indices.maxBy { this[it] }

    @Test fun givesTheSoundHeardNowNotTheNewest() {
        SoundTap.flush(1000, 2, 2)
        SoundTap.startMs = 5000
        val stereo = ByteBuffer.allocate(400 * 4).order(ByteOrder.LITTLE_ENDIAN)
        repeat(400) { stereo.putShort((it * 10).toShort()).putShort((it * 10).toShort()) }
        SoundTap.handleBuffer(stereo.flip() as ByteBuffer)
        val part = FloatArray(10)
        assertTrue(SoundTap.read(5100, part))
        assertEquals(990 / 32_768f, part.last(), 1e-6f)
        assertFalse("ещё не готов", SoundTap.read(5500, part))
        assertFalse("до начала отсчёта", SoundTap.read(5005, part))
    }

    @Test fun wholeFileIsAskedWithRange() {
        YouTubeData.agent = "клиент"
        assertEquals("bytes=0-", YouTubeData.headers(0, -1)["Range"])
        assertEquals(null, YouTubeData.headers(500, -1)["Range"])
        assertEquals("клиент", YouTubeData.headers(500, 10)["User-Agent"])
    }
}
