package app.axrtube.android.effects

import kotlin.math.min
import android.opengl.GLES30 as GL

/** «Волны 3D»: полёт над ущельем, рельеф которого поднимает звук. */
class WavesScene(
    files: ShaderFiles,
    /** Доля чёткости экрана: под текстом хватает меньшей. */
    private val part: Float = 1f,
    sparks: Int = SPARKS,
    private val dim: Float = 1f,
) : EffectScene {
    private val sparks = if (files.isLight) sparks / 24 else sparks
    private val columns = if (files.isLight) 100 else COLUMNS
    private val rows = if (files.isLight) 72 else ROWS
    private val samples = if (!files.isLight) SAMPLES else if (part < 1) 1 else 2
    private val share = if (!files.isLight) part else if (part < 1) 0.36f else 0.6f
    private val rise = Program(files, "screen.vert", "waves_rise.frag")
    private val sky = Program(files, "waves_sky.vert", "light.frag")
    private val rock = Program(files, "waves_rock.vert", "waves_rock.frag")
    private val spark = Program(files, "waves_spark.vert", "dot.frag")
    private val tone = Program(files, "screen.vert", "waves_tone.frag")

    private val ear = WavesState()
    private var isCalm = false
    private var flight = CanyonFlight()
    private val history = Target(Target.Format.NUMBERS, WavesState.BANDS, WavesState.SLOTS)
    private val path = Target(Target.Format.PAIRS, Canyon.MARKS, 1)
    private val marks = FloatArray(Canyon.MARKS * 2)

    /** Высоты местности, посчитанные один раз за кадр. */
    private val grid = Target(Target.Format.PLACES, columns, rows)
    private var scene: Target? = null

    /** Черновик со сглаживанием краёв и глубиной. */
    private val rough = Target.newFrame()
    private val layers = IntArray(2)

    override fun draw(frame: EffectFrame) {
        val state = frame.state
        ear.advance(state)
        if (isCalm != frame.isCalm) {
            isCalm = frame.isCalm
            flight = CanyonFlight(isCalm)
        }
        flight.advance(state.step * state.presence, ear.energy.toDouble(), ear.flash.toDouble())
        flight.marks(marks)
        history.fill(ear.history)
        path.fill(marks)
        val scene = prepare((frame.width * share).toInt(), (frame.height * share).toInt())
        val values = values(frame, scene)

        grid.draw()
        rise.use("history" to history, "path" to path)
        rise.set(values)
        drawWhole()

        paint(scene, values)
        scene.draw()
        GL.glBindFramebuffer(GL.GL_READ_FRAMEBUFFER, rough)
        GL.glBlitFramebuffer(0, 0, scene.width, scene.height, 0, 0, scene.width, scene.height, GL.GL_COLOR_BUFFER_BIT, GL.GL_NEAREST)
        // Черновик больше не нужен: иначе видеочип зря переписывал бы его в память.
        GL.glInvalidateFramebuffer(GL.GL_READ_FRAMEBUFFER, 2, intArrayOf(GL.GL_COLOR_ATTACHMENT0, GL.GL_DEPTH_ATTACHMENT), 0)
        scene.shrink()

        drawToScreen(frame.width, frame.height)
        tone.use("scene" to scene)
        tone.set(values)
        tone["w.size"] = frame.size
        tone["dim"] = dim
        drawWhole()
    }

    private fun values(frame: EffectFrame, scene: Target): Map<String, Any> {
        val state = frame.state
        return mapOf(
            "w.colors" to frame.palette.colors, "w.size" to floatArrayOf(scene.width.toFloat(), scene.height.toFloat()), "w.time" to frame.time,
            "w.eye" to floatArrayOf(flight.x.toFloat(), flight.y.toFloat(), (flight.z % Canyon.LAP).toFloat()),
            "w.yaw" to flight.yaw.toFloat(), "w.pitch" to flight.pitch.toFloat(), "w.roll" to flight.roll.toFloat(),
            "w.level" to state.level * state.presence, "w.presence" to state.presence, "w.shift" to ear.shift, "w.energy" to ear.energy,
            "w.flash" to if (isCalm) 0f else ear.flash, "w.sparks" to 0.35f + 0.65f * state.presence,
            // Для неба и искр: небо заслоняет фон, у искры мягкий край.
            "solid" to 1f, "edge" to 0.25f,
        )
    }

    private fun paint(scene: Target, values: Map<String, Any>) {
        GL.glBindFramebuffer(GL.GL_FRAMEBUFFER, rough)
        GL.glViewport(0, 0, scene.width, scene.height)
        GL.glDepthMask(true)
        GL.glClearColor(0f, 0f, 0f, 0f)
        GL.glClear(GL.GL_COLOR_BUFFER_BIT or GL.GL_DEPTH_BUFFER_BIT)
        GL.glEnable(GL.GL_DEPTH_TEST)
        GL.glDepthFunc(GL.GL_LEQUAL)
        GL.glEnable(GL.GL_BLEND)
        GL.glBlendFunc(GL.GL_ONE, GL.GL_ONE_MINUS_SRC_ALPHA)

        GL.glDepthMask(false)
        sky.use()
        sky.set(values)
        GL.glDrawArraysInstanced(GL.GL_TRIANGLE_STRIP, 0, 82, 24)
        // Ближние ряды рисуются первыми, поэтому закрытое ими видеочип не раскрашивает.
        GL.glDepthMask(true)
        rock.use("grid" to grid)
        rock.set(values)
        GL.glDrawArraysInstanced(GL.GL_TRIANGLE_STRIP, 0, columns * 2, rows - 1)
        GL.glDepthMask(false)
        spark.use("history" to history, "path" to path)
        spark.set(values)
        GL.glDrawArrays(GL.GL_POINTS, 0, sparks)
        GL.glDepthMask(true)
        GL.glDisable(GL.GL_DEPTH_TEST)
        GL.glDisable(GL.GL_BLEND)
    }

    private fun prepare(width: Int, height: Int): Target {
        scene?.let { if (it.width == width && it.height == height) return it else it.release() }
        GL.glDeleteRenderbuffers(2, layers, 0)
        GL.glGenRenderbuffers(2, layers, 0)
        val most = IntArray(1)
        GL.glGetInternalformativ(GL.GL_RENDERBUFFER, GL.GL_R16F, GL.GL_SAMPLES, 1, most, 0)
        GL.glBindFramebuffer(GL.GL_FRAMEBUFFER, rough)
        val kinds = listOf(GL.GL_R16F to GL.GL_COLOR_ATTACHMENT0, GL.GL_DEPTH_COMPONENT24 to GL.GL_DEPTH_ATTACHMENT)
        kinds.forEachIndexed { index, (format, spot) ->
            GL.glBindRenderbuffer(GL.GL_RENDERBUFFER, layers[index])
            GL.glRenderbufferStorageMultisample(GL.GL_RENDERBUFFER, min(most[0], samples), format, width, height)
            GL.glFramebufferRenderbuffer(GL.GL_FRAMEBUFFER, spot, GL.GL_RENDERBUFFER, layers[index])
        }
        Target.checkFrame("волн")
        return Target(Target.Format.LIGHT, width, height, hasMips = true).also { scene = it }
    }

    companion object {
        const val SPARKS = 98_304
        // Эти числа знает и `waves_ground.glsl`.
        private const val COLUMNS = 240
        private const val ROWS = 190
        private const val SAMPLES = 4
    }
}
