package app.axrtube.android.effects.words

import kotlin.math.abs
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sqrt

/**
 * Раскладка «Монолита»: текст идёт сплошняком, без абзацев. Каждая строка занимает всю ширину,
 * а строки вместе — всю высоту. Размер букв у каждой строки свой и зависит от того, сколько слов досталось экрану.
 */
class WallPlan(speech: Speech, val area: Area, measure: (String) -> Float) {
    /** Куда набирать и где стоят кнопки, которые первая строка обходит. */
    data class Area(val fullWidth: Float, val fullHeight: Float, val cornerWidth: Float = 0f, val cornerHeight: Float = 0f) {
        val width get() = max(fullWidth - SIDE * 2, 1f)
        val height get() = max(fullHeight - EDGE * 2, 1f)

        /** Обычный размер букв. От него раскладка отступает, когда слов меньше или больше. */
        val fontSize get() = (sqrt(width * height) * 0.1f).coerceIn(20f, 46f)

        /** Строка, начатая на этой высоте: рядом с кнопками она короче. */
        fun widthAt(top: Float) = if (top < cornerHeight - 6) max(width - cornerWidth, width * 0.4f) else width

        companion object {
            const val SIDE = 8f
            const val EDGE = 4f
        }
    }

    /** @property width ширина при размере букв в одну точку. */
    class Word(val line: Int, val text: String, val start: Double, val width: Float)
    class Row(val words: IntRange, val fontSize: Float, val width: Float)
    class Page(val words: IntRange, val rows: List<Row>)

    val words: List<Word>
    val pages: List<Page>

    init {
        val known = HashMap<String, Float>()
        // Реплики изредка заходят друг на друга, а искать слово по времени можно только в порядке.
        var last = Double.NEGATIVE_INFINITY
        words = speech.phrases.flatMapIndexed { line, phrase ->
            phrase.words.mapIndexed { index, text ->
                last = max(last, phrase.starts[index])
                Word(line, text, last, known.getOrPut(text) { max(measure(text), 0.2f) })
            }
        }
        pages = buildList {
            var first = 0
            while (first < words.size) {
                val page = WallTypesetter(words, area).page(first)
                add(page)
                first = page.words.last + 1
            }
        }
    }

    /** Последнее начавшееся слово. */
    fun wordAt(time: Double): Int? = (firstAfter(words.size) { words[it].start > time } - 1).takeIf { it >= 0 }

    fun pageOf(word: Int) = max(firstAfter(pages.size) { pages[it].words.first > word } - 1, 0)

    /** Экран сменяется чуть раньше первого своего слова, чтобы глаз успел за голосом. */
    fun pageAt(time: Double): Int {
        val word = wordAt(time) ?: return 0
        val page = pageOf(word)
        val next = word + 1
        if (next >= words.size || word != pages[page].words.last) return page
        val last = words[word].start
        val soon = words[next].start
        return if (time >= max(soon - 0.35, (last + soon) / 2)) page + 1 else page
    }

    companion object {
        /** Пробел в долях размера букв. */
        const val SPACE = 0.25f
    }
}

/** Перебирает, где закончить экран и где перенести строки, и берёт самый ровный вариант. */
private class WallTypesetter(private val words: List<WallPlan.Word>, private val area: WallPlan.Area) {
    private class Step(val cost: Float, val height: Float, val from: Int)

    fun page(first: Int): WallPlan.Page {
        var limit = min(words.size, first + MOST_WORDS)
        (first + 1 until limit).firstOrNull { words[it].start - words[it - 1].start > SILENCE }?.let { limit = it }
        val count = limit - first
        val ideal = area.fontSize * ease(first, min(limit, first + 24))
        val mostRows = min(count, (area.height / ideal * 1.6f).toInt() + 1)
        val table = Array(mostRows + 1) { arrayOfNulls<Step>(count + 1) }
        table[0][0] = Step(0f, 0f, 0)
        var best = Float.POSITIVE_INFINITY
        var bestRows = 0
        var bestEnd = 0
        for (row in 1..mostRows) {
            for (start in 0 until count) table[row - 1][start]?.let { extend(it, table[row], first, start, count, ideal) }
            for (end in 1..count) {
                val step = table[row][end] ?: continue
                // Буквы можно чуть вытянуть или сплющить, но заметно это быть не должно.
                val stretch = ln(area.height / step.height)
                val cost = step.cost / row + min(stretch * stretch * 9, 2 + abs(stretch)) + ending(first + end, limit, isCut = count == MOST_WORDS)
                if (cost < best) {
                    best = cost
                    bestRows = row
                    bestEnd = end
                }
            }
        }
        if (bestRows == 0) return WallPlan.Page(first until limit, listOf(WallPlan.Row(first until limit, ideal, area.width)))
        return WallPlan.Page(first until first + bestEnd, rows(table, first, bestRows, bestEnd))
    }

    /** Все строки, которые можно начать после [before]. */
    private fun extend(before: Step, into: Array<Step?>, first: Int, start: Int, count: Int, ideal: Float) {
        val room = area.widthAt(before.height)
        var width = 0f
        for (end in start + 1..min(count, start + LONGEST_ROW)) {
            width += words[first + end - 1].width + if (end > start + 1) WallPlan.SPACE else 0f
            val size = room / width
            val off = ln(size / ideal)
            val cost = before.cost + off * off + if (off > 0.8f) 60 * (off - 0.8f) else 0f
            if (cost < (into[end]?.cost ?: Float.POSITIVE_INFINITY)) into[end] = Step(cost, before.height + size, start)
        }
    }

    private fun rows(table: Array<Array<Step?>>, first: Int, count: Int, last: Int): List<WallPlan.Row> {
        val rows = ArrayDeque<WallPlan.Row>()
        var end = last
        for (row in count downTo 1) {
            val step = table[row][end] ?: break
            val line = first + step.from until first + end
            val width = line.sumOf { words[it].width.toDouble() }.toFloat() + WallPlan.SPACE * (end - step.from - 1)
            val room = area.widthAt(table[row - 1][step.from]?.height ?: 0f)
            rows.addFirst(WallPlan.Row(line, room / width, room))
            end = step.from
        }
        return rows
    }

    /** Быстрая речь набирается мельче, неторопливая крупнее. */
    private fun ease(from: Int, to: Int): Float {
        val span = words[to - 1].start - words[from].start
        if (to - from <= 5 || span <= 0) return 1f
        return ((to - from - 1) / span / 2.4).pow(-0.3).coerceIn(0.84, 1.22).toFloat()
    }

    /** Экран лучше закончить вместе с предложением и не оставлять следующему пару слов. */
    private fun ending(end: Int, limit: Int, isCut: Boolean): Float {
        if (end >= limit) return 0f
        val orphans = if (!isCut && limit - end < 7) 0.6f else 0f
        if (words[end - 1].text.lastOrNull()?.let { it in ".!?…" } == true) return orphans
        return orphans + if (words[end].line != words[end - 1].line) 0.015f else 0.03f
    }

    private companion object {
        /** Молчание, после которого текст начинается с нового экрана. */
        const val SILENCE = 5.0
        const val LONGEST_ROW = 12
        const val MOST_WORDS = 120
    }
}
