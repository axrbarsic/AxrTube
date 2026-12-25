package app.axrtube.android.effects.words

import app.axrtube.android.effects.share
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

/**
 * Движение «Монолита». Звучащее слово раздувается и теснит соседей, голос расходится от него волной,
 * но строка при этом всегда занимает всю ширину, а экран — всю высоту.
 */
class WallState(page: Int = 0) {
    /** Слово в этом кадре: его место и насколько оно звучит, уже сказано и подхвачено волной голоса. */
    class Cell(val spoken: Float, val said: Float, val wave: Float) {
        var place = Box.zero
            internal set
    }

    private class Spot(val x: Float, val y: Float)

    var page = page
        private set

    /** Уходящий экран: он ещё виден, пока новый въезжает на его место. */
    var leaving: Int? = null
        private set
    var time = 0.0
        private set
    private var turned = 1.0
    private var isForward = true
    private var word: Int? = null

    /** Только слова, которые ещё не успокоились. */
    private val spoken = HashMap<Int, Float>()
    private val said = HashMap<Int, Float>()
    private val voice = FloatArray(48)
    private var swing = 0f
    private var sinceVoice = 0.0
    private var isTouched = false
    private var touched = Spot(0f, 0f)
    private var press = 0f

    val isSettled
        get() = leaving == null && !isTouched && press < 0.004f && voice.none { abs(it) > 0.004f } && said.isEmpty() &&
            spoken.all { it.key == word && it.value > 0.996f }

    fun touch(x: Float, y: Float) {
        touched = Spot(x, y)
        isTouched = true
    }

    fun release() {
        isTouched = false
    }

    /** Что звучит сейчас. Новый экран въезжает снизу, при перемотке назад — сверху. */
    fun say(word: Int?, page: Int) {
        if (page != this.page) {
            leaving = this.page
            isForward = page > this.page
            turned = 0.0
            this.page = page
        }
        if (word == this.word) return
        val old = this.word ?: -1
        val new = word ?: -1
        // Рядом слова гаснут и загораются плавно, далёкая перемотка меняет их сразу.
        if (abs(new - old) < 40) {
            for (index in max(min(old, new), 0) until max(old, new)) said.getOrPut(index) { if (new > old) 0f else 1f }
        } else {
            said.clear()
            spoken.clear()
        }
        this.word = word
        if (word != null) spoken.getOrPut(word) { 0f }
    }

    fun advance(elapsed: Double, swing: Float) {
        val step = elapsed.coerceIn(0.0, 1.0 / 30)
        time += step
        turned = min(1.0, turned + step / TURN_TIME)
        if (turned >= 1) leaving = null
        press += ((if (isTouched) 1 else 0) - press) * share(step, 0.09).toFloat()
        settle(spoken, step, { if (it == word) 1f else 0f }, { if (it == word) 0.07 else 0.22 }) { index, _, value -> index != word && value < 0.004f }
        settle(said, step, { if (it < (word ?: 0)) 1f else 0f }, { 0.2 }) { _, goal, value -> abs(goal - value) < 0.004f }
        this.swing += (swing - this.swing) * share(step, 0.05).toFloat()
        sinceVoice += step
        while (sinceVoice >= VOICE_STEP) {
            sinceVoice -= VOICE_STEP
            voice.copyInto(voice, 1, 0, voice.size - 1)
            voice[0] = this.swing
        }
    }

    private inline fun settle(
        list: HashMap<Int, Float>, step: Double, goal: (Int) -> Float, pace: (Int) -> Double, isDone: (Int, Float, Float) -> Boolean,
    ) {
        val each = list.entries.iterator()
        while (each.hasNext()) {
            val item = each.next()
            val end = goal(item.key)
            val value = item.value + (end - item.value) * share(step, pace(item.key)).toFloat()
            if (isDone(item.key, end, value)) each.remove() else item.setValue(value)
        }
    }

    // MARK: Место каждого слова

