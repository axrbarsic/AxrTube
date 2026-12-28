package app.axrtube.android.film

import androidx.media3.extractor.ExtractorInput
import androidx.media3.extractor.ForwardingExtractorInput

/**
 * Указатель в конце AVI. Media3 знает по нему только номер куска звука и считает все куски равными, а первый часто
 * в десять раз длиннее: весь звук тогда спешит на полсекунды. Здесь видно, сколько байт звука лежит до каждого куска.
 */
class AviIndex private constructor(private val places: LongArray, private val before: LongArray, private val first: Long) {
    private var shift = 0L

    /** [place] — где в файле на самом деле начинается самый первый кусок указателя. */
    fun align(place: Long) {
        shift = place - first
    }

    /** Сколько байт звука идёт до куска, чьи данные лежат с места [place]; `null`, если такого куска нет. */
    fun soundBefore(place: Long): Long? = places.binarySearch(place - HEADER - shift).takeIf { it >= 0 }?.let(before::get)

    companion object {
        private const val ENTRY = 16
        private const val HEADER = 8

        /** `null`, если это не указатель или звука в нём нет. Дорожек звука бывает несколько, нужна [stream]. */
        fun read(data: ByteArray, from: Int, size: Int, stream: Int): AviIndex? {
            if (size < ENTRY || size % ENTRY != 0 || !isChunk(data, from)) return null
            val places = LongArray(size / ENTRY)
            val before = LongArray(size / ENTRY)
            var count = 0
            var sum = 0L
            var first = Long.MAX_VALUE
            for (at in from until from + size step ENTRY) {
                val place = number(data, at + 8)
                if (isChunk(data, at)) first = minOf(first, place)
                if (!isSound(data, at) || (data[at] - ZERO) * 10 + (data[at + 1] - ZERO) != stream) continue
                places[count] = place
                before[count++] = sum
                sum += number(data, at + 12)
            }
            return if (count == 0) null else AviIndex(places.copyOf(count), before.copyOf(count), first)
        }

        private const val ZERO = '0'.code

        private fun isSound(data: ByteArray, at: Int) = data[at + 2] == 'w'.code.toByte() && data[at + 3] == 'b'.code.toByte()

        private fun isChunk(data: ByteArray, at: Int) = isSound(data, at) ||
            data[at + 2] == 'd'.code.toByte() && (data[at + 3] == 'c'.code.toByte() || data[at + 3] == 'b'.code.toByte())

        private fun number(data: ByteArray, at: Int): Long =
            (0..3).fold(0L) { sum, byte -> sum or ((data[at + byte].toLong() and 0xFF) shl (8 * byte)) }
    }
}

/** Подсматривает указатель, пока его читает Media3. */
class IndexSpy(val input: ExtractorInput, private val seen: (data: ByteArray, from: Int, size: Int) -> Unit) :
    ForwardingExtractorInput(input) {
    override fun readFully(target: ByteArray, offset: Int, length: Int) {
        super.readFully(target, offset, length)
        seen(target, offset, length)
    }
}
