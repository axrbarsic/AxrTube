package app.axrtube.android.effects.words

import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min
import kotlin.random.Random

/** Размеры сцены: где горизонт, как высоко глаза над водой и как далеко до букв. */
data class SeaPlace(val width: Float, val height: Float) {
    private val isStage get() = height > 500
    val horizon get() = height * if (isStage) 0.60f else 0.66f
    val deck get() = height * if (isStage) 0.085f else 0.13f
    val distance get() = max(width * 1.15f, height * 0.75f)
    val largestFont get() = if (isStage) 62f else 40f

    /** Поперечник искры. */
    val spark get() = if (isStage) 1.9f else 1.25f
}

/**
 * Фраза, разложенная на искры: где стоит каждая и какому слову принадлежит.
 * Ноль координат — у горизонта посередине экрана, вверх положительные, вглубь тоже.
 */
class SeaText private constructor(
    /** По четыре числа: место искры и номер её слова. */
    val sparks: FloatArray,
    /** Середина каждого слова: от неё оно раздувается. */
    val centers: FloatArray,
    /** Толщина букв. */
    val depth: Float,
) {
    private class Placed(val text: String, var x: Float, val width: Float, val row: Int)
    private class Rows(val words: List<Placed>, val count: Int, val font: Float) {
        val pitch get() = font * 1.22f
    }

    /** Точки букв: место и номер слова. */
    private class Dots {
        var places = FloatArray(4096)
        var size = 0

        fun add(x: Float, y: Float, word: Int) {
            if (size + 3 > places.size) places = places.copyOf(places.size * 2)
            places[size++] = x
            places[size++] = y
            places[size++] = word.toFloat()
        }
    }

    companion object {
        /** Столько искр складывают одну фразу. */
        const val SPARKS = 56_000
        const val MOST_WORDS = 48
        private const val MARGIN = 22f
        private const val DENSITY = 2f
        private const val PAD = 4

        fun of(phrase: SpokenPhrase, place: SeaPlace, letters: Letters, count: Int = SPARKS): SeaText? {
            val rows = fit(phrase.words.take(MOST_WORDS), place, letters) ?: return null
            val height = rows.pitch * rows.count
            // Фраза висит над самой водой, а короткая чуть приподнята к середине неба.
            val bottom = 12 - place.deck + max(place.horizon - 14 - height, 0f) * 0.42f
            val ink = Dots()
            val edges = Dots()
            val centers = FloatArray(rows.words.size * 4)
            rows.words.forEachIndexed { index, word ->
                val left = word.x - place.width / 2
                val base = bottom + height - (word.row + 1) * rows.pitch + rows.pitch * 0.28f
                centers[index * 4] = left + word.width / 2
                centers[index * 4 + 1] = base + rows.font * 0.3f
                collect(word, index, left, base, rows.font, letters, ink, edges)
            }
            if (ink.size == 0) return null
            return SeaText(scatter(ink, edges, rows.font * 0.24f, count), centers, rows.font * 0.24f)
        }

        /** Каждое слово печатается отдельно: так точка знает своего хозяина. */
        private fun collect(word: Placed, index: Int, left: Float, base: Float, font: Float, letters: Letters, ink: Dots, edges: Dots) {
            val line = ceil(font * 1.1f * DENSITY)
            val page = letters.print(
                listOf(Printed(word.text, font * DENSITY, PAD.toFloat(), line)),
                ceil(word.width * DENSITY).toInt() + PAD * 2, ceil(font * 1.6f * DENSITY).toInt(),
            )
            for (y in 0 until page.height) for (x in 0 until page.width) {
                if (page.at(x, y) <= 100) continue
                val across = left + (x - PAD) / DENSITY
                val up = base + (line - y) / DENSITY
                ink.add(across, up, index)
                if (isEdge(page, x, y)) edges.add(across, up, index)
            }
        }

        private fun isEdge(page: Ink, x: Int, y: Int): Boolean {
            if (x == 0 || y == 0 || x == page.width - 1 || y == page.height - 1) return true
            return min(min(page.at(x - 1, y), page.at(x + 1, y)), min(page.at(x, y - 1), page.at(x, y + 1))) < 100
        }

        private fun scatter(ink: Dots, edges: Dots, depth: Float, count: Int): FloatArray {
            val half = depth / 2
            val sparks = FloatArray(count * 4)
            for (index in 0 until count) {
                // Лицо буквы, её задняя сторона и стенки между ними.
                val isWall = index % 10 < 5 && edges.size > 0
                val pile = if (isWall) edges else ink
                val at = ((index * 7919L + Random.nextInt(97)) % (pile.size / 3)).toInt() * 3
                sparks[index * 4] = pile.places[at] + Random.nextFloat() / DENSITY
                sparks[index * 4 + 1] = pile.places[at + 1] - Random.nextFloat() / DENSITY
                sparks[index * 4 + 2] = if (isWall) (Random.nextFloat() - 0.5f) * depth else if (index % 10 < 9) -half else half
                sparks[index * 4 + 3] = pile.places[at + 2]
            }
            return sparks
        }

        /** Самый крупный шрифт, при котором фраза помещается в небо над морем. */
        private fun fit(words: List<String>, place: SeaPlace, letters: Letters): Rows? {
            if (words.isEmpty()) return null
            val room = place.width - MARGIN * 2
            val sky = place.horizon + place.deck - 22
            var size = place.largestFont
            while (size > 12) {
                val rows = set(words, size, place.width, letters)
                if (rows.count * rows.pitch <= sky && rows.words.all { it.width <= room }) return rows
                size -= 1.5f
            }
            return set(words, 12f, place.width, letters)
        }

        private fun set(words: List<String>, size: Float, width: Float, letters: Letters): Rows {
            val space = size * 0.36f
            val placed = ArrayList<Placed>()
            var x = 0f
            var row = 0
            fun center() = placed.filter { it.row == row }.forEach { it.x += (width - (x - space)) / 2 }
            for (word in words) {
                val length = letters.width(word, size)
                if (x > 0 && x + length > width - MARGIN * 2) {
                    center()
                    x = 0f
                    row++
                }
                placed += Placed(word, x, length, row)
                x += length + space
            }
            center()
            return Rows(placed, row + 1, size)
        }
    }
}
