package app.axrtube.android.film

import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.ParsableByteArray
import androidx.media3.extractor.DiscardingTrackOutput
import androidx.media3.extractor.ForwardingTrackOutput
import androidx.media3.extractor.TrackOutput
import org.junit.Assert.assertEquals
import org.junit.Test

class AviOrderTest {
    /** Время показа и место каждого кадра, как их увидит плеер. */
    private class Seen : ForwardingTrackOutput(DiscardingTrackOutput()) {
        val shown = mutableListOf<Pair<Long, Long>>()
        var written = 0L

        override fun sampleData(data: ParsableByteArray, length: Int, sampleDataPart: Int) {
            written += length
        }

        override fun sampleMetadata(timeUs: Long, flags: Int, size: Int, offset: Int, cryptoData: TrackOutput.CryptoData?) {
            shown += timeUs to written - offset - size
        }
    }

    private fun play(kinds: String, mime: String = MimeTypes.VIDEO_MP4V): Seen {
        val seen = Seen()
        val pictures = OrderedPictures(seen)
        pictures.format(Format.Builder().setSampleMimeType(mime).build())
        kinds.forEachIndexed { index, kind ->
            val bits = mapOf('I' to 0x00, 'P' to 0x40, 'B' to 0x80).getValue(kind)
            val bytes = byteArrayOf(0, 0, 1, 0xB6.toByte(), bits.toByte()) + ByteArray(index)
            pictures.sampleData(ParsableByteArray(bytes), bytes.size)
            pictures.sampleMetadata(index.toLong(), 0, bytes.size, 0, null)
        }
        pictures.flush()
        return seen
    }

    @Test fun picturesGetTheTimeTheyAreShownAt() {
        assertEquals(listOf<Long>(0, 3, 1, 2, 5, 4, 6), play("IPBBPBP").shown.map { it.first })
    }

    @Test fun plainFilmStaysAsItWas() {
        assertEquals(listOf<Long>(0, 1, 2, 3), play("IPPP").shown.map { it.first })
        assertEquals(listOf<Long>(0, 1, 2, 3), play("IPBB", MimeTypes.VIDEO_H264).shown.map { it.first })
    }

    @Test fun everyPictureKeepsItsOwnBytes() {
        assertEquals(listOf<Long>(0, 5, 11, 18, 26), play("IPBBP").shown.map { it.second })
    }
}
