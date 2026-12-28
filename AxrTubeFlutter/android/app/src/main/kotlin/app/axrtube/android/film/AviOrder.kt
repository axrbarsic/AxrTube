package app.axrtube.android.film

import androidx.media3.common.C
import androidx.media3.common.DataReader
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.ParsableByteArray
import androidx.media3.extractor.DefaultExtractorsFactory
import androidx.media3.extractor.Extractor
import androidx.media3.extractor.ExtractorInput
import androidx.media3.extractor.ExtractorOutput
import androidx.media3.extractor.ExtractorsFactory
import androidx.media3.extractor.ForwardingExtractorOutput
import androidx.media3.extractor.ForwardingTrackOutput
import androidx.media3.extractor.PositionHolder
import androidx.media3.extractor.SeekMap
import androidx.media3.extractor.TrackOutput
import androidx.media3.extractor.avi.AviExtractor

/** Как плеер разбирает фильмы. */
object FilmExtractors : ExtractorsFactory {
    override fun createExtractors(): Array<Extractor> = DefaultExtractorsFactory().createExtractors()
        .map { if (it.underlyingImplementation is AviExtractor) AviOrder(it) else it }.toTypedArray()
}

/**
 * В старых AVI (XviD, DivX) кадры лежат в том порядке, в каком их раскодировать, а не показывать, и времени показа
 * в файле нет. Media3 считает порядок верным, и каждый третий кадр опаздывает и теряется. Здесь время расставлено заново,
 * а звук собран в целые кадры ([WholeSounds]).
 */
class AviOrder(private val inner: Extractor) : Extractor by inner {
    private val pictures = mutableListOf<OrderedPictures>()
    private val sounds = mutableListOf<WholeSounds>()
    private val indexes = mutableMapOf<Int, AviIndex>()
    private val soundIds = mutableListOf<Int>()
    private var spy: IndexSpy? = null

    override fun init(output: ExtractorOutput) = inner.init(
        object : ForwardingExtractorOutput(output) {
            override fun track(id: Int, type: Int): TrackOutput {
                val track = super.track(id, type)
                return when (type) {
                    C.TRACK_TYPE_VIDEO -> OrderedPictures(track).also(pictures::add)
                    C.TRACK_TYPE_AUDIO -> {
                        soundIds += id
                        WholeSounds(track) { size -> spy?.let { indexes[id]?.soundBefore(it.position - size) } }.also(sounds::add)
                    }
                    else -> track
                }
            }

            override fun seekMap(seekMap: SeekMap) {
                val first = seekMap.getSeekPoints(0).first.position
                indexes.values.forEach { it.align(first) }
                super.seekMap(seekMap)
            }
        },
    )

    override fun read(input: ExtractorInput, seekPosition: PositionHolder): Int {
        val spy = spy?.takeIf { it.input === input } ?: IndexSpy(input, ::look).also { spy = it }
        val answer = inner.read(spy, seekPosition)
        if (answer == Extractor.RESULT_END_OF_INPUT) pictures.forEach(OrderedPictures::flush)
        return answer
    }

    private fun look(data: ByteArray, from: Int, size: Int) {
        AviHeader.smooth(data, from, size)
        for (id in soundIds) AviIndex.read(data, from, size, id)?.let { indexes[id] = it }
    }

    override fun seek(position: Long, timeUs: Long) {
        pictures.forEach(OrderedPictures::forget)
        sounds.forEach(WholeSounds::forget)
        inner.seek(position, timeUs)
    }

    override fun getUnderlyingImplementation(): Extractor = inner.underlyingImplementation
}

/**
 * Опорный кадр показывают после всех промежуточных, что лежат за ним. Поэтому он ждёт следующего опорного,
 * забирает время последнего из промежуточных, а каждый из них сдвигается на место раньше.
 */
class OrderedPictures(track: TrackOutput) : ForwardingTrackOutput(track) {
    private class Picture(val time: Long, val flags: Int, val size: Int, val end: Long, val crypto: TrackOutput.CryptoData?)

    private val waiting = ArrayList<Picture>()
    private val head = ByteArray(HEAD)
    private var headSize = 0
    private var written = 0L
    private var isOurs = false
    private val part = ParsableByteArray(16 * 1024)

    override fun format(format: Format) {
        isOurs = format.sampleMimeType == MimeTypes.VIDEO_MP4V
        super.format(format)
    }

    override fun sampleData(input: DataReader, length: Int, allowEndOfInput: Boolean) =
        sampleData(input, length, allowEndOfInput, TrackOutput.SAMPLE_DATA_PART_MAIN)

    override fun sampleData(input: DataReader, length: Int, allowEndOfInput: Boolean, sampleDataPart: Int): Int {
        if (!isOurs) return super.sampleData(input, length, allowEndOfInput, sampleDataPart)
        val count = input.read(part.data, 0, minOf(length, part.data.size))
        if (count <= 0) return count
        part.position = 0
        part.setLimit(count)
        sampleData(part, count, sampleDataPart)
        return count
    }

    override fun sampleData(data: ParsableByteArray, length: Int) = sampleData(data, length, TrackOutput.SAMPLE_DATA_PART_MAIN)

    override fun sampleData(data: ParsableByteArray, length: Int, sampleDataPart: Int) {
        val taken = minOf(length, HEAD - headSize)
        if (isOurs && taken > 0) {
            System.arraycopy(data.data, data.position, head, headSize, taken)
            headSize += taken
        }
        written += length
        super.sampleData(data, length, sampleDataPart)
    }

    override fun sampleMetadata(timeUs: Long, flags: Int, size: Int, offset: Int, cryptoData: TrackOutput.CryptoData?) {
        if (!isOurs) return super.sampleMetadata(timeUs, flags, size, offset, cryptoData)
        val isBetween = isBetween(head, headSize)
        headSize = 0
        if (!isBetween || waiting.size >= LONGEST) flush()
        waiting += Picture(timeUs, flags, size, written - offset, cryptoData)
    }

    fun flush() {
        for ((index, picture) in waiting.withIndex()) {
            val time = if (index == 0) waiting.last().time else waiting[index - 1].time
            super.sampleMetadata(time, picture.flags, picture.size, (written - picture.end).toInt(), picture.crypto)
        }
        waiting.clear()
    }

    fun forget() {
        waiting.clear()
        headSize = 0
    }

    companion object {
        private const val HEAD = 1024
        private const val LONGEST = 16

        /** Промежуточный кадр (B): два бита после метки кадра `00 00 01 B6` равны двум. */
        fun isBetween(head: ByteArray, size: Int): Boolean {
            for (at in 0 until size - 4) {
                if (head[at] == 0.toByte() && head[at + 1] == 0.toByte() && head[at + 2] == 1.toByte() &&
                    head[at + 3] == 0xB6.toByte()
                ) return (head[at + 4].toInt() and 0xC0) shr 6 == 2
            }
            return false
        }
    }
}
