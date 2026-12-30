package app.axrtube.android.effects.words

import app.axrtube.android.effects.EffectFrame
import app.axrtube.android.effects.Homes
import app.axrtube.android.effects.Motes
import app.axrtube.android.effects.Program
import app.axrtube.android.effects.SceneTools
import app.axrtube.android.effects.SoundState
import app.axrtube.android.effects.Target
import app.axrtube.android.effects.WavesState
import app.axrtube.android.effects.clearTo
import app.axrtube.android.effects.drawToScreen
import app.axrtube.android.effects.drawWhole
import kotlin.math.ceil
import kotlin.math.max
import kotlin.random.Random
import android.opengl.GLES30 as GL

/** Стенограмма «Море слов»: фраза роем слетается из светящейся воды, а прочитанная распадается. */
class SeaScene(tools: SceneTools) : WordsScene(tools.jump) {
    /** Одна стая искр и фраза, которую она складывает. */
    private class Flight(sparks: Int) {
        val motes = Motes(sparks, asleep(sparks))
        val homes = Homes(sparks)
        var centers: FloatArray? = null
    }

    private val fly = Program(tools.files, "sea_fly.vert", "none.frag", Motes.outputs)
    private val sky = Program(tools.files, "sea_sky.vert", "light.frag")
    private val water = Program(tools.files, "sea_water.vert", "dot.frag")
    private val dots = Program(tools.files, "sea_spark.vert", "sea_streak.frag")
    private val tone = Program(tools.files, "screen.vert", "sea_tone.frag")
    private val letters = SystemLetters(700)

    // Сначала искры рассыпаны по воде и ждут первой фразы.
    private val isLight = tools.files.isLight
    private val sparks = if (isLight) SeaText.SPARKS * 2 / 13 else SeaText.SPARKS
    private val longest = if (isLight) 1.0 / 50 else LONGEST_STEP
    private val drops = if (isLight) 90 * 60 else WATER_COLUMNS * WATER_ROWS
    private val flights = Array(2) { Flight(sparks) }
    private val history = Target(Target.Format.NUMBERS, WavesState.BANDS, WavesState.SLOTS)
    private val wave = Target(Target.Format.NUMBERS, SoundState.WAVE, 1)
    private var light: Target? = null
    private val sea = SeaState()
    private val ear = WavesState()
    private val cruise = SeaCruise()
    private var thick = 8f
    private var isEven = false

    /** Поднятая фраза и разложенные заранее. */
    private var raised: Int? = null
    private val ready = HashMap<Int, SeaText>()
    private val preparing = Aside<Pair<Int, SeaText?>>()
    private var place: SeaPlace? = null
    private var moment = 0.0

    override fun renewed() {
        sea.scatter()
        forget()
    }

    override fun touch(x: Float, y: Float) = sea.touch(x, y)
    override fun release() = sea.release()
    override fun momentAt(x: Float, y: Float) = (raised ?: speech.lineAt(moment))?.let { speech.phrases.getOrNull(it)?.start }
    override fun isSettled(state: SoundState) = state.isSettled && sea.isSettled && !preparing.isBusy

    override fun draw(frame: EffectFrame) {
        val place = SeaPlace(frame.wide, frame.high)
        moment = frame.moment
        follow(place)
        val state = frame.state
        ear.advance(state)
        cruise.advance(state, ear.energy, ear.flash)
        sea.advance(state.step)
        history.fill(ear.history)
        wave.fill(state.waves)
        val passes = max(1, ceil(sea.step / longest).toInt())
        val values = values(frame, place, passes)
        if (sea.step > 0) fly(values, passes)
        paint(frame, values)
    }

    // MARK: Фразы

    private fun follow(place: SeaPlace) {
        if (place != this.place) {
            this.place = place
            forget()
        }
        preparing.take { (line, text) ->
            // Пустую фразу показывать нечем: считается показанной, чтобы не раскладывать её снова и снова.
            if (text != null) ready[line] = text else {
                sea.scatter()
                raised = line
            }
        }
        val cue = SeaCue.at(moment, speech.phrases)
        val now = cue.line
        if (now != null) {
            val text = ready[now]
            if (raised != now && text != null) {
                show(text, flights[sea.raise()])
                raised = now
            }
            if (raised == now) sea.say(cue.word)
        } else if (raised != null) {
            sea.scatter()
            raised = null
        }
        val near = now ?: speech.lineAt(moment)?.plus(1) ?: 0
        ready.keys.retainAll { it == near || it == near + 1 }
        prepare(near, place)
    }

