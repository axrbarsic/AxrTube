package app.axrtube.android.dub

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** Раскодирует звук файла: M4A, WebM и всё, что понимает телефон. */
object SoundFile {
    /** Столько секунд отдаётся за раз. */
    private const val PORTION = 10
    private const val WAIT = 10_000L

    /** Отдаёт моно-звук частями вместе с его частотой; `false` в ответ — хватит. */
    fun read(path: String, take: (FloatArray, Int) -> Boolean) {
        val file = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            file.setDataSource(path)
            val track = (0 until file.trackCount).first { kind(file.getTrackFormat(it)).startsWith("audio/") }
            file.selectTrack(track)
            val about = file.getTrackFormat(track)
            codec = MediaCodec.createDecoderByType(kind(about)).apply {
                configure(about, null, null, 0)
                start()
            }
            decode(file, codec, take)
        } finally {
            codec?.release()
            file.release()
        }
    }

    private fun decode(file: MediaExtractor, codec: MediaCodec, take: (FloatArray, Int) -> Boolean) {
        val about = MediaCodec.BufferInfo()
        var format = codec.outputFormat
        var hold = FloatArray(0)
        var held = 0
        var isRead = false
        while (true) {
            if (!isRead) {
                val place = codec.dequeueInputBuffer(WAIT)
                if (place >= 0) {
                    val size = file.readSampleData(codec.getInputBuffer(place)!!, 0)
                    isRead = size < 0
                    codec.queueInputBuffer(
                        place, 0, maxOf(size, 0), maxOf(file.sampleTime, 0),
                        if (isRead) MediaCodec.BUFFER_FLAG_END_OF_STREAM else 0,
                    )
                    file.advance()
                }
            }
            val ready = codec.dequeueOutputBuffer(about, WAIT)
            if (ready == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) format = codec.outputFormat
            if (ready < 0) continue
            val rate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            val sound = mono(codec.getOutputBuffer(ready)!!, about, format)
            codec.releaseOutputBuffer(ready, false)
            if (hold.size < rate * PORTION + sound.size) hold = hold.copyOf(rate * PORTION + sound.size)
            sound.copyInto(hold, held)
            held += sound.size
            val isOver = about.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
            if (held >= rate * PORTION || isOver && held > 0) {
                if (!take(hold.copyOf(held), rate)) return
                held = 0
            }
            if (isOver) return
        }
    }

    private fun mono(data: ByteBuffer, about: MediaCodec.BufferInfo, format: MediaFormat): FloatArray {
        val channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
        val isFloat = format.containsKey(MediaFormat.KEY_PCM_ENCODING) &&
            format.getInteger(MediaFormat.KEY_PCM_ENCODING) == AudioFormat.ENCODING_PCM_FLOAT
        data.position(about.offset).limit(about.offset + about.size)
        val part = data.slice().order(ByteOrder.nativeOrder())
        return if (isFloat) {
            part.asFloatBuffer().let { all -> mix(all.remaining(), channels, 1f) { all[it] } }
        } else {
            part.asShortBuffer().let { all -> mix(all.remaining(), channels, 32768f) { all[it].toFloat() } }
        }
    }

    /** Все каналы в один. */
    fun mix(size: Int, channels: Int, full: Float, at: (Int) -> Float) = FloatArray(size / channels) { place ->
        var sum = 0f
        for (channel in 0 until channels) sum += at(place * channels + channel)
        sum / channels / full
    }

    private fun kind(format: MediaFormat) = format.getString(MediaFormat.KEY_MIME).orEmpty()
}
