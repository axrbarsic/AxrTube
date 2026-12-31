package app.axrtube.android.dub

import android.media.MediaCodec
import android.media.MediaFormat
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** Речь, которую iPhone сжал для телевизора кодеком Opus: `AXRO`, а за ним куски, перед каждым два байта с размером. */
object OpusPack {
    private const val RATE = 48_000
    private const val WAIT = 10_000L

    /** Столько отсчётов в начале — разгон кодека, а не речь. */
    private const val SKIP = 312
    private val mark = "AXRO".toByteArray()

    fun isOurs(data: ByteArray) = data.size > mark.size && mark.indices.all { data[it] == mark[it] }

    /** Где лежит каждый кусок. */
    fun parts(data: ByteArray): List<IntRange> = buildList {
        var place = mark.size
        while (place + 2 <= data.size) {
            val size = (data[place].toInt() and 0xFF shl 8) or (data[place + 1].toInt() and 0xFF)
            place += 2
            if (size == 0 || place + size > data.size) return@buildList
            add(place until place + size)
            place += size
        }
    }

    fun unpack(data: ByteArray): Pair<ShortArray, Int> {
        val parts = parts(data)
        if (parts.isEmpty()) return ShortArray(0) to 0
        val format = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_OPUS, RATE, 1)
        format.setByteBuffer("csd-0", ByteBuffer.wrap(head()))
        for ((place, length) in listOf(SKIP * 1_000_000_000L / RATE, 80_000_000L).withIndex()) {
            format.setByteBuffer("csd-${place + 1}", ByteBuffer.allocate(8).order(ByteOrder.nativeOrder()).putLong(length).apply { flip() })
        }
        val codec = MediaCodec.createDecoderByType(MediaFormat.MIMETYPE_AUDIO_OPUS)
        try {
            codec.configure(format, null, null, 0)
            codec.start()
            return Adts.decode(codec, data, parts) to RATE
        } finally {
            codec.release()
        }
    }

    /** Описание потока: один канал, разгон, исходная частота. */
    private fun head(): ByteArray = ByteBuffer.allocate(19).order(ByteOrder.LITTLE_ENDIAN)
        .put("OpusHead".toByteArray()).put(1).put(1).putShort(SKIP.toShort()).putInt(24_000).putShort(0).put(0).array()
}
