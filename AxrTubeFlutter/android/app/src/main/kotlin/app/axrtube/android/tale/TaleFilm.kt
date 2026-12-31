package app.axrtube.android.tale

import android.media.MediaCodec
import android.media.MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface
import android.media.MediaCodecInfo.CodecProfileLevel.AACObjectLC
import android.media.MediaFormat
import android.media.MediaMuxer
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.channels.FileChannel
import kotlin.math.sqrt

/** Квадратное видео: готовый голос ([sound]: моно, 16 бит, без заголовка) и текст, который бежит за ним. */
class TaleFilm(private val sound: File, private val rate: Int, private val words: List<FilmWord>, private val out: File) {
    /** Кодировщик и его дорожка в файле. */
    private class Track(val codec: MediaCodec) {
        var number = -1
        var isOver = false
        val about = MediaCodec.BufferInfo()
    }

    /** Файл начинается, когда известны обе дорожки; что вышло раньше, ждёт здесь. */
    private class Waiting(val track: Track, val data: ByteBuffer, val about: MediaCodec.BufferInfo)

    private val muxer = MediaMuxer(out.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
    private val early = ArrayList<Waiting>()
    private var hasBegun = false

    /** `false` — остановили. Работает быстрее, чем видео идёт. */
    fun make(isOn: () -> Boolean, onPart: (Double) -> Unit): Boolean {
        val pcm = RandomAccessFile(sound, "r").use { it.channel.map(FileChannel.MapMode.READ_ONLY, 0, it.length()) }
            .order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
        check(pcm.remaining() > 0 && words.isNotEmpty()) { "озвучки нет" }
        val video = Track(MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC))
        val voice = Track(MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC))
        var isWhole = false
        try {
            voice.codec.configure(
                MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, rate, 1).apply {
                    setInteger(MediaFormat.KEY_AAC_PROFILE, AACObjectLC)
                    setInteger(MediaFormat.KEY_BIT_RATE, 96_000)
                },
                null, null, MediaCodec.CONFIGURE_FLAG_ENCODE,
            )
            video.codec.configure(
                MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, FilmLook.SIDE, FilmLook.SIDE).apply {
                    setInteger(MediaFormat.KEY_COLOR_FORMAT, COLOR_FormatSurface)
                    setInteger(MediaFormat.KEY_BIT_RATE, 1_800_000)
                    setInteger(MediaFormat.KEY_FRAME_RATE, FilmLook.FPS)
                    setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 4)
                },
                null, null, MediaCodec.CONFIGURE_FLAG_ENCODE,
            )
            val surface = video.codec.createInputSurface()
            video.codec.start()
            voice.codec.start()
            FilmCanvas(surface).use { isWhole = draw(it, pcm, video, voice, isOn, onPart) }
            surface.release()
        } finally {
            for (track in listOf(video, voice)) track.codec.release()
            runCatching { if (hasBegun) muxer.stop() }.onFailure { isWhole = false }
            muxer.release()
            if (!isWhole) out.delete()
        }
        return isWhole
    }

    private fun draw(
        canvas: FilmCanvas, pcm: java.nio.ShortBuffer, video: Track, voice: Track, isOn: () -> Boolean, onPart: (Double) -> Unit,
    ): Boolean {
        val brush = FilmBrush(words)
        val count = pcm.limit()
        val frames = ((count.toLong() * FilmLook.FPS + rate - 1) / rate).toInt()
        var said = 0
        var light = 0f
        for (frame in 0 until frames) {
            if (!isOn()) return false
            // Звук идёт немного впереди.
            while (said < count && said < (frame + FilmLook.FPS).toLong() * rate / FilmLook.FPS) said += feed(voice, pcm, said)
            light += (minOf(1f, loudness(pcm, (frame.toLong() * rate / FilmLook.FPS).toInt()) * 5) - light) * .18f
            brush.draw((frame * 1000L / FilmLook.FPS).toInt(), frame.toFloat() / frames)
            canvas.show(brush.picture, .35f + .5f * light, frame * 1_000_000_000L / FilmLook.FPS)
            drain(video, 0)
            drain(voice, 0)
            if (frame % FilmLook.FPS == 0) onPart(frame.toDouble() / frames)
        }
        finish(voice, count)
        video.codec.signalEndOfInputStream()
        while (!video.isOver) drain(video, 10_000)
        while (!voice.isOver) drain(voice, 10_000)
        return true
    }

    private fun feed(voice: Track, pcm: java.nio.ShortBuffer, from: Int): Int {
        val door = voice.codec.dequeueInputBuffer(10_000)
        if (door < 0) return 0.also { drain(voice, 0) }
        val room = voice.codec.getInputBuffer(door)!!.order(ByteOrder.nativeOrder()).asShortBuffer()
        val size = minOf(room.remaining(), pcm.limit() - from)
        val piece = ShortArray(size)
        pcm.duplicate().apply { position(from) }.get(piece)
        room.put(piece)
        voice.codec.queueInputBuffer(door, 0, size * 2, from * 1_000_000L / rate, 0)
        return size
    }

    private fun finish(voice: Track, count: Int) {
        while (true) {
            val door = voice.codec.dequeueInputBuffer(10_000)
            if (door >= 0) return voice.codec.queueInputBuffer(door, 0, 0, count * 1_000_000L / rate, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
            drain(voice, 0)
        }
    }

    private fun drain(track: Track, patience: Long) {
        while (!track.isOver) {
            val ready = track.codec.dequeueOutputBuffer(track.about, patience)
            if (ready == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) begin(track)
            if (ready == MediaCodec.INFO_TRY_AGAIN_LATER) return
            if (ready < 0) continue
            val about = track.about
            val data = track.codec.getOutputBuffer(ready)!!
            // Описание потока уже есть в самой дорожке.
            if (about.size > 0 && about.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) write(track, data, about)
            if (about.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) track.isOver = true
            track.codec.releaseOutputBuffer(ready, false)
        }
    }

    private val known = HashSet<Track>()

    private fun begin(track: Track) {
        track.number = muxer.addTrack(track.codec.outputFormat)
        known += track
        if (known.size < 2) return
        muxer.start()
        hasBegun = true
        early.forEach { muxer.writeSampleData(it.track.number, it.data, it.about) }
        early.clear()
    }

    private fun write(track: Track, data: ByteBuffer, about: MediaCodec.BufferInfo) {
        data.position(about.offset).limit(about.offset + about.size)
        if (hasBegun) return muxer.writeSampleData(track.number, data, about)
        val copy = ByteBuffer.allocate(about.size).apply { put(data); flip() }
        early += Waiting(track, copy, MediaCodec.BufferInfo().apply { set(0, about.size, about.presentationTimeUs, about.flags) })
    }

    private fun loudness(pcm: java.nio.ShortBuffer, from: Int): Float {
        val end = minOf(pcm.limit(), from + rate / FilmLook.FPS)
        if (from >= end) return 0f
        var sum = 0.0
        for (place in from until end) sum += (pcm[place] / 32768.0).let { it * it }
        return sqrt(sum / (end - from)).toFloat()
    }
}
