package app.axrtube.android.effects.words

import kotlin.math.ceil
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/** Резина под стенограммой: сетка пружин. Каждый узел тянет к своему месту и к соседям, поэтому толчок бежит волной. */
class Rubber(private val style: SheetStyle) {
    private val columns = SheetStyle.COLUMNS
    private val rows = style.rows
    private val count = columns * rows

    /** Насколько сдвинут каждый узел, по четыре числа: вбок, вниз, к зрителю и пустое. */
    var shifts = FloatArray(count * 4)
        private set
    private var fresh = FloatArray(count * 4)
    private var speeds = FloatArray(count * 3)

    /** Самый большой сдвиг: для проверок. */
    val bend get() = (0 until count).maxOf { sqrt(shifts[it * 4] * shifts[it * 4] + shifts[it * 4 + 1] * shifts[it * 4 + 1] + shifts[it * 4 + 2] * shifts[it * 4 + 2]) }

    /** Двигает полотно на один кадр. Шаги мелкие: от крупного жёсткая резина раскачалась бы. */
    fun pull(sheet: SheetState, width: Float, height: Float) {
        if (sheet.step <= 0) return
        val passes = max(1, ceil(sheet.step / LONGEST_STEP).toInt())
        repeat(passes) { pass(sheet, width, height, (sheet.step / passes).toFloat(), sheet.knock / passes) }
    }

    private fun pass(sheet: SheetState, width: Float, height: Float, dt: Float, knock: Float) {
        val plate = sheet.plate
        val middleX = plate.middleX
        val middleY = plate.middleY - sheet.scroll
        val time = (sheet.time % 3600).toFloat()
        val loudness = sqrt(style.plume)
        for (row in 0 until rows) for (column in 0 until columns) {
            val node = row * columns + column
            val x = column / (columns - 1f) * (width + OVERSCAN * 2) - OVERSCAN
            val y = row / (rows - 1f) * (height + OVERSCAN * 2) - OVERSCAN
            val awayX = x - middleX
            val awayY = y - middleY
            val far = sqrt(awayX * awayX + awayY * awayY) + 6

            // Голос: громкость расходится кругами от звучащего слова.
            val sound = value(sheet.voice, far / 560) * exp(-far / 420) * loudness
            // Слово бьёт изнутри.
            val blow = if (knock > 0) knock * exp(-far * far / 5200) else 0f
            // Прокрутка увлекает полотно неровно: середина и края догоняют по-разному.
            val drag = sheet.drag * 0.55f * (0.7f + 0.3f * sin(x * 0.021f + time))

            move(node, row, column, 0, 52f, 2.7f, awayX / far * sound * 3400, awayX / far * blow * 0.55f, dt)
            move(node, row, column, 1, 52f, 2.7f, awayY / far * sound * 3400 + drag, awayY / far * blow * 0.55f, dt)
            move(node, row, column, 2, 150f, 4.2f, sound * 9000, blow, dt)
            sheet.pull?.let { hold(node, x, y, it, dt) }
        }
        shifts = fresh.also { fresh = shifts }
    }

    private fun move(node: Int, row: Int, column: Int, axis: Int, home: Float, brake: Float, push: Float, blow: Float, dt: Float) {
        val at = node * 4 + axis
        var near = 0f
        var sides = 0
        if (column > 0) { near += shifts[at - 4]; sides++ }
        if (column < columns - 1) { near += shifts[at + 4]; sides++ }
        if (row > 0) { near += shifts[at - columns * 4]; sides++ }
        if (row < rows - 1) { near += shifts[at + columns * 4]; sides++ }
        val shift = shifts[at]
        val speed = speeds[node * 3 + axis]
        val force = -shift * home + (near / sides - shift) * 950 - speed * brake + push
        val now = speed + blow + force * dt
        fresh[at] = (shift + now * dt).coerceIn(-240f, 240f)
        speeds[node * 3 + axis] = now.coerceIn(-4000f, 4000f)
    }

    private fun hold(node: Int, x: Float, y: Float, pull: SheetState.Pull, dt: Float) {
        // Чем дальше тянут, тем туже идёт и тем шире захвачено: иначе полотно заломилось бы.
        var pullX = pull.x - pull.fromX
        var pullY = pull.y - pull.fromY
        val tight = 1 + sqrt(pullX * pullX + pullY * pullY) / 260
        pullX /= tight
        pullY /= tight
        val reach = 40 + sqrt(pullX * pullX + pullY * pullY) * 0.5f
        val gapX = x - pull.fromX
        val gapY = y - pull.fromY
        val hold = exp(-(gapX * gapX + gapY * gapY) / (reach * reach)) * (1 - exp(-dt * 100))
        val goal = floatArrayOf(pullX, pullY, 46f)
        for (axis in 0..2) {
            fresh[node * 4 + axis] += (goal[axis] - fresh[node * 4 + axis]) * hold
            speeds[node * 3 + axis] *= 1 - hold
        }
    }

    companion object {
        /** Полотно шире окна: когда его тянут, голых краёв не видно. */
        const val OVERSCAN = 28f
        private const val LONGEST_STEP = 1.0 / 230

        private fun value(list: FloatArray, x: Float): Float {
            val at = x.coerceIn(0f, 1f) * (list.size - 1)
            val low = min(at.toInt(), list.size - 2)
            val part = at - low
            return list[low] + (list[low + 1] - list[low]) * part * part * (3 - 2 * part)
        }
    }
}
