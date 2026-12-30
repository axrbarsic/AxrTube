package app.axrtube.android.effects

import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** «Туман»: луч толкает воздух, воздух уносит дым. */
class FogScene(files: ShaderFiles) : EffectScene {
    private val push = Program(files, "screen.vert", "fog_push.frag")
    private val press = Program(files, "screen.vert", "fog_press.frag")
    private val settle = Program(files, "screen.vert", "fog_settle.frag")
    private val carry = Program(files, "screen.vert", "fog_carry.frag")
    private val picture = Program(files, "screen.vert", "fog_picture.frag")

    private val reduced = if (files.isLight) Reduced(files, 0.4f) else null
    private val rounds = if (files.isLight) 5 else ROUNDS

    /** Строки: нынешний луч, пять его отпечатков и толчки. */
    private val waves = Target(Target.Format.NUMBERS, SoundState.WAVE, SoundState.TRAILS + 1)
    private val numbers = FloatArray(SoundState.WAVE * (SoundState.TRAILS + 1))
    private var columns = 0
    private lateinit var air: TargetPair
    private lateinit var pressure: TargetPair
    private lateinit var smoke: TargetPair

    override fun draw(frame: EffectFrame) {
        val state = frame.state
        val aspect = frame.width.toFloat() / frame.height
        prepare(min(WIDEST, max(ROWS, (ROWS * aspect).roundToInt())))
        state.waves.copyInto(numbers)
        state.pushes.copyInto(numbers, state.waves.size)
        waves.fill(numbers)
        if (state.step > 0) move(frame, aspect)

        if (reduced != null) return reduced.draw(frame.width, frame.height) { size -> show(frame, size) }
        drawToScreen(frame.width, frame.height)
        show(frame, frame.size)
    }

    private fun show(frame: EffectFrame, size: FloatArray) {
        val state = frame.state
        picture.use("waves" to waves, "smoke" to smoke.now, "air" to air.now)
        picture.set(
            mapOf(
                "fog.colors" to frame.palette.colors, "fog.size" to size, "fog.time" to frame.time, "fog.level" to state.level,
                "fog.hit" to state.hit, "fog.presence" to state.presence, "fog.sparks" to if (frame.isCalm) 0f else 1f,
            ),
        )
        drawWhole()
    }

    private fun move(frame: EffectFrame, aspect: Float) {
        val state = frame.state
        val now = mapOf(
            "now.cells" to floatArrayOf(columns.toFloat(), ROWS.toFloat()), "now.step_" to state.step.toFloat(), "now.aspect" to aspect,
            "now.level" to state.level, "now.hit" to state.hit, "now.surge" to state.surge, "now.presence" to state.presence,
            "now.time" to frame.time,
        )
        fun run(program: Program, pair: TargetPair, vararg textures: Pair<String, Target>) {
            pair.next.draw()
            program.use(*textures)
            program.set(now)
            drawWhole()
            pair.swap()
        }
        run(push, air, "air" to air.now, "waves" to waves)
        repeat(rounds) { run(press, pressure, "pressure" to pressure.now, "air" to air.now) }
        run(settle, air, "air" to air.now, "pressure" to pressure.now)
        run(carry, smoke, "smoke" to smoke.now, "air" to air.now, "waves" to waves)
    }

    /** Новая сетка нужна в начале и когда экран сменил пропорции. */
    private fun prepare(columns: Int) {
        if (this.columns == columns) return
        if (this.columns > 0) listOf(air, pressure, smoke).forEach { it.release() }
        this.columns = columns
        air = TargetPair(Target.Format.FLOW, columns, ROWS)
        pressure = TargetPair(Target.Format.LIGHT, columns, ROWS)
        smoke = TargetPair(Target.Format.FLOW, columns * 2, ROWS * 2)
    }

    private companion object {
        /** Воздуху хватает грубой сетки, дым вдвое подробнее. */
        const val ROWS = 80
        const val WIDEST = 320
        const val ROUNDS = 16
    }
}
