package app.axrtube.android.effects.words

import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min

/** Слова одного экрана «Монолита», набранные на общей картинке с запасом чёткости: на экране они растут и сжимаются. */
class WallInk private constructor(
    val ink: Ink,
    /** Место каждого слова на картинке в долях её размера, по четыре числа. */
    val places: FloatArray,
) {
    companion object {
        /** Рамка слова в долях размера букв: выше базовой линии и ниже неё. Те же числа в `wall_letter.vert`. */
        private const val ABOVE = 0.96f
        private const val BELOW = 0.28f

        /** Поле вокруг слова, чтобы соседи по картинке не просвечивали. */
        private const val GAP = 6
        private const val WIDEST = 2048
        private const val RESERVE = 1.2f

        /** Ширина слова при размере букв в одну точку. */
        fun measure(letters: Letters): (String) -> Float = { letters.width(it, 40f) / 40 }

        /** @param tallest выше этого картинку видеочип не примет. */
        fun of(page: WallPlan.Page, plan: WallPlan, density: Float, letters: Letters, tallest: Int = 8192): WallInk? {
            val printed = ArrayList<Printed>()
            val spots = ArrayList<IntArray>()
            var x = GAP
            var top = GAP
            var tall = 0
            for (row in page.rows) for (index in row.words) {
                val word = plan.words[index]
                val size = min(row.fontSize * density * RESERVE, (WIDEST - GAP * 2) / word.width)
                val wide = min(ceil(word.width * size).toInt(), WIDEST - GAP * 2)
                val high = ceil(size * (ABOVE + BELOW)).toInt()
                if (x + wide + GAP > WIDEST) {
                    x = GAP
                    top += tall + GAP
                    tall = 0
                }
                printed += Printed(word.text, size, x.toFloat(), top + size * ABOVE)
                spots += intArrayOf(x, top, wide, high)
                x += wide + GAP
                tall = max(tall, high)
            }
            val height = top + tall + GAP
            if (printed.isEmpty() || height > tallest) return null
            val places = FloatArray(spots.size * 4) { spots[it / 4][it % 4] / (if (it % 2 == 0) WIDEST else height).toFloat() }
            return WallInk(letters.print(printed, WIDEST, height), places)
        }
    }
}
