package app.axrtube.android.effects

import kotlin.math.exp
import kotlin.math.min
import android.opengl.GLES30 as GL

/** «Рой» и его быстрый родственник «Импульс»: частицы двигает видеочип, за быстрыми тянется след. */
class SwarmScene(files: ShaderFiles, private val isPulse: Boolean) : EffectScene {
    // В «Импульсе» частицы мельче, зато их больше: фигуры тоньше прорисованы.
    private val motes = Motes(if (files.isLight) (if (isPulse) 8_500 else 12_000) else if (isPulse) 96_000 else 72_000)
    private val fly = Program(files, if (isPulse) "pulse_fly.vert" else "swarm_fly.vert", "none.frag", Motes.outputs)
    private val dots = if (isPulse) Program(files, "pulse_dash.vert", "pulse_dash.frag") else Program(files, "swarm_spark.vert", "dot.frag")
    private val fade = Program(files, "screen.vert", "swarm_trail.frag")
    private val tone = Program(files, "screen.vert", "swarm_tone.frag")

    private val ear = WavesState()
    private val history = Target(Target.Format.NUMBERS, WavesState.BANDS, WavesState.SLOTS)
    private var isCalm = false
    private var director = SwarmDirector(temper)

    /** Часы внутри фигур: в «Импульсе» громкий звук их подгоняет. */
    private var clock = 0.0
    private var poseWas: Turn? = null
    private var isNew = true
    private var hasTrail = false
    private var scenes: TargetPair? = null

    /** «Уменьшение движения» возвращает «Импульсу» спокойный нрав «Роя». */
    private val temper get() = if (isPulse && !isCalm) SwarmTemper.pulse else SwarmTemper.flow

    override fun draw(frame: EffectFrame) {
        val state = frame.state
        ear.advance(state)
        if (isCalm != frame.isCalm) {
            isCalm = frame.isCalm
            director = SwarmDirector(temper, isCalm)
        }
        director.advance(state.step * state.presence, ear.energy, ear.flash, state.hit * state.presence)
        val rush = temper.rush
        clock += state.step * (rush.start + (rush.endInclusive - rush.start) * ear.energy)
        history.fill(ear.history)
        val scenes = prepare(frame.width, frame.height)
        val values = values(frame)

        fly.use("history" to history)
        fly.set(values)
        val acts = listOf(director.act.main, director.act.side, director.before.main, director.before.side)
        acts.forEachIndexed { index, figure -> tell(figure, "figures[$index]") }
        motes.move()

        scenes.next.draw()
        fade.use("scene" to scenes.now)
        fade.set(values)
        drawWhole()
        GL.glEnable(GL.GL_BLEND)
        GL.glBlendFunc(GL.GL_ONE, GL.GL_ONE)
        dots.use()
        dots.set(values)
        if (isPulse) motes.drawDashes() else motes.drawDots()
        GL.glDisable(GL.GL_BLEND)
        scenes.next.shrink()

        drawToScreen(frame.width, frame.height)
        tone.use("scene" to scenes.next)
        tone.set(values)
        drawWhole()
        scenes.swap()
        poseWas = director.pose
        isNew = false
        hasTrail = true
    }

    private fun tell(figure: SwarmFigure, name: String) {
        fly["$name.kind"] = figure.shape.ordinal
        fly["$name.folds"] = figure.folds
        fly["$name.copies"] = figure.copies
        fly["$name.turns"] = figure.turns
        fly["$name.a"] = figure.a.toFloatArray()
        fly["$name.b"] = figure.b.toFloatArray()
        fly["$name.c"] = figure.c.toFloatArray()
        fly["$name.gap"] = figure.gap
        fly["$name.size"] = figure.size
        fly["$name.seed"] = figure.seed
        fly["$name.pace"] = figure.pace
    }

    private fun values(frame: EffectFrame): Map<String, Any> {
        val state = frame.state
        val act = director.act
        return mapOf(
            "w.colors" to frame.palette.colors, "w.turn" to director.pose.columns(), "w.turnWas" to (poseWas ?: director.pose).columns(),
            "w.spin" to director.spin, "w.size" to frame.size, "w.time" to if (isPulse) (clock % 3600).toFloat() else frame.time,
            "w.dt" to min(state.step, 1.0 / 40).toFloat(), "w.age" to director.age.toFloat(), "w.energy" to ear.energy,
            "w.flash" to ear.flash, "w.voice" to state.level * state.presence, "w.presence" to state.presence,
            "w.sinceShock" to director.sinceShock.toFloat(), "w.shock" to director.shock, "w.distance" to director.distance.toFloat(),
            "w.keep" to if (hasTrail) exp(-state.step / if (isPulse) 0.03 else 0.045).toFloat() else 0f,
            "w.contrast" to if (isPulse) 0.5f else 0f, "w.share" to act.share, "w.spread" to act.spread, "w.order" to act.order,
            "w.stiffness" to act.stiffness, "w.damping" to act.damping, "w.swell" to act.swell,
            "w.shareBefore" to director.before.share, "w.style" to act.style, "w.isNew" to if (isNew) 1 else 0, "edge" to 0.15f,
        )
    }

    private fun prepare(width: Int, height: Int): TargetPair {
        scenes?.let { if (it.now.width == width && it.now.height == height) return it else it.release() }
        hasTrail = false
        return TargetPair(Target.Format.LIGHT, width, height, hasMips = true).also { scenes = it }
    }
}
