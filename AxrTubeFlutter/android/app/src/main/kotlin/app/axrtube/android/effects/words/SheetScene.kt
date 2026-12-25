package app.axrtube.android.effects.words

import app.axrtube.android.effects.EffectFrame
import app.axrtube.android.effects.Program
import app.axrtube.android.effects.SceneTools
import app.axrtube.android.effects.SoundState
import app.axrtube.android.effects.Target
import app.axrtube.android.effects.TargetPair
import app.axrtube.android.effects.clearTo
import app.axrtube.android.effects.drawToScreen
import app.axrtube.android.effects.drawWhole
import kotlin.math.max
import android.opengl.GLES30 as GL

/** Стенограмма «Желе»: резиновое полотно дышит голосом, тянется за пальцем, а сказанное уходит в дым. */
class SheetScene(private val tools: SceneTools, private val style: SheetStyle) : WordsScene(tools.jump) {
    private val smoke = Program(tools.files, "screen.vert", "sheet_smoke.frag")
    private val paint = Program(tools.files, "sheet_point.vert", "sheet_color.frag")
    private val nodes = Target(Target.Format.PLACES, SheetStyle.COLUMNS, style.rows)
    private val letters = SystemLetters(600)
    private val rubber = Rubber(style)
    private val sheet = SheetState()
    private val typesetting = Aside<Pair<Int, SheetPage?>>()
    private var page: SheetPage? = null
    private var ink: Target? = null
    private var air: TargetPair? = null
    private var needsPage = false

    override fun renewed() {
        needsPage = true
    }

    override fun touch(x: Float, y: Float) = sheet.touch(x, y)
    override fun release() = sheet.release()

    override fun momentAt(x: Float, y: Float) = page?.lineAt(y + sheet.scroll)?.let { speech.phrases.getOrNull(it)?.start }

    override fun isSettled(state: SoundState) = state.isSettled && sheet.isSettled && !typesetting.isBusy

    override fun draw(frame: EffectFrame) {
        typesetting.take { (line, fresh) -> fresh?.let { put(it, line, frame.high) } }
        follow(frame)
        sheet.advance(frame.state.step, frame.state.swing, frame.high)
        val page = page
        val ink = ink
        if (page != null && ink != null) paint(frame, page, ink) else {
            drawToScreen(frame.width, frame.height)
            clearTo(frame.palette)
        }
        sheet.spendKnock()
    }

    /** Держит звучащее слово в набранном куске. Соседний кусок подменяется незаметно, далёкий открывается сразу. */
    private fun follow(frame: EffectFrame) {
        val spoken = speech.lineAt(frame.moment)
        val line = spoken ?: 0
        if (line !in speech.phrases.indices) return
        val now = page
        if (needsPage || now?.width != frame.wide || !now.covers(line, speech.phrases.size)) typeset(line, frame.wide)
        val word = spoken?.let { speech.phrases[it].wordAt(frame.moment) }
        val place = page?.place(line, word ?: 0) ?: return
        sheet.say(place, frame.state.level, frame.high, isSpoken = word != null)
    }

    /** Набор занимает почти целый кадр, поэтому идёт в стороне, а полотно тем временем движется. */
    private fun typeset(line: Int, width: Float) {
        if (typesetting.isBusy) return
        needsPage = false
        val speech = speech
        typesetting.start { line to SheetPage.around(line, speech, width, tools.density, style, letters, tools.largest) }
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
        if (values["s.flow"] != 0f) {
            air.next.draw()
            smoke.use("before" to air.now, "page" to ink)
            smoke.set(values)
            drawWhole()
            air.swap()
        }
        drawToScreen(frame.width, frame.height)
        clearTo(frame.palette)
        paint.use("nodes" to nodes, "page" to ink, "air" to air.now)
        paint.set(values)
        GL.glDrawArrays(GL.GL_TRIANGLES, 0, (SheetStyle.COLUMNS - 1) * (style.rows - 1) * 6)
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
            "s.flow" to sheet.step.toFloat() * max(state.presence, if (pull != null) 1f else 0f), "rows" to style.rows,
        )
    }

    /** Дым размыт по природе: удвоенная чёткость экрана ему не нужна. */
    private fun prepareAir(frame: EffectFrame): TargetPair {
        val width = max((frame.wide * style.air).toInt(), 1)
        val height = max((frame.high * style.air).toInt(), 1)
        air?.let { if (it.now.width == width && it.now.height == height) return it else it.release() }
        return TargetPair(Target.Format.FLOW, width, height).also { air = it }
    }
}
