package app.axrtube.android.dub

/** Фраза и её место в ролике, миллисекунды. [text] — `null`, пока перевод не готов; пустая фраза не звучит. */
class Phrase(val at: Long, val end: Long, @Volatile var text: String?) {
    /** Номер голоса: у каждого человека в ролике свой. `null` — ещё неизвестно, кто говорит, или голос один на всех. */
    @Volatile var voice: Int? = null
}

/** Готовый звук фразы: [at] — когда её сказать, [length] — сколько она звучит. */
class Speech(@Volatile var at: Long, val length: Long, val sound: ShortArray, val voice: Int? = null) {
    val end get() = at + length
}

/**
 * Что говорить, когда и как быстро. Знает только время ролика, поэтому проверяется без телефона.
 * [ahead] — на сколько миллисекунд вперёд готовить.
 */
class Script(first: List<Phrase>, private val ahead: Long = AHEAD) {
    private val phrases = first.toMutableList()
    private val ready = MutableList<Speech?>(first.size) { null }

    /** Сколько миллисекунд занимает буква; уточняется по каждой готовой фразе. */
    private var pace = 65.0

    /** Во сколько раз голос готовится быстрее, чем звучит. */
    var ratio = 0.0
        private set

    /** Раньше этого места фразы не нужны: ролик перемотали сюда. */
    private var from = 0L
    private var said = -1

    /** Последняя фраза до перемотки: сказанное там на новое место не влияет. */
    private var base = -1
    private val skipped = mutableSetOf<Int>()

    /** Меняется вместе с расписанием. */
    @Volatile var turn = 0
        private set

    /** Когда прозвучат готовые фразы: номер, начало и конец, подряд. */
    @Synchronized fun plan(): List<Long> =
        (base + 1 until phrases.size).flatMap { index -> ready[index]?.let { listOf(index.toLong(), it.at, it.end) }.orEmpty() }

    class Task(val index: Int, val text: String, val speed: Float, val steps: Int, val voice: Int? = null)

    /** Кто говорит, ещё выясняется: фразы, до которых далеко, подождут. */
    private var isCasting = false

    /** Голоса фраз по номерам; [isWhole] — больше ничего не выяснится. */
    @Synchronized fun cast(voices: Map<Int, Int>, isWhole: Boolean, position: Long) {
        isCasting = !isWhole
        for ((index, voice) in voices) {
            val phrase = phrases.getOrNull(index) ?: continue
            if (phrase.voice == voice) continue
            phrase.voice = voice
            // Готовое чужим голосом переделываем, если время ещё есть.
            if (index > said && phrase.at > position + PATIENCE && ready[index]?.voice.let { it != null && it != voice }) ready[index] = null
        }
    }

    /** Следующая фраза, которую пора приготовить; `null` — запас уже есть. */
    @Synchronized fun task(position: Long): Task? {
        var free = 0L
        for ((index, phrase) in phrases.withIndex()) {
            val known = ready[index]
            if (known != null) {
                if (index > base) free = known.end
                continue
            }
            val text = phrase.text
            if (text?.isEmpty() == true || index in skipped) continue
            val length = (text?.length ?: 0) * pace
            // Пока фраза готовится, ролик уходит вперёд: безнадёжные пропускаем.
            val work = if (ratio > 0) length / ratio else 0.0
            if (index <= said || phrase.at + LATE < position + work) continue
            // Перевод идёт по порядку: дальше этой фразы готового ещё нет.
            if (text == null || phrase.at > position + ahead) return null
            if (isCasting && phrase.voice == null && phrase.at > position + PATIENCE) return null
            if (free > phrase.at + BEHIND) {
                skipped += index
                continue
            }
            val room = phrase.end - maxOf(phrase.at, free) - GAP
            val speed = if (room <= 0) FASTEST else (length / room).coerceIn(1.0, FASTEST)
            val isCalm = phrase.at - position > CALM && ratio * FEW / MANY > 1.2
            return Task(index, text, speed.toFloat(), if (isCalm) MANY else FEW, phrase.voice)
        }
        return null
    }

    /** [isKept] — сам звук ещё понадобится здесь; иначе помним только его длину. */
    @Synchronized fun keep(task: Task, sound: ShortArray, rate: Int, spent: Long, isKept: Boolean = true) {
        val length = sound.size * 1000L / rate
        place(task.index, length, if (isKept) sound else ShortArray(0), task.voice ?: COMMON)
        if (length > 500) pace = pace * .8 + length * task.speed / task.text.length * .2
        // Подробный голос дольше: считаем так, будто все фразы быстрые.
        if (spent > 0 && length > 0) {
            val now = length.toDouble() / spent * task.steps / FEW
            ratio = if (ratio == 0.0) now else ratio * .8 + now * .2
        }
    }

