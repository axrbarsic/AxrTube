package app.axrtube.android.effects.words

import kotlin.math.max
import kotlin.math.min

/** Что стоит над морем в эту секунду: целая фраза или ничего, если прежняя уже рассыпалась. */
data class SeaCue(val line: Int? = null, val word: Int? = null) {
    companion object {
        /** За столько секунд до первого слова искры начинают слетаться. */
        private const val LEAD = 0.72

        /** Фраза успевает рассыпаться за столько до начала следующей. */
        private const val BREATH = 0.5

        fun at(time: Double, lines: List<SpokenPhrase>): SeaCue {
            val index = firstAfter(lines.size) { rise(it, lines) > time } - 1
            if (index < 0 || time >= fall(index, lines)) return SeaCue()
            return SeaCue(index, lines[index].wordAt(time))
        }

        /** Новая фраза собирается, только когда прежнюю отпустили. */
        fun rise(index: Int, lines: List<SpokenPhrase>): Double {
            val start = lines[index].start - LEAD
            return if (index > 0) max(start, fall(index - 1, lines) + 0.06) else start
        }

        /** Последнее слово договорили. В быстрой речи ему остаётся хотя бы половина времени до следующей фразы. */
        fun fall(index: Int, lines: List<SpokenPhrase>): Double {
            val last = lines[index].starts.last()
            val spoken = last + min(0.35 + 0.06 * lines[index].words.last().length, 1.0)
            val next = lines.getOrNull(index + 1)?.start ?: return spoken
            return min(spoken, max(next - BREATH, last + max(next - last, 0.0) * 0.5))
        }
    }
}
