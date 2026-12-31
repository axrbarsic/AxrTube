package app.axrtube.android.tale

import android.graphics.RectF

/** Слово видео: когда звучит, миллисекунды, и как стоит в тексте. */
class FilmWord(val text: String, val at: Int, val isJoined: Boolean, val startsParagraph: Boolean)

/** Размеры квадрата. Те же числа в `FilmPlan.swift`. */
object FilmLook {
    const val SIDE = 1080
    const val FPS = 30
    const val MARGIN = 84f
    const val LINE = 96f
    const val PARAGRAPH = 44f
    const val FONT = 66f
    const val SPACE = 24f
    const val HALO = 11f

    /** Здесь держится строка, которую читают, если считать сверху. */
    const val EYE = 470f
    const val FADE = 230f
}

/** Где на длинной ленте стоит каждое слово. [measure] — ширина слова. */
class FilmLayout(private val words: List<FilmWord>, measure: (String) -> Float) {
    class Place(val line: Int, val rect: RectF)

    val places: List<Place>

    init {
        val room = FilmLook.SIDE - FilmLook.MARGIN * 2
        val all = ArrayList<Place>()
        var x = 0f
        var y = 0f
        var row = 0
        for (word in words) {
            val size = measure(word.text)
            val gap = if (word.isJoined || x == 0f) 0f else FilmLook.SPACE
            val isNew = word.startsParagraph && all.isNotEmpty()
            if (isNew || x > 0 && x + gap + size > room) {
                x = 0f
                y += FilmLook.LINE + if (isNew) FilmLook.PARAGRAPH else 0f
                row++
            } else {
                x += gap
            }
            // Арабский и иврит читают справа налево.
            val isBackward = word.text.any { Character.getDirectionality(it) in BACKWARD }
            val left = FilmLook.MARGIN + if (isBackward) room - x - size else x
            all += Place(row, RectF().apply { this.left = left; top = y; right = left + size; bottom = y + FilmLook.LINE })
            x += size
        }
        places = all
    }

    /** Последнее слово, которое уже началось; -1 — ещё ни одно. */
    fun wordAt(time: Int): Int {
        val found = words.binarySearch { it.at.compareTo(time) }
        if (found < 0) return -found - 2
        var last = found
        while (last + 1 < words.size && words[last + 1].at <= time) last++
        return last
    }

    private companion object {
        val BACKWARD = setOf(Character.DIRECTIONALITY_RIGHT_TO_LEFT, Character.DIRECTIONALITY_RIGHT_TO_LEFT_ARABIC)
    }
}
