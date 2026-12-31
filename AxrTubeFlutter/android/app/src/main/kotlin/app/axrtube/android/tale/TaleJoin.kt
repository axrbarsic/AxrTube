package app.axrtube.android.tale

import android.media.MediaCodec
import android.media.MediaCodecInfo.CodecProfileLevel.AACObjectLC
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** Склейка: куски видео по [piece] миллисекунд переписываются как есть, рядом ложится звук. Занимает секунды. */
class TaleJoin(private val parts: List<File>, private val piece: Int, sound: File, private val rate: Int, private val out: File) {
    private val pcm = TaleFilm.open(sound)
    private val muxer = MediaMuxer(out.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
    private val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
    private val about = MediaCodec.BufferInfo()
    private var said = 0
    private var hasEnded = false

    private var film = MediaExtractor()
    private var number = 0
    private var frame = ByteBuffer.allocateDirect(1 shl 21)
    private var picture = -1
    private var voice = -1

    /** `false` — остановили. */
    fun make(isOn: () -> Boolean, onPart: (Double) -> Unit): Boolean {
        var isWhole = false
        try {
            picture = muxer.addTrack(open(0))
            codec.configure(
                MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, rate, 1).apply {
                    setInteger(MediaFormat.KEY_AAC_PROFILE, AACObjectLC)
                    setInteger(MediaFormat.KEY_BIT_RATE, 96_000)
                    // Мелкими порциями обмен с кодировщиком дольше самой работы.
                    setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 1 shl 16)
                },
                null, null, MediaCodec.CONFIGURE_FLAG_ENCODE,
            )
            codec.start()
            var isOver = false
            while (!isOver) {
                if (!isOn()) return false
                feed()
                isOver = drain()
                onPart(said.toDouble() / pcm.limit())
            }
            pictures(Long.MAX_VALUE)
            isWhole = true
        } finally {
            film.release()
            codec.release()
            runCatching { if (voice >= 0) muxer.stop() }.onFailure { isWhole = false }
            muxer.release()
            if (!isWhole) out.delete()
        }
        return isWhole
    }

    private fun feed() {
        if (hasEnded) return
        val door = codec.dequeueInputBuffer(5_000)
        if (door < 0) return
        val room = codec.getInputBuffer(door)!!.order(ByteOrder.nativeOrder()).asShortBuffer()
        val part = ShortArray(minOf(room.remaining(), pcm.limit() - said))
        pcm.duplicate().apply { position(said) }.get(part)
        room.put(part)
        hasEnded = part.isEmpty()
        codec.queueInputBuffer(door, 0, part.size * 2, said * 1_000_000L / rate, if (hasEnded) MediaCodec.BUFFER_FLAG_END_OF_STREAM else 0)
        said += part.size
    }

    /** `true` — звук кончился. */
    private fun drain(): Boolean {
        while (true) {
            val ready = codec.dequeueOutputBuffer(about, if (hasEnded) 5_000 else 0)
            if (ready == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                voice = muxer.addTrack(codec.outputFormat)
                muxer.start()
            }
            if (ready == MediaCodec.INFO_TRY_AGAIN_LATER) return false
            if (ready < 0) continue
            if (about.size > 0 && about.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) {
                muxer.writeSampleData(voice, codec.getOutputBuffer(ready)!!, about)
                pictures(about.presentationTimeUs)
            }
            val isLast = about.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
            codec.releaseOutputBuffer(ready, false)
            if (isLast) return true
        }
    }

    /** Кадры до [time] включительно: картинка в файле лежит рядом со своим звуком. */
    private fun pictures(time: Long) {
        val info = MediaCodec.BufferInfo()
        while (number < parts.size) {
            val own = film.sampleTime
            if (own < 0) {
                if (++number < parts.size) open(number)
                continue
            }
            val at = number * piece * 1000L + own
            if (at > time) return
            val size = film.readSampleData(frame, 0)
            val isKey = film.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC != 0
            info.set(0, size, at, if (isKey) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0)
            muxer.writeSampleData(picture, frame, info)
            film.advance()
        }
    }

    private fun open(next: Int): MediaFormat {
        film.release()
        film = MediaExtractor().apply { setDataSource(parts[next].path) }
        check(film.trackCount > 0) { "кусок видео пуст" }
        film.selectTrack(0)
        val format = film.getTrackFormat(0)
        val most = if (format.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) format.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE) else 0
        if (most > frame.capacity()) frame = ByteBuffer.allocateDirect(most)
        return format
    }
}
