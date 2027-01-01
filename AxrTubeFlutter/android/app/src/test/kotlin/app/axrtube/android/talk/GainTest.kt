package app.axrtube.android.talk

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.sin
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class GainTest {
    @get:Rule val folder = TemporaryFolder()

    private fun tone(loud: Float, size: Int = 32_000) = FloatArray(size) { (sin(it * 2 * PI * 150 / 16_000) * loud).toFloat() }
    private fun peak(sound: FloatArray) = sound.takeLast(8_000).maxOf { abs(it) }

    @Test fun `далёкий голос становится громче, а близкий не портится`() {
        val far = peak(Gain().apply(tone(.02f)))
        assertTrue("$far", far in .08f.. .12f)
        assertTrue(peak(Gain(isQuiet = true).apply(tone(.01f))) > .1f)
        assertTrue(peak(Gain().apply(tone(.95f))) <= .94f)
    }

    @Test fun `шорох в тишине не усиливается`() {
        assertTrue(peak(Gain().apply(tone(.0008f))) < .001f)
    }

    @Test fun `фраза вырезается из записи, а старая уже забыта`() {
        val tape = Tape(16_000)
        tape.add(FloatArray(8_000) { .5f })
        val file = folder.root.resolve("a/фраза.wav")
        assertTrue(tape.keep(100, 200, file, 16_000))
        val bytes = file.readBytes()
        assertArrayEquals("RIFF".toByteArray(), bytes.copyOf(4))
        assertEquals("полсекунды: с запасом по краям, но не дальше записанного", 44 + 8_000 * 2, bytes.size)
        tape.add(FloatArray(16_000))
        assertFalse("это место уже перезаписано", tape.keep(0, 300, file, 16_000))
        assertFalse("этого ещё не было", tape.keep(9_000, 9_500, file, 16_000))
    }
}
