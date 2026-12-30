package app.axrtube.android.effects.words

import app.axrtube.android.effects.EffectFrame
import app.axrtube.android.effects.Program
import app.axrtube.android.effects.SceneTools
import app.axrtube.android.effects.SoundState
import app.axrtube.android.effects.Target
import app.axrtube.android.effects.TargetPair
import app.axrtube.android.effects.WavesScene
import app.axrtube.android.effects.clearTo
import app.axrtube.android.effects.drawToScreen
import app.axrtube.android.effects.drawWhole
import kotlin.math.max
import android.opengl.GLES30 as GL

/** «Желе» и «Код»: резиновое полотно дышит голосом, тянется за пальцем, а сказанное уходит в дым. */
class SheetScene(private val tools: SceneTools, private val style: SheetStyle) : WordsScene(tools.jump) {
    private val isLight = tools.files.isLight

    /** Экран телевизора низкий: полотну хватает редкой сетки, а дыму малого холста. */
    private val rows = if (isLight) LIGHT_ROWS else style.rows
    private val part = if (isLight) style.air / 2 else style.air
    private val script: SheetScript = if (style.isCode) CodeScript(tools.code) else SpeechScript { speech }
    private val smoke = Program(tools.files, "screen.vert", "sheet_smoke.frag")
    private val puffs = Program(tools.files, "screen.vert", "sheet_haze.frag")
    private val paint = Program(tools.files, if (isLight) "sheet_light.vert" else "sheet_point.vert", if (isLight) "sheet_light.frag" else "sheet_color.frag")
    private val under = if (style.under > 0) WavesScene(tools.files, style.under, WavesScene.SPARKS / 2, dim = 0.68f) else null
    private val nodes = Target(Target.Format.PLACES, SheetStyle.COLUMNS, rows)
    private val rubber = if (isLight) Rubber(style, rows, longest = 1.0 / 100) else Rubber(style)
    private val sheet = SheetState()
    private val typesetting = Aside<Pair<Int, SheetPage?>>()
    private var page: SheetPage? = null
    private var ink: Target? = null
    private var air: TargetPair? = null
    private var haze: Target? = null
    private var needsPage = false
    private var isEven = false

    /** Время, на которое дым ещё не сдвинут. */
    private var flow = 0f

    override fun renewed() {
        needsPage = true
    }

    override fun touch(x: Float, y: Float) = sheet.touch(x, y)
    override fun release() = sheet.release()

    override fun momentAt(x: Float, y: Float) = page?.lineAt(y + sheet.scroll)?.let(script::startOf)

    override fun isSettled(state: SoundState) = state.isSettled && sheet.isSettled && !typesetting.isBusy && !script.isLoading

    override fun draw(frame: EffectFrame) {
        typesetting.take { (line, fresh) -> fresh?.let { put(it, line, frame.high) } }
        follow(frame)
        sheet.advance(frame.state.step, frame.state.swing, frame.high)
        val page = page
        val ink = ink
        if (page != null && ink != null) paint(frame, page, ink) else ground(frame)
        sheet.spendKnock()
    }

    /** То, на чём лежит полотно: ровный фон или полёт над хребтами. */
    private fun ground(frame: EffectFrame) {
        if (under != null) return under.draw(frame)
        drawToScreen(frame.width, frame.height)
        clearTo(frame.palette)
    }

    /** Держит звучащее слово в набранном куске. Соседний кусок подменяется незаметно, далёкий открывается сразу. */
    private fun follow(frame: EffectFrame) {
        val at = script.follow(frame) ?: return
        val now = page
        if (needsPage || now?.width != frame.wide || !now.covers(at.line, at.count)) typeset(at.line, frame.wide)
        val place = page?.place(at.line, at.word ?: 0) ?: return
        sheet.say(place, frame.state.level, frame.high, isSpoken = at.word != null, force = style.knock)
    }