    private fun place(index: Int, length: Long, sound: ShortArray, voice: Int? = null) {
        val before = (index - 1 downTo base + 1).firstNotNullOfOrNull { ready[it] }?.let { it.end + GAP } ?: 0
        ready[index] = Speech(maxOf(phrases[index].at, before), length, sound, voice)
        turn++
    }

    /** Готовую фразу прислал телефон. О других фразах телевизор ничего не знает: на их местах пусто. */
    @Synchronized fun give(index: Int, at: Long, end: Long, sound: ShortArray, rate: Int) {
        while (phrases.size <= index) {
            phrases += Phrase(0, 0, "")
            ready += null
        }
        phrases[index] = Phrase(at, end, "")
        // Перемотали назад, к фразам, которых здесь ещё не было: счёт идёт с них.
        if (index <= base && at >= from && said == base) {
            said = index - 1
            base = said
        }
        place(index, sound.size * 1000L / rate, sound)
    }

    /** Место фразы в самом ролике. */
    @Synchronized fun span(index: Int) = phrases[index].at to phrases[index].end

    /** Дальше в ролике услышаны ещё фразы. */
    @Synchronized fun more(next: List<Phrase>) {
        phrases += next
        repeat(next.size) { ready += null }
    }

    /** Перевод фразы готов. */
    @Synchronized fun tell(index: Int, text: String) {
        phrases.getOrNull(index)?.text = text
    }

    /** Фраза, которой пора звучать. Каждая отдаётся один раз. */
    @Synchronized fun due(position: Long): Speech? {
        for (index in said + 1 until phrases.size) {
            val speech = ready[index] ?: if (phrases[index].at > position) return null else continue
            if (speech.at > position) return null
            if (speech.at < from || position - speech.at > LATE) continue
            said = index
            // Начали позже, чем собирались: всё следующее сдвигается, а не теряется.
            if (position - speech.at > 100) {
                speech.at = position
                chain(index + 1, speech.end + GAP)
            }
            return speech
        }
        return null
    }

    private fun chain(first: Int, start: Long) {
        var free = start
        for (index in first until phrases.size) {
            val speech = ready[index] ?: continue
            speech.at = maxOf(phrases[index].at, free)
            free = speech.end + GAP
        }
        turn++
    }

    /** Вот-вот заговорит: оригинал пора приглушить. */
    @Synchronized fun isNear(position: Long): Boolean {
        val next = (said + 1 until phrases.size).firstNotNullOfOrNull { index -> ready[index]?.takeIf { it.at > position } }
        return next != null && next.at - position < 350
    }

    /** Ролик перемотали. Готовое рядом остаётся. */
    @Synchronized fun jump(position: Long) {
        from = position - 500
        said = phrases.indexOfFirst { it.at >= from }.let { if (it < 0) phrases.size else it } - 1
        base = said
        skipped.clear()
        chain(base + 1, 0)
    }

    /** Освобождает память от сказанного и от далёкого после перемотки. */
    @Synchronized fun clean(position: Long) {
        for (index in ready.indices) {
            val speech = ready[index] ?: continue
            if (speech.end < position - 30_000 || speech.at > position + ahead * 2) ready[index] = null
        }
    }

    /** На сколько миллисекунд вперёд всё готово. Пустые и пропущенные фразы ждать незачем. */
    @Synchronized fun supply(position: Long): Long {
        val gap = phrases.indices.firstOrNull {
            phrases[it].at >= position && ready[it] == null && phrases[it].text != "" && it !in skipped
        } ?: return ahead
        return phrases[gap].at - position
    }

    companion object {
        /** Запас готового голоса. */
        const val AHEAD = 90_000L

        /** Опоздавшую сильнее фразу лучше пропустить. */
        const val LATE = 2_500L
        private const val GAP = 80L

        /** Ближе этого голос не выясняем: фразу ещё надо успеть приготовить. */
        private const val PATIENCE = 8_000L

        /** Сказано общим голосом. */
        private const val COMMON = -1
        private const val CALM = 30_000L

        /** Быстрее обычного голос говорит, только когда не укладывается. */
        const val FASTEST = 1.7

        /** Отстал сильнее — фраза пропускается. */
        private const val BEHIND = 7_000L
        const val FEW = 4
        const val MANY = 8
    }
}