    /**
     * На сколько строка сдвинута, пока сменяются экраны. Первыми трогаются строки, идущие впереди,
     * остальные тянутся за ними, поэтому текст растягивается гармошкой и нигде не налезает на себя.
     */
    private fun shift(index: Int, top: Float, height: Float): Float {
        if (leaving == null) return 0f
        val isNew = index == page
        val place = (top / height).coerceIn(0f, 1f)
        val queue = if (isForward) (place + if (isNew) 1 else 0) / 2 else 1 - (place + if (isNew) 0 else 1) / 2
        val t = ((turned.toFloat() - queue * 0.4f) / 0.6f).coerceIn(0f, 1f)
        val eased = t * t * t * (t * (t * 6 - 15) + 10)
        return (if (isNew) 1 - eased else -eased) * height * if (isForward) 1 else -1
    }

    fun cells(index: Int, plan: WallPlan): List<Cell> {
        val page = plan.pages[index]
        val area = plan.area
        val first = page.words.first
        val rest = rest(page, plan)
        val source = word?.takeIf { it in page.words }?.let { rest[it - first] } ?: Spot(area.fullWidth / 2, area.fullHeight / 2)
        val cells = page.words.map { number ->
            val spot = rest[number - first]
            Cell(spoken[number] ?: 0f, said[number] ?: if (number < (word ?: 0)) 1f else 0f, wave(hypot(spot.x - source.x, spot.y - source.y)))
        }
        val grown = FloatArray(cells.size) { at ->
            val gap = hypot(rest[at].x - touched.x, rest[at].y - touched.y) / 70
            max(1 + cells[at].spoken * 0.26f + cells[at].wave * 0.45f + press * exp(-gap * gap) * 0.4f, 0.75f)
        }
        // Строка растёт вместе со своим самым крупным словом, остальные уступают ей место.
        val tall = page.rows.map { row -> row.fontSize * (1 + (row.words.maxOf { grown[it - first] } - 1) * 0.55f) }
        val unit = area.height / max(tall.sum(), 1f)
        var top = WallPlan.Area.EDGE
        page.rows.forEachIndexed { number, row ->
            val drift = shift(index, top, area.fullHeight)
            var natural = WallPlan.SPACE * (row.words.last - row.words.first)
            for (at in row.words) natural += plan.words[at].width * grown[at - first]
            val scale = row.width / natural
            var x = WallPlan.Area.SIDE
            for (at in row.words) {
                val width = plan.words[at].width * grown[at - first] * scale
                cells[at - first].place = Box(x, top + drift, width, tall[number] * unit)
                x += width + WallPlan.SPACE * scale
            }
            top += tall[number] * unit
        }
        return cells
    }

    private fun wave(distance: Float): Float {
        val place = max(distance / WAVE_SPEED - sinceVoice, 0.0) / VOICE_STEP
        val low = place.toInt()
        if (low + 1 >= voice.size) return 0f
        val value = voice[low] + (voice[low + 1] - voice[low]) * (place - low).toFloat()
        return (value * exp(-distance / 420)).coerceIn(-0.4f, 0.5f)
    }

    private companion object {
        const val TURN_TIME = 0.75
        const val VOICE_STEP = 1.0 / 60

        /** Столько точек волна голоса проходит за секунду. */
        const val WAVE_SPEED = 900.0

        /** Середины слов в покое: по ним волна знает, далеко ли ей бежать. */
        fun rest(page: WallPlan.Page, plan: WallPlan): List<Spot> {
            val unit = plan.area.height / max(page.rows.fold(0f) { sum, row -> sum + row.fontSize }, 1f)
            var top = WallPlan.Area.EDGE
            return page.rows.flatMap { row ->
                var x = WallPlan.Area.SIDE
                row.words.map { index ->
                    val width = plan.words[index].width
                    Spot(x + width * row.fontSize / 2, top + row.fontSize * unit / 2).also { x += (width + WallPlan.SPACE) * row.fontSize }
                }.also { top += row.fontSize * unit }
            }
        }
    }
}
