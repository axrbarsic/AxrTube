package app.axrtube.android.effects.words

import app.axrtube.android.effects.EffectFrame
import app.axrtube.android.effects.Program
import app.axrtube.android.effects.Reduced
import app.axrtube.android.effects.SceneTools
import app.axrtube.android.effects.SoundState
import app.axrtube.android.effects.Stamps
import app.axrtube.android.effects.Target
import app.axrtube.android.effects.drawToScreen
import app.axrtube.android.effects.drawWhole
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import android.opengl.GLES30 as GL

/** Стенограмма «Монолит»: сплошной текст от края до края. Места слов считает процессор, видеочип только раскрашивает. */
class WallScene(private val tools: SceneTools) : WordsScene(tools.jump) {
    /** Набранный экран текста. */
    private class Sheet(val texture: Target, val places: FloatArray)
    private class Composed(val plan: WallPlan, val page: Int, val ink: WallInk?)

    private val lighting = Program(tools.files, "wall_back.vert", "wall_light.frag")
    private val plating = Program(tools.files, "wall_plate.vert", "wall_glow.frag")
    private val lettering = Program(tools.files, "wall_letter.vert", "wall_ink.frag")
    private val reduced = if (tools.files.isLight) Reduced(tools.files, 0.25f) else null
    private val stamps = Stamps(parts = 3)
    private val letters = SystemLetters(700)
    private var wall = WallState()
    private var plan: WallPlan? = null
    private var needsPlan = false
    private var cornerWidth = 0f
    private var cornerHeight = 0f
    private val sheets = HashMap<Int, Sheet>()
    private val composing = Aside<Composed>()
    private val inking = Aside<Pair<Int, WallInk?>>()

    /** Экран, который напечатать не вышло: второй раз не пробуем. */
    private var refused: Int? = null
    private var lightX = 0f
    private var lightY = 0f

    override fun renewed() {
        needsPlan = true
    }

    override fun corner(width: Float, height: Float) {
        cornerWidth = width
        cornerHeight = height
    }

    override fun touch(x: Float, y: Float) = wall.touch(x, y)
    override fun release() = wall.release()
    override fun isSettled(state: SoundState) = state.isSettled && wall.isSettled && !composing.isBusy && !inking.isBusy

    override fun momentAt(x: Float, y: Float): Double? {
        val plan = plan ?: return null
        if (wall.page !in plan.pages.indices || wall.leaving != null) return null
        val near = wall.cells(wall.page, plan).withIndex().minByOrNull { (_, cell) ->
            hypot(max(max(cell.place.x - x, 0f), x - cell.place.right), max(max(cell.place.y - y, 0f), y - cell.place.bottom))
        } ?: return null
        return plan.words[plan.pages[wall.page].words.first + near.index].start
    }

    override fun draw(frame: EffectFrame) {
        follow(frame)
        wall.advance(frame.state.step, frame.state.swing)
        paint(frame)
    }

    // MARK: Текст

    private fun follow(frame: EffectFrame) {
        val area = WallPlan.Area(frame.wide, frame.high, cornerWidth, cornerHeight)
        composing.take(::open)
        inking.take { (page, ink) -> if (ink != null) show(ink, page) else refused = page }
        if (needsPlan || plan?.area != area) compose(area, frame.moment)
        val plan = plan ?: return
        if (wall.page !in plan.pages.indices) return
        val page = plan.pageAt(frame.moment)
        // Новый экран въезжает, только когда уже набран, а прежний успел уйти.
        wall.say(plan.wordAt(frame.moment), if (page in sheets && wall.leaving == null) page else wall.page)
        val near = listOf(page, page + 1).filter { it in plan.pages.indices }
        keep(near + wall.page + listOfNotNull(wall.leaving))
        val missing = near.firstOrNull { it !in sheets && it != refused } ?: return
        if (!inking.isBusy && !composing.isBusy) inking.start { missing to WallInk.of(plan.pages[missing], plan, tools.density, letters, tools.largest) }
    }

