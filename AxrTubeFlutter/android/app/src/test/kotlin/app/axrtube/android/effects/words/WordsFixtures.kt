package app.axrtube.android.effects.words

import java.nio.ByteBuffer
import kotlin.math.max
import kotlin.math.min

/** Шрифт для проверок: каждая буква — прямоугольник, пустые символы ничего не занимают. */
object BlockLetters : Letters {
    override fun width(text: String, size: Float) = text.count { it != '\u200B' } * size * 0.55f

    override fun print(words: List<Printed>, width: Int, height: Int): Ink {
        val pixels = ByteBuffer.allocate(width * height)
        for (word in words) for (index in word.text.indices) {
            if (word.text[index].isWhitespace() || word.text[index] == '\u200B') continue
            val left = (word.x + (index * 0.55f + 0.05f) * word.size).toInt()
            val right = (left + word.size * 0.4f).toInt()
            for (y in max((word.base - word.size * 0.7f).toInt(), 0) until min(word.base.toInt(), height)) {
                for (x in max(left, 0) until min(right, width)) pixels.put(y * width + x, -1)
            }
        }
        return Ink(pixels, width, height)
    }
}

/** Говорит [words] ровным темпом; каждые [each] слов — новая фраза. */
fun speech(words: List<String>, pace: Double = 2.6, each: Int = 9) = Speech(
    words.withIndex().chunked(each) { line -> SpokenPhrase(line.map { it.value }, line.map { it.index / pace }.toDoubleArray()) },
)

val script = speech(List(40) { "Вы можете поддержать это видео лайком и подпиской сегодня".split(" ") }.flatten(), pace = 2.25)