    /** Набор занимает почти целый кадр, поэтому идёт в стороне, а полотно тем временем движется. */
    private fun typeset(line: Int, width: Float) {
        if (typesetting.isBusy) return
        needsPage = false
        val typeset = script.typesetter(line, width, tools.density, style, tools.largest)
        typesetting.start { line to typeset() }
    }

    private fun put(fresh: SheetPage, line: Int, height: Float) {
        val old = page?.takeIf { it.width == fresh.width }?.place(line, 0)
        page = fresh
        ink?.release()
        ink = Target.of(fresh.ink)
        val place = fresh.place(line, 0) ?: return
        if (old != null) sheet.shift(place.y - old.y) else sheet.jump(place, height)
    }

    private fun paint(frame: EffectFrame, page: SheetPage, ink: Target) {
        rubber.pull(sheet, frame.wide, frame.high)
        nodes.fill(rubber.shifts)
        val air = prepareAir(frame)
        val values = values(frame, page)
        // На паузе дым застывает вместе с текстом, а не тает впустую.
        flow += values["s.flow"] as Float
        // Слабому видеочипу дым и клубы по очереди, через кадр: они медленные, и глаз этого не видит.
        isEven = !isEven
        if (flow != 0f && (isEven || !isLight)) {
            air.next.draw()
            smoke.use("before" to air.now, "page" to ink)
            smoke.set(values)
            smoke["s.flow"] = flow
            flow = 0f
            drawWhole()
            air.swap()
        }
        val haze = haze ?: Target(Target.Format.COLOR, air.now.width, air.now.height).also { haze = it }
        if (!isEven || !isLight) {
            haze.draw()
            puffs.use("before" to air.now)
            puffs.set(values)
            drawWhole()
        }
        ground(frame)
        if (under != null) {
            GL.glEnable(GL.GL_BLEND)
            GL.glBlendFunc(GL.GL_ONE, GL.GL_ONE_MINUS_SRC_ALPHA)
        }
        paint.use("nodes" to nodes, "page" to ink, "air" to air.now, "haze" to haze)
        paint.set(values)
        GL.glDrawArrays(GL.GL_TRIANGLES, 0, (SheetStyle.COLUMNS - 1) * (rows - 1) * 6)
        GL.glDisable(GL.GL_BLEND)
    }

    private fun values(frame: EffectFrame, page: SheetPage): Map<String, Any> {
        val state = frame.state
        val plate = sheet.plate
        val pull = sheet.pull
        return mapOf(
            "s.colors" to frame.palette.colors, "s.plate" to floatArrayOf(plate.x, plate.y - sheet.scroll, plate.width, plate.height),
            "s.size" to floatArrayOf(frame.wide, frame.high), "s.page" to floatArrayOf(page.width, page.height),
            "s.grabNow" to floatArrayOf(pull?.x ?: 0f, pull?.y ?: 0f), "s.grabSpeed" to floatArrayOf(pull?.speedX ?: 0f, pull?.speedY ?: 0f),
            "s.grab" to if (pull != null) 1f else 0f, "s.time" to (sheet.time % 3600).toFloat(), "s.scroll" to sheet.scroll,
            "s.level" to state.level, "s.hit" to state.hit, "s.glow" to sheet.glow, "s.plume" to style.plume,
            "s.flow" to sheet.step.toFloat() * max(state.presence, if (pull != null) 1f else 0f), "rows" to rows, "isCode" to if (style.isCode) 1 else 0,
            "isClear" to if (under != null) 1 else 0,
        )
    }

    /** Дым размыт по природе: удвоенная чёткость экрана ему не нужна. */
    private fun prepareAir(frame: EffectFrame): TargetPair {
        val width = max((frame.wide * part).toInt(), 1)
        val height = max((frame.high * part).toInt(), 1)
        air?.let { if (it.now.width == width && it.now.height == height) return it else it.release() }
        haze?.release()
        haze = null
        return TargetPair(Target.Format.FLOW, width, height).also { air = it }
    }

    private companion object {
        const val LIGHT_ROWS = 19
    }
}
