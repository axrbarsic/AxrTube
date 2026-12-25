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
    /** Сколько строк лежит до звучащей и как близко к краю куска она может подойти. */
    val before: Int = 5,
    val reserve: Int = 3,
    /** Сила толчка от нового слова: код читается втрое быстрее речи. */
    val knock: Float = 1f,
    val isCode: Boolean = false,
) {
    STRIP(25f, 19, 8, 1f, 1f),
    STAGE(35f, 45, 11, 0.6f, 2.6f),
    CODE_STRIP(14f, 19, 22, 1f, 1f, before = 12, reserve = 9, knock = 0.3f, isCode = true),
    CODE_STAGE(16f, 45, 44, 0.6f, 2.6f, before = 34, reserve = 24, knock = 0.3f, isCode = true);

    val rowHeight get() = (fontSize * 1.48f).roundToInt().toFloat()
    val lineGap get() = if (isCode) 0f else (fontSize * 0.36f).roundToInt().toFloat()

    companion object {
        const val COLUMNS = 27
    }
}
