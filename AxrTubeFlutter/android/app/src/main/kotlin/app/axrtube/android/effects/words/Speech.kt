package app.axrtube.android.effects.words

/** Фраза бегущей стенограммы и начало каждого её слова в секундах. */
class SpokenPhrase(val words: List<String>, val starts: DoubleArray) {
    val start get() = starts.firstOrNull() ?: 0.0

    /** Последнее начавшееся слово. */
    fun wordAt(time: Double): Int? = starts.indexOfLast { it <= time }.takeIf { it >= 0 }
}

/** Вся стенограмма ролика. Разбивает её на фразы Dart, сюда она приходит готовой. */
class Speech(val phrases: List<SpokenPhrase>) {
    /** Последняя начавшаяся фраза. */
    fun lineAt(time: Double): Int? = (firstAfter(phrases.size) { phrases[it].start > time } - 1).takeIf { it >= 0 }

    companion object {
        val empty = Speech(emptyList())

        fun read(news: List<*>) = Speech(
            news.filterIsInstance<Map<*, *>>().mapNotNull { phrase ->
                val words = (phrase["words"] as? List<*>)?.filterIsInstance<String>().orEmpty()
                val starts = phrase["starts"] as? DoubleArray ?: return@mapNotNull null
                if (words.isEmpty() || words.size != starts.size) null else SpokenPhrase(words, starts)
            },
        )
    }
}

/** Первый номер, для которого условие выполнено; до него оно не выполнено ни разу. */
internal inline fun firstAfter(count: Int, isAfter: (Int) -> Boolean): Int {
    var low = 0
    var high = count
    while (low < high) {
        val middle = (low + high) / 2
        if (isAfter(middle)) high = middle else low = middle + 1
    }
    return low
}

/** Прямоугольник в точках экрана, начало слева сверху. */
data class Box(val x: Float, val y: Float, val width: Float, val height: Float) {
    val right get() = x + width
    val bottom get() = y + height
    val middleX get() = x + width / 2
    val middleY get() = y + height / 2

    companion object {
        val zero = Box(0f, 0f, 0f, 0f)
    }
}
