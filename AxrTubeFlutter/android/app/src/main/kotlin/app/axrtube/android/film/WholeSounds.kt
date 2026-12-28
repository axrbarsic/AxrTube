package app.axrtube.android.film

import androidx.media3.common.C
import androidx.media3.common.DataReader
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.ParsableByteArray
import androidx.media3.extractor.Ac3Util
import androidx.media3.extractor.ForwardingTrackOutput
import androidx.media3.extractor.TrackOutput
import kotlin.math.abs

/**
 * Звук Dolby (AC3) в AVI нарезан как попало: кадр начинается в одном куске и кончается в другом. Телевизор отдаёт такой
 * звук на выход целыми кадрами и на обрезках замолкает, а с ним встаёт и картинка. Здесь из кусков собраны целые кадры.
 *
 * [soundBefore] говорит, сколько байт звука было до только что прочитанного куска такой длины.
 */
class WholeSounds(track: TrackOutput, private val soundBefore: (size: Int) -> Long?) : ForwardingTrackOutput(track) {
    private var isOurs = false
    private var bytes = ByteArray(64 * 1024)
    private var size = 0
    private var next: Long = C.TIME_UNSET
    private val part = ParsableByteArray(16 * 1024)
    private val whole = ParsableByteArray()

    override fun format(format: Format) {
        isOurs = format.sampleMimeType == MimeTypes.AUDIO_AC3
        super.format(format)
    }

    override fun sampleData(input: DataReader, length: Int, allowEndOfInput: Boolean) =
        sampleData(input, length, allowEndOfInput, TrackOutput.SAMPLE_DATA_PART_MAIN)

    override fun sampleData(input: DataReader, length: Int, allowEndOfInput: Boolean, sampleDataPart: Int): Int {
        if (!isOurs) return super.sampleData(input, length, allowEndOfInput, sampleDataPart)
        val count = input.read(part.data, 0, minOf(length, part.data.size))
        if (count > 0) keep(part.data, 0, count)
        return count
    }

    override fun sampleData(data: ParsableByteArray, length: Int) = sampleData(data, length, TrackOutput.SAMPLE_DATA_PART_MAIN)

    override fun sampleData(data: ParsableByteArray, length: Int, sampleDataPart: Int) {
        if (!isOurs) return super.sampleData(data, length, sampleDataPart)
        keep(data.data, data.position, length)
        data.skipBytes(length)
    }

    override fun sampleMetadata(timeUs: Long, flags: Int, size: Int, offset: Int, cryptoData: TrackOutput.CryptoData?) {
        if (!isOurs) return super.sampleMetadata(timeUs, flags, size, offset, cryptoData)
        val rest = this.size - size
        val before = soundBefore(size)?.minus(rest)
        var at = 0
        while (at + HEAD <= this.size) {
            val length = lengthAt(at)
            if (length <= 0) {
                at++
                continue
            }
            if (at + length > this.size) break
            val lasts = SAMPLES * C.MICROS_PER_SECOND / RATES[(bytes[at + 4].toInt() and 0xFF) shr 6]
            val time = if (before != null) (before + at) * lasts / length else timeUs + (at - rest) * lasts / length
            send(at, length, time, lasts)
            at += length
        }
        bytes.copyInto(bytes, 0, at, this.size)
        this.size -= at
    }

    /** После перемотки прежний обрезок ни к чему не подходит. */
    fun forget() {
        size = 0
        next = C.TIME_UNSET
    }

    private fun send(at: Int, length: Int, time: Long, lasts: Long) {
        // Кадры идут вплотную: мелкие расхождения подсчёта не должны рвать звук.
        val exact = if (next != C.TIME_UNSET && abs(time - next) < SLACK) next else time
        next = exact + lasts
        whole.reset(bytes, at + length)
        whole.position = at
        super.sampleData(whole, length, TrackOutput.SAMPLE_DATA_PART_MAIN)
        super.sampleMetadata(exact, C.BUFFER_FLAG_KEY_FRAME, length, 0, null)
    }

    /** Длина кадра, который начинается здесь; не больше нуля, если это не начало. */
    private fun lengthAt(at: Int): Int {
        if (bytes[at] != 0x0B.toByte() || bytes[at + 1] != 0x77.toByte()) return 0
        if ((bytes[at + 4].toInt() and 0xFF) shr 6 > 2) return 0
        return Ac3Util.parseAc3SyncframeSize(bytes.copyOfRange(at, at + HEAD))
    }

    private fun keep(data: ByteArray, from: Int, count: Int) {
        if (size + count > bytes.size) bytes = bytes.copyOf(maxOf(bytes.size * 2, size + count))
        data.copyInto(bytes, size, from, from + count)
        size += count
    }

    private companion object {
        const val HEAD = 6
        const val SAMPLES = 1536L
        const val SLACK = 100_000L
        val RATES = longArrayOf(48_000, 44_100, 32_000)
    }
}