    /** Раскладка на искры долгая, поэтому идёт в стороне и на фразу вперёд. */
    private fun prepare(near: Int, place: SeaPlace) {
        if (preparing.isBusy) return
        val next = listOf(near, near + 1).firstOrNull { it !in ready && it != raised && it in speech.phrases.indices } ?: return
        val phrase = speech.phrases[next]
        preparing.start { next to SeaText.of(phrase, place, letters, sparks) }
    }

    private fun forget() {
        raised = null
        preparing.forget()
        ready.clear()
    }

    private fun show(text: SeaText, flight: Flight) {
        flight.homes.fill(text.sparks)
        flight.centers = text.centers
        thick = text.depth
    }

    // MARK: Кадр

    private fun fly(values: Map<String, Any>, passes: Int) {
        fly.use("history" to history, "wave" to wave)
        fly.set(values)
        isEven = !isEven
        flights.forEachIndexed { index, flight ->
            val centers = flight.centers ?: return@forEachIndexed
            val flock = sea.flocks[index]
            // Осыпавшаяся фраза лежит на воде: ей хватает каждого второго кадра.
            if (isLight && isEven && flock.fallen > 3) return@forEachIndexed
            fly["flock.age"] = flock.age
            fly["flock.fallen"] = flock.fallen
            fly["flock.word"] = flock.word
            fly["words"] = centers.size / 4
            fly["centers"] = centers
            repeat(passes) { flight.motes.move(flight.homes) }
        }
    }

    private fun paint(frame: EffectFrame, values: Map<String, Any>) {
        val light = prepare(frame.width, frame.height)
        light.draw()
        clearTo(null)
        // Искры складывают свет, а не закрывают друг друга.
        GL.glEnable(GL.GL_BLEND)
        GL.glBlendFunc(GL.GL_ONE, GL.GL_ONE)
        sky.use()
        sky.set(values)
        GL.glDrawArraysInstanced(GL.GL_TRIANGLE_STRIP, 0, 50, 20)
        water.use("history" to history)
        water.set(values)
        GL.glDrawArrays(GL.GL_POINTS, 0, drops)
        dots.use("history" to history)
        dots.set(values)
        flights.filter { it.centers != null }.forEach { it.motes.drawMirrored() }
        GL.glDisable(GL.GL_BLEND)
        light.shrink()

        drawToScreen(frame.width, frame.height)
        tone.use("scene" to light)
        tone.set(values)
        drawWhole()
    }

    private fun values(frame: EffectFrame, place: SeaPlace, passes: Int): Map<String, Any> {
        val state = frame.state
        return mapOf(
            "s.colors" to frame.palette.colors, "s.touch" to sea.touch, "s.window" to floatArrayOf(place.width, place.height),
            "s.time" to (sea.time % 3600).toFloat(), "s.dt" to (sea.step / passes).toFloat(),
            "s.level" to state.level * state.presence, "s.hit" to state.hit * state.presence, "s.energy" to ear.energy, "s.shift" to ear.shift,
            "s.yaw" to cruise.yaw * 1.5f, "s.roll" to cruise.roll * 0.28f, "s.bob" to (1 - cruise.height) * place.deck * 0.5f,
            "s.horizon" to place.horizon, "s.deck" to place.deck, "s.away" to place.distance, "s.spark" to place.spark, "s.thick" to thick,
            "s.flight" to (cruise.flight * place.deck * 0.55 % (place.deck * 200.0)).toFloat(),
            "scale" to frame.width / max(place.width, 1f), "edge" to 0.35f,
        )
    }

    private fun prepare(width: Int, height: Int): Target {
        light?.let { if (it.width == width && it.height == height) return it else it.release() }
        return Target(Target.Format.LIGHT, width, height, hasMips = true).also { light = it }
    }

    private companion object {
        /** Столько же рядов точек знает `sea_water.vert`. */
        const val WATER_COLUMNS = 150
        const val WATER_ROWS = 120
        const val LONGEST_STEP = 1.0 / 110

        fun asleep(sparks: Int) = FloatArray(sparks * 8).also { list ->
            for (index in list.indices step 8) {
                list[index] = Random.nextFloat() * 520 - 260
                list[index + 1] = -4000f
                list[index + 2] = Random.nextFloat() * 420 - 120
            }
        }
    }
}
