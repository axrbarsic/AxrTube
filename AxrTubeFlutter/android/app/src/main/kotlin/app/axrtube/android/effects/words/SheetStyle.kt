package app.axrtube.android.effects.words

import kotlin.math.roundToInt

/** Размеры полотна: полоса под плеером или весь экран. */
enum class SheetStyle(
    val fontSize: Float,
    /** Узлов резины вдоль. Поперёк их всегда [COLUMNS]. */
    val rows: Int,
    /** Сколько фраз набрано после звучащей. */
    val after: Int,
    /** Точек дыма на точку экрана: он размыт, на весь экран хватает меньшего. */
    val air: Float,
    /** Во сколько раз клубы крупнее: на большом экране мелкие слились бы в рябь. */
    val plume: Float,
) {
    STRIP(25f, 19, 8, 1f, 1f),
    STAGE(35f, 45, 11, 0.6f, 2.6f);

    val rowHeight get() = (fontSize * 1.48f).roundToInt().toFloat()
    val lineGap get() = (fontSize * 0.36f).roundToInt().toFloat()

    companion object {
        const val COLUMNS = 27
    }
}
