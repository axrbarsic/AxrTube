package app.axrtube.android.film

import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.ParsableByteArray
import androidx.media3.extractor.DiscardingTrackOutput
import androidx.media3.extractor.ForwardingTrackOutput
import androidx.media3.extractor.TrackOutput
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class WholeSoundsTest {
    /** Время и длина каждого кадра, как их увидит плеер. */
    private class Seen : ForwardingTrackOutput(DiscardingTrackOutput()) {
        val frames = mutableListOf<Pair<Long, Int>>()
        val starts = mutableListOf<Byte>()
        override fun sampleData(data: ParsableByteArray, length: Int, sampleDataPart: Int) {
            starts += data.data[data.position]
        }

        override fun sampleMetadata(timeUs: Long, flags: Int, size: Int, offset: Int, cryptoData: TrackOutput.CryptoData?) {
            frames += timeUs to size
        }
    }

    /** Кадры AC3 по 1792 байта: 448 кбит/с, 48 кГц, 32 мс каждый. */
    private val sound = ByteArray(1792 * 20).also {
        for (at in it.indices step 1792) byteArrayOf(0x0B, 0x77, 0, 0, 0x1E, 0x40).copyInto(it, at)
    }

    private fun play(cuts: List<Int>, from: Int = 0, before: ((Int) -> Long?)? = null, times: (Int) -> Long = { 0 }): Seen {
        val seen = Seen()
        var at = from
        val whole = WholeSounds(seen) { size -> if (before == null) (at - size).toLong() else before(size) }
        whole.format(Format.Builder().setSampleMimeType(MimeTypes.AUDIO_AC3).build())
        for ((index, cut) in cuts.withIndex()) {
            whole.sampleData(ParsableByteArray(sound.copyOfRange(at, at + cut)), cut)
            at += cut
            whole.sampleMetadata(times(index), 1, cut, 0, null)
        }
        return seen
    }

    @Test
    fun `из обрезков получаются целые кадры вплотную друг к другу`() {
        val seen = play(listOf(5000, 2336, 2336, 2336))
        assertEquals(List(6) { it * 32_000L to 1792 }, seen.frames)
        assertEquals(setOf<Byte>(0x0B), seen.starts.toSet())
    }

    @Test
    fun `после перемотки звук начинается с первого целого кадра и в своё время`() {
        assertEquals(listOf(96_000L to 1792, 128_000L to 1792), play(listOf(2336, 2336), from = 5000).frames)
    }

    @Test
    fun `без указателя время берётся у куска и не рвётся`() {
        val seen = play(listOf(2336, 2336, 2336), before = { null }, times = { it * 41_000L })
        assertEquals(listOf(0L, 32_000L, 64_000L), seen.frames.map { it.first })
    }

    @Test
    fun `указатель помнит, сколько звука до каждого куска`() {
        fun entry(id: String, place: Int, size: Int) =
            id.toByteArray() + listOf(16, place, size).flatMap { n -> List(4) { (n shr (8 * it)).toByte() } }
        val data = entry("01wb", 4, 28_000) + entry("00dc", 28_012, 100) + entry("02wb", 28_120, 50) + entry("01wb", 28_178, 2336)
        val index = AviIndex.read(data, 0, data.size, 1)!!
        index.align(10_252)
        assertEquals(0L, index.soundBefore(10_260))
        assertEquals(28_000L, index.soundBefore(10_248 + 28_178 + 8))
        assertNull(index.soundBefore(777))
        assertNull(AviIndex.read(ByteArray(32), 0, 32, 1))
    }
}
