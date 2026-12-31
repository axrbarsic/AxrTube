package app.axrtube.android.dub

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** Сжимает фразу для дороги к телевизору: по Bluetooth несжатый звук шёл бы дольше, чем звучит. */
object Adts {
    private const val RATE = 22_050
    private const val BITS = 24_000
    private const val WAIT = 10_000L
    private val rates = listOf(96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000)

    fun pack(sound: ShortArray, rate: Int): ByteArray {
        val times = maxOf(1, rate / RATE)
        return encode(thin(sound, times), rate / times)
    }

    /** Оставляет один отсчёт из [times], среднее по соседям: речи этого хватает. */
    fun thin(sound: ShortArray, times: Int): ShortArray =
        if (times == 1) sound
        else ShortArray(sound.size / times) { place ->
            var sum = 0
            for (step in 0 until times) sum += sound[place * times + step]
            (sum / times).toShort()
        }

    /** Заголовок перед каждым куском AAC: по нему телевизор узнаёт частоту и границы. */
    fun head(size: Int, rate: Int): ByteArray {
        val all = size + 7
        val place = rates.indexOf(rate)
        return byteArrayOf(
            0xFF.toByte(), 0xF1.toByte(), (0x40 or (place shl 2)).toByte(), (0x40 or (all shr 11)).toByte(),
            (all shr 3).toByte(), ((all and 7 shl 5) or 0x1F).toByte(), 0xFC.toByte(),
        )
    }

    /** Куски AAC без заголовков: где начинается каждый и сколько весит. */
    fun parts(data: ByteArray): List<IntRange> = buildList {
        var place = 0
        while (place + 7 <= data.size) {
            fun at(step: Int) = data[place + step].toInt() and 0xFF
            val size = (at(3) and 3 shl 11) or (at(4) shl 3) or (at(5) shr 5)
            if (at(0) != 0xFF || size <= 7 || place + size > data.size) return@buildList
            // Без суммы заголовок занимает семь байт, с ней девять.
            add(place + (if (at(1) and 1 == 1) 7 else 9) until place + size)
            place += size
        }
    }

    /**
     * Телевизор: из сжатой фразы снова отсчёты и их частота. Общий разбор файлов здесь лишний: на каждый кусок
     * он ходит в другую программу.
     */
    fun unpack(data: ByteArray): Pair<ShortArray, Int> {
        if (OpusPack.isOurs(data)) return OpusPack.unpack(data)
        val parts = parts(data)
        if (parts.isEmpty()) return ShortArray(0) to 0
        val place = data[2].toInt() and 0xFF shr 2 and 15
        val rate = rates[place]
        val format = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, rate, 1)
        // Описание потока: AAC LC, частота, один канал.
        val about = (2 shl 11) or (place shl 7) or (1 shl 3)
        format.setByteBuffer("csd-0", ByteBuffer.wrap(byteArrayOf((about shr 8).toByte(), about.toByte())))
        val codec = MediaCodec.createDecoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
        try {
            codec.configure(format, null, null, 0)
            codec.start()
            return decode(codec, data, parts) to rate
        } finally {
            codec.release()
        }
    }

    fun decode(codec: MediaCodec, data: ByteArray, parts: List<IntRange>): ShortArray {
        val about = MediaCodec.BufferInfo()
        var sound = ShortArray(parts.size * 1024)
        var held = 0
        var next = 0
        while (true) {
            // Отдаём всё, что берут, и только потом ждём.
            while (next <= parts.size) {
                val door = codec.dequeueInputBuffer(0)
                if (door < 0) break
                val part = parts.getOrNull(next)
                if (part != null) codec.getInputBuffer(door)!!.put(data, part.first, part.count())
                codec.queueInputBuffer(door, 0, part?.count() ?: 0, next * 1000L, if (part == null) MediaCodec.BUFFER_FLAG_END_OF_STREAM else 0)
                next++
            }
            val ready = codec.dequeueOutputBuffer(about, WAIT)
            if (ready < 0) continue
            val piece = codec.getOutputBuffer(ready)!!.apply { position(about.offset).limit(about.offset + about.size) }
                .slice().order(ByteOrder.nativeOrder()).asShortBuffer()
            val count = piece.remaining()
            if (held + count > sound.size) sound = sound.copyOf(held + count)
            piece.get(sound, held, count)
            held += count
            codec.releaseOutputBuffer(ready, false)
            if (about.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return sound.copyOf(held)
        }
    }

    private fun encode(sound: ShortArray, rate: Int): ByteArray {
        val kind = MediaFormat.MIMETYPE_AUDIO_AAC
        val format = MediaFormat.createAudioFormat(kind, rate, 1).apply {
            setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
            setInteger(MediaFormat.KEY_BIT_RATE, BITS)
        }
        val codec = MediaCodec.createEncoderByType(kind)
        val out = ByteArrayOutputStream()
        try {
            codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            codec.start()
            val about = MediaCodec.BufferInfo()
            var place = 0
            var isRead = false
            while (true) {
                if (!isRead) {
                    val door = codec.dequeueInputBuffer(WAIT)
                    if (door >= 0) {
                        val room = codec.getInputBuffer(door)!!.order(ByteOrder.nativeOrder()).asShortBuffer()
                        val count = minOf(room.remaining(), sound.size - place)
                        room.put(sound, place, count)
                        isRead = place + count == sound.size
                        codec.queueInputBuffer(
                            door, 0, count * 2, place * 1_000_000L / rate, if (isRead) MediaCodec.BUFFER_FLAG_END_OF_STREAM else 0,
                        )
                        place += count
                    }
                }
                val ready = codec.dequeueOutputBuffer(about, WAIT)
                if (ready < 0) continue
                if (about.size > 0 && about.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) {
                    val piece = ByteArray(about.size)
                    codec.getOutputBuffer(ready)!!.apply { position(about.offset) }.get(piece)
                    out.write(head(piece.size, rate))
                    out.write(piece)
                }
                codec.releaseOutputBuffer(ready, false)
                if (about.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return out.toByteArray()
            }
        } finally {
            codec.release()
        }
    }
}
