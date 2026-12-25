package app.axrtube.android.effects.words

import kotlin.math.max
import kotlin.math.min

/**
 * Кусок стенограммы, набранный на одной картинке: несколько фраз до звучащей и после неё.
 * Перебирается, только когда звучащая фраза подходит к краю куска.
 */
class SheetPage(
    val style: SheetStyle,
    /** Номера фраз на куске. */
    val lines: IntRange,
    val width: Float,
    val height: Float,
    /** Место каждого слова: по фразам, начиная с первой на куске. */
    val words: List<List<Box>>,
    val ink: Ink,
) {
    /** Хватит ли этого куска, когда звучит фраза [line]. */
    fun covers(line: Int, count: Int) = line in lines && (lines.first == 0 || line - lines.first >= RESERVE) &&
        (lines.last == count - 1 || lines.last - line >= RESERVE)

    fun place(line: Int, word: Int): Box? = words.getOrNull(line - lines.first)?.getOrNull(word)

    fun lineAt(y: Float): Int? =
        words.indexOfFirst { row -> row.isNotEmpty() && y < row.last().bottom + style.lineGap / 2 }.takeIf { it >= 0 }?.plus(lines.first)

    companion object {
        private const val BEFORE = 5
        private const val RESERVE = 3
        const val MARGIN = 18f

        /** @param tallest выше этого картинку видеочип не примет: тогда буквы печатаются чуть грубее. */
        fun around(line: Int, speech: Speech, width: Float, density: Float, style: SheetStyle, letters: Letters, tallest: Int = 8192): SheetPage? {
            if (line !in speech.phrases.indices || width <= MARGIN * 4 || density <= 0) return null
            val lines = max(0, line - BEFORE)..min(speech.phrases.lastIndex, line + style.after)
            val space = letters.width(" ", style.fontSize)
            var top = 0f
            val placed = speech.phrases.slice(lines).map { phrase ->
                var x = MARGIN
                phrase.words.map { word ->
                    val length = letters.width(word, style.fontSize)
                    if (x > MARGIN && x + length > width - MARGIN) {
                        x = MARGIN
                        top += style.rowHeight
                    }
                    Box(x, top, length, style.rowHeight).also { x += length + space }
                }.also { top += style.rowHeight + style.lineGap }
            }
            val scale = min(density, tallest / top)
            val printed = speech.phrases.slice(lines).zip(placed).flatMap { (phrase, boxes) ->
                phrase.words.zip(boxes) { word, box -> Printed(word, style.fontSize * scale, box.x * scale, (box.y + style.rowHeight * 0.72f) * scale) }
            }
            val ink = letters.print(printed, max((width * scale).toInt(), 1), max((top * scale).toInt(), 1))
            return SheetPage(style, lines, width, top, placed, ink)
        }
    }
}
