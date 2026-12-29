package app.axrtube.android.parcel

import java.nio.ByteBuffer
import java.util.zip.Deflater
import java.util.zip.Inflater

/**
 * Сжатие на ходу. Фото, видео и архивы уже сжаты, поэтому жмём только то, что от этого заметно уменьшается.
 * Вид сжатия — обычный deflate, его понимают все системы.
 */
class Packing(item: Item) {
    private var isWorth = item.size >= LEAST && item.path.substringAfterLast('.').lowercase() !in packed

    /** Готовое тело сообщения; `null` — слать как есть. Не ужалось хотя бы на шестую часть — остаток файла не пробуем. */
    fun pack(data: ByteArray, count: Int): ByteArray? {
        if (!isWorth) return null
        val out = ByteArray(4 + count * 5 / 6)
        ByteBuffer.wrap(out).putInt(count)
        val press = Deflater(Deflater.BEST_SPEED, true)
        try {
            press.setInput(data, 0, count)
            press.finish()
            val size = press.deflate(out, 4, out.size - 4)
            isWorth = press.finished()
            return if (isWorth) out.copyOf(4 + size) else null
        } finally {
            press.end()
        }
    }

    companion object {
        private const val LEAST = 256
        private val packed = setOf(
            "jpg", "jpeg", "heic", "heif", "png", "gif", "webp", "avif", "mp4", "mov", "m4v", "mkv", "avi", "webm", "ts", "mp3", "m4a", "aac",
            "flac", "ogg", "opus", "zip", "7z", "rar", "gz", "xz", "bz2", "zst", "dmg", "pkg", "apk", "ipa", "docx", "xlsx", "pptx", "epub", "aar",
        )

        fun unpack(body: ByteArray): ByteArray? {
            if (body.size <= 4) return null
            val size = ByteBuffer.wrap(body).getInt()
            if (size !in 1..Line.PIECE) return null
            val out = ByteArray(size)
            val tool = Inflater(true)
            return try {
                tool.setInput(body, 4, body.size - 4)
                var done = 0
                while (done < size) done += tool.inflate(out, done, size - done).also { if (it == 0) return null }
                // Длиннее обещанного — значит, испорчено.
                out.takeIf { tool.finished() || tool.inflate(ByteArray(1)) == 0 && tool.finished() }
            } catch (_: java.util.zip.DataFormatException) {
                null
            } finally {
                tool.end()
            }
        }
    }
}