    /** Раскладка всего ролика идёт в стороне. Прежний текст стоит на экране, пока новый не готов. */
    private fun compose(area: WallPlan.Area, moment: Double) {
        if (composing.isBusy) return
        needsPlan = false
        val speech = speech
        composing.start {
            val plan = WallPlan(speech, area, WallInk.measure(letters))
            val page = plan.pageAt(moment)
            Composed(plan, page, plan.pages.getOrNull(page)?.let { WallInk.of(it, plan, tools.density, letters, tools.largest) })
        }
    }

    private fun open(made: Composed) {
        inking.forget()
        refused = null
        keep(emptyList())
        plan = made.plan
        // Раскладка новая: прежние номера слов больше ничего не значат, экран открывается сразу.
        wall = WallState(made.page)
        made.ink?.let { show(it, made.page) }
    }

    private fun show(ink: WallInk, page: Int) {
        sheets.put(page, Sheet(Target.of(ink.ink), ink.places))?.texture?.release()
    }

    /** Оставляет в памяти только нужные экраны. */
    private fun keep(pages: List<Int>) {
        for (page in sheets.keys - pages.toSet()) sheets.remove(page)?.texture?.release()
    }

    // MARK: Кадр

    private fun paint(frame: EffectFrame) {
        val plan = plan
        val shown = if (plan == null) emptyList() else listOfNotNull(wall.leaving, wall.page)
            .mapNotNull { page -> sheets[page]?.let { Triple(page, it, wall.cells(page, plan)) } }
        val values = values(frame, shown.flatMap { it.third })
        fun light() {
            lighting.use()
            lighting.set(values)
            drawWhole()
        }
        if (reduced != null) reduced.draw(frame.width, frame.height) { light() } else {
            drawToScreen(frame.width, frame.height)
            light()
        }
        if (plan == null) return
        GL.glEnable(GL.GL_BLEND)
        GL.glBlendFunc(GL.GL_ONE, GL.GL_ONE_MINUS_SRC_ALPHA)
        for ((page, sheet, cells) in shown) {
            if (sheet.places.size != cells.size * 4) continue
            stamps.fill(stamps(cells, sheet, plan, plan.pages[page].words.first))
            for (program in listOf(plating, lettering)) {
                program.use("page" to sheet.texture)
                program.set(values)
                stamps.draw(cells.size)
            }
        }
        GL.glDisable(GL.GL_BLEND)
    }

    private fun stamps(cells: List<WallState.Cell>, sheet: Sheet, plan: WallPlan, first: Int): FloatArray {
        val list = FloatArray(cells.size * 12)
        cells.forEachIndexed { index, cell ->
            val at = index * 12
            val place = cell.place
            list[at] = place.x
            list[at + 1] = place.y
            list[at + 2] = place.width
            list[at + 3] = place.height
            sheet.places.copyInto(list, at + 4, index * 4, index * 4 + 4)
            list[at + 8] = cell.spoken
            list[at + 9] = cell.said
            list[at + 10] = cell.wave
            list[at + 11] = min(place.height, place.width / plan.words[first + index].width * TALLEST)
        }
        return list
    }

    private fun values(frame: EffectFrame, cells: List<WallState.Cell>): Map<String, Any> {
        val state = frame.state
        // Свет стоит между гаснущим и загорающимся словом, поэтому переходит, а не прыгает.
        var x = 0f
        var y = 0f
        var weight = 0f
        for (cell in cells) {
            x += cell.place.middleX * cell.spoken
            y += cell.place.middleY * cell.spoken
            weight += cell.spoken
        }
        if (weight > 0.001f) {
            lightX = x / weight
            lightY = y / weight
        }
        return mapOf(
            "s.colors" to frame.palette.colors, "s.size" to floatArrayOf(frame.wide, frame.high), "s.time" to (wall.time % 3600).toFloat(),
            "s.light" to floatArrayOf(lightX, lightY, min(frame.wide, frame.high) * (0.34f + 0.16f * state.level), 0f),
            "s.level" to state.level, "s.hit" to state.hit, "s.glow" to min(weight, 1f) * (0.35f + 0.65f * state.presence),
        )
    }

    private companion object {
        /** Дальше этого буквы не вытягиваются, даже если слов на экран не хватило. */
        const val TALLEST = 1.45f
    }
}
