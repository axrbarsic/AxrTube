package app.axrtube.android.effects

import kotlin.math.max

/** Мягкой картине хватает малого размера: слабый видеочип считает её там, а на экран растягивает. */
class Reduced(files: ShaderFiles, private val part: Float) {
    private val copy = Program(files, "screen.vert", "copy.frag")
    private var picture: Target? = null

    /** Готовит малый холст; [draw] рисует в него и получает его размер. */
    fun draw(width: Int, height: Int, draw: (size: FloatArray) -> Unit) {
        val wide = max((width * part).toInt(), 1)
        val high = max((height * part).toInt(), 1)
        val small = picture?.takeIf { it.width == wide && it.height == high }
            ?: Target(Target.Format.PICTURE, wide, high).also { picture?.release(); picture = it }
        small.draw()
        draw(floatArrayOf(wide.toFloat(), high.toFloat()))
        drawToScreen(width, height)
        copy.use("picture" to small)
        copy["size"] = floatArrayOf(width.toFloat(), height.toFloat())
        drawWhole()
    }
}
