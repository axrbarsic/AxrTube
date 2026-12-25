package app.axrtube.android.effects.words

import app.axrtube.android.effects.share
import kotlin.math.abs
import kotlin.math.max

/** Что происходит с полотном: голос, палец, прокрутка и плашка звучащего слова. Саму резину двигает [Rubber]. */
class SheetState {
    /** Палец держит полотно: где схватил, где он сейчас и как быстро движется. */
    class Pull(val fromX: Float, val fromY: Float) {
        var x = fromX
        var y = fromY
        var speedX = 0f
        var speedY = 0f
        internal var wasX = fromX
        internal var wasY = fromY
    }

    /** Насколько голос громче или тише обычного, от свежего к старому. */
    val voice = FloatArray(VOICE)
    var pull: Pull? = null
        private set
    var scroll = 0f
        private set

    /** Ускорение прокрутки: полотно отстаёт от неё и догоняет. */
    var drag = 0f
        private set

    /** Плашка звучащего слова в координатах куска стенограммы. */
    var plate = Box.zero
        private set

    /** Горит ли плашка: до первого слова её нет. */
    var glow = 0f
        private set

    /** Толчок изнутри в тот кадр, когда зазвучало новое слово. */
    var knock = 0f
        private set
    var time = 0.0
        private set
    var step = 0.0
        private set
    private var scrollSpeed = 0f
    private var goal: Box? = null
    private var isSpoken = true
    private var sinceVoice = 0.0

    /** Сколько ещё полотно качается после пальца или прыжка. */
    private var restless = 0.0

    val isSettled get() = pull == null && restless <= 0

    fun touch(x: Float, y: Float) {
        val held = pull ?: Pull(x, y).also { pull = it }
        held.x = x
        held.y = y
    }

    fun release() {
        if (pull == null) return
        pull = null
        stir()
    }

    /** Плашка переходит на новое слово, а оно толкает полотно тем сильнее, чем громче голос. */
    fun say(place: Box, level: Float, height: Float, isSpoken: Boolean = true, force: Float = 1f) {
        this.isSpoken = isSpoken
        val old = goal
        if (old == place) return
        if (abs(scrollTo(place, height) - scroll) > height * 1.5f) return jump(place, height)
        if (old == null || abs(old.y - place.y) >= 1) plate = place
        goal = place
        knock = (40 + 260 * level) * force
        stir()
    }

    /** Кусок стенограммы набран заново: то же слово теперь лежит в другом месте. */
    fun shift(distance: Float) {
        scroll += distance
        plate = plate.copy(y = plate.y + distance)
        goal = goal?.let { it.copy(y = it.y + distance) }
    }

    /** Прыжок к далёкому месту: ехать до него через весь текст незачем. */
    fun jump(place: Box, height: Float) {
        goal = place
        plate = place
        scroll = scrollTo(place, height) - 60
        scrollSpeed = 0f
        knock = 300f
        stir()
    }

    fun advance(elapsed: Double, swing: Float, height: Float) {
        step = elapsed.coerceIn(0.0, 1.0 / 30)
        time += step
        restless = max(0.0, restless - step)
        hear(swing)
        val dt = step.toFloat()
        val goal = goal
        glow += ((if (isSpoken && goal != null) 1 else 0) - glow) * share(step, 0.12).toFloat()
        if (goal != null) {
            // Чуть недодавленная пружина: строки проезжают место и возвращаются.
            drag = (scrollTo(goal, height) - scroll) * 34 - scrollSpeed * 7.5f
            scrollSpeed += drag * dt
            scroll += scrollSpeed * dt
            val part = share(step, 0.045).toFloat()
            plate = Box(
                plate.x + (goal.x - plate.x) * part, plate.y + (goal.y - plate.y) * part,
                plate.width + (goal.width - plate.width) * part, goal.height,
            )
        }
        val held = pull ?: return
        val part = share(step, 0.039).toFloat()
        held.speedX += ((if (dt > 0) (held.x - held.wasX) / dt else 0f) - held.speedX) * part
        held.speedY += ((if (dt > 0) (held.y - held.wasY) / dt else 0f) - held.speedY) * part
        held.wasX = held.x
        held.wasY = held.y
    }

    /** Толчок уже передан полотну. */
    fun spendKnock() {
        knock = 0f
    }

    private fun stir() {
        restless = 2.5
    }

    private fun hear(swing: Float) {
        sinceVoice += step
        while (sinceVoice >= VOICE_STEP) {
            sinceVoice -= VOICE_STEP
            voice.copyInto(voice, 1, 0, VOICE - 1)
        }
        voice[0] = swing
    }

    companion object {
        /** Столько последних мгновений громкости помнит полотно: волна доходит до дальнего угла. */
        const val VOICE = 64
        private const val VOICE_STEP = 1.0 / 60

        private fun scrollTo(place: Box, height: Float) = place.middleY - height * 0.54f
    }
}
