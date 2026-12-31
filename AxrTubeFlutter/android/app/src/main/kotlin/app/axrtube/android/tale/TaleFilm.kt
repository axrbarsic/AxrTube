package app.axrtube.android.tale

import android.media.MediaCodec
import android.media.MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface
import android.media.MediaFormat
import android.media.MediaMuxer
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteOrder
import java.nio.ShortBuffer
import java.nio.channels.FileChannel
import kotlin.math.sqrt

/**
 * Картинка квадратного видео: текст, который бежит за готовым голосом ([sound]: моно, 16 бит, без заголовка).
 * Снимается кусками, чтобы обрыв не стоил всей работы; звук добавляет [TaleJoin].
 */
class TaleFilm(sound: File, private val rate: Int, private val words: List<FilmWord>, private val out: File) {
    private val pcm = open(sound)
    private val frames = ((pcm.limit().toLong() * FilmLook.FPS + rate - 1) / rate).toInt()

    /** Кусок с [from] по [to], миллисекунды. `false` — остановили. Работает быстрее, чем видео идёт. */
    fun make(from: Int, to: Int, isOn: () -> Boolean, onPart: (Double) -> Unit): Boolean {
        val first = (from.toLong() * FilmLook.FPS / 1000).toInt()
        val last = minOf(frames.toLong(), to.toLong() * FilmLook.FPS / 1000).toInt()
        check(first < last && words.isNotEmpty()) { "озвучки нет" }
        val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
        val muxer = MediaMuxer(out.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        val film = Film(codec, muxer)
        var isWhole = false
        try {
            codec.configure(
                MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, FilmLook.SIDE, FilmLook.SIDE).apply {
                    setInteger(MediaFormat.KEY_COLOR_FORMAT, COLOR_FormatSurface)
                    setInteger(MediaFormat.KEY_BIT_RATE, 1_800_000)
                    setInteger(MediaFormat.KEY_FRAME_RATE, FilmLook.FPS)
                    setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 4)
                },
                null, null, MediaCodec.CONFIGURE_FLAG_ENCODE,
            )
            val surface = codec.createInputSurface()
            codec.start()
            FilmCanvas(surface).use { isWhole = draw(it, film, first, last, isOn, onPart) }
            surface.release()
        } finally {
            codec.release()
            runCatching { if (film.track >= 0) muxer.stop() }.onFailure { isWhole = false }
            muxer.release()
            if (!isWhole) out.delete()
        }
        return isWhole
    }

    private fun draw(canvas: FilmCanvas, film: Film, first: Int, last: Int, isOn: () -> Boolean, onPart: (Double) -> Unit): Boolean {
        val brush = FilmBrush(words)
        var light = 0f
        // Кадры перед куском только считаются: движение должно подхватиться с того же места.
        for (frame in maxOf(0, first - RUN_UP) until last) {
            if (!isOn()) return false
            light += (minOf(1f, loudness((frame.toLong() * rate / FilmLook.FPS).toInt()) * 5) - light) * .18f
            val time = (frame * 1000L / FilmLook.FPS).toInt()
            brush.move(time)
            if (frame < first) continue
            brush.draw(time, frame.toFloat() / frames)
            canvas.show(brush.picture, .35f + .5f * light, (frame - first) * 1_000_000_000L / FilmLook.FPS)
            film.drain(0)
            if (frame % FilmLook.FPS == 0) onPart((frame - first).toDouble() / (last - first))
        }
        film.codec.signalEndOfInputStream()
        while (!film.isOver) film.drain(10_000)
        return true
    }

    private fun loudness(from: Int): Float {
        val end = minOf(pcm.limit(), from + rate / FilmLook.FPS)
        if (from >= end) return 0f
        var sum = 0.0
        for (place in from until end) sum += (pcm[place] / 32768.0).let { it * it }
        return sqrt(sum / (end - from)).toFloat()
    }

    /** Кодировщик и файл, куда он пишет. */
    private class Film(val codec: MediaCodec, private val muxer: MediaMuxer) {
        var track = -1
        var isOver = false
        private val about = MediaCodec.BufferInfo()

        fun drain(patience: Long) {
            while (!isOver) {
                val ready = codec.dequeueOutputBuffer(about, patience)
                if (ready == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    track = muxer.addTrack(codec.outputFormat)
                    muxer.start()
                }
                if (ready == MediaCodec.INFO_TRY_AGAIN_LATER) return
                if (ready < 0) continue
                // Описание потока уже есть в самой дорожке.
                if (about.size > 0 && about.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) {
                    muxer.writeSampleData(track, codec.getOutputBuffer(ready)!!, about)
                }
                if (about.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) isOver = true
                codec.releaseOutputBuffer(ready, false)
            }
        }
    }

    companion object {
        private const val RUN_UP = 60

        fun open(sound: File): ShortBuffer {
            check(sound.length() > 1) { "озвучки нет" }
            return RandomAccessFile(sound, "r").use { it.channel.map(FileChannel.MapMode.READ_ONLY, 0, it.length()) }
                .order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
        }
    }
}
