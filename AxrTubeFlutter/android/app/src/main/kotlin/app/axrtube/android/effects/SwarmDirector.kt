package app.axrtube.android.effects

import kotlin.math.PI
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt
import kotlin.random.Random

/**
 * Решает, что рою делать дальше: когда сменить фигуру, вокруг чего и на сколько кувыркнуться.
 * Случай каждый раз берётся у системы, поэтому одинаковых выступлений не бывает.
 */
class SwarmDirector(private val temper: SwarmTemper, private val isCalm: Boolean = false, private val luck: Random = Random.Default) {
    var act = SwarmAct.random(emptyList(), isCalm, temper, luck)
        private set
    var before = act
        private set

    /** Секунд с начала нынешней фигуры. */
    var age = 0.0
        private set
    var pose = Turn.none
        private set

    /** Вокруг чего и как быстро рой сейчас крутится, радиан в секунду. */
    var spin = STILL
        private set

    /** Секунд с последнего удара и его сила: от него по рою бежит волна. */
    var sinceShock = 10.0
        private set
    var shock = 0f
        private set

    /** Камера то подлетает, то отходит. */
    var distance = 4.2
        private set

    private class Flip(val axis: DoubleArray, val angle: Double, val length: Double) {
        var done = 0.0
    }

    private var flip: Flip? = null
    private var settled = Turn.none
    private var sinceFlip = 0.0
    private var sway = luck.nextDouble() * 2 * PI
    private var swayRate = 0.5
    private var goal = 4.2
    private var recent = listOf(act.main.shape)

    fun advance(step: Double, energy: Float, flash: Float, hit: Float) {
        age += step
        sinceShock += step
        sinceFlip += step
        val struck = hit > temper.threshold && sinceShock > temper.shockRest
        if (struck) {
            sinceShock = 0.0
            shock = min(hit * 1.4f, 1f)
        }
        // Громкий удар меняет фигуру раньше срока, но не каждый: иначе ничего нельзя было бы разглядеть.
        if (age > act.length || struck && age > temper.shortest * (if (isCalm) 4 else 1) && chance(temper.changes)) change()
        if (!isCalm && flip == null && sinceFlip > temper.flipRest && (struck && chance(0.45) || sinceFlip > 7)) tumble(shock)
        turn(step, energy.toDouble())
        distance += (goal - 0.35 * flash - distance) * share(step, 1.1)
    }

    private fun change() {
        before = act
        act = SwarmAct.random(recent, isCalm, temper, luck)
        // Тот же вид с новыми числами: узор перестраивается, а фигура узнаётся.
        if (temper.mutates > 0 && chance(temper.mutates)) act = act.copy(main = before.main.reshaped(luck))
        recent = (recent + act.main.shape).takeLast(MEMORY)
        age = 0.0
        goal = luck.within(3.5..4.9)
        swayRate = luck.within(0.25..0.75) * if (chance(0.5)) 1 else -1
        if (!isCalm && flip == null && chance(temper.flips)) tumble(0.5f)
    }

    private fun tumble(force: Float) {
        fun part(limit: Double) = luck.within(-limit..limit)
        // Ряд фигур переворачивается вдоль самого себя: поперёк он улетел бы за экран.
        val isRow = act.main.copies > 1 || temper.isWide
        val axis = doubleArrayOf(if (isRow) 1.0 else part(1.0), part(if (isRow) 0.15 else 1.0), part(if (isRow) 0.15 else 0.7))
        val long = sqrt(axis.sumOf { it * it })
        if (long <= 0.2) return
        val turns = listOf(1.0, 1.0, 1.0, 2.0, 0.5).random(luck)
        val haste = temper.haste * luck.within(0.85..1.3) * (1.2 - 0.3 * force)
        flip = Flip(
            axis = DoubleArray(3) { axis[it] / long },
            angle = turns * 2 * PI * if (chance(0.5)) 1 else -1,
            length = (0.9 + 0.75 * turns) * haste,
        )
        sinceFlip = 0.0
    }

    private fun turn(step: Double, energy: Double) {
        // После неполного кувырка рой сам выравнивается: ряд и сердце быстро, шару спешить некуда.
        val isStrict = temper.isWide || act.main.copies > 1 || act.main.shape.isUpright
        settled = settled.toward(Turn.none, share(step, if (isStrict) 0.8 else 5.0))
        sway += step * swayRate * temper.rush.start * (0.5 + 1.3 * energy) * if (isCalm) 0.3 else 1.0
        // Плавное покачивание видно всегда: без него объём не читается.
        val wide = if (temper.isWide) 0.24 else if (act.main.copies > 1) 0.42 else 0.95
        val base = Turn.around(UP, wide * sin(sway)) * Turn.around(RIGHT, 0.38 * sin(sway * 0.71 + 1))
        var whirl = Turn.none
        spin = STILL
        flip?.let { now ->
            now.done = min(now.done + step / now.length, 1.0)
            val t = now.done
            whirl = Turn.around(now.axis, now.angle * t * t * t * (t * (t * 6 - 15) + 10))
            val rate = now.angle / now.length * 30 * t * t * (t - 1) * (t - 1)
            spin = floatArrayOf(now.axis[0].toFloat(), now.axis[1].toFloat(), now.axis[2].toFloat(), rate.toFloat())
            if (t >= 1) {
                settled = (whirl * settled).normalized()
                flip = null
                whirl = Turn.none
            }
        }
        pose = (base * whirl * settled).normalized()
    }

    private fun chance(part: Double) = luck.nextDouble() < part

    private companion object {
        const val MEMORY = 7
        val UP = doubleArrayOf(0.0, 1.0, 0.0)
        val RIGHT = doubleArrayOf(1.0, 0.0, 0.0)
        val STILL = floatArrayOf(0f, 1f, 0f, 0f)
    }
}
