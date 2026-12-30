package app.axrtube.android.effects

import app.axrtube.android.effects.code.CodeShelf

/** Всё, что нужно для одного кадра. */
class EffectFrame(
    val state: SoundState,
    val palette: Palette,
    /** «Уменьшение движения»: без искр и кувырков. */
    val isCalm: Boolean,
    val width: Int,
    val height: Int,
    /** Те же размеры в точках экрана: по ним набирается текст. */
    val wide: Float,
    val high: Float,
    /** Что сейчас звучит, в секундах от начала ролика. */
    val moment: Double,
    val isPlaying: Boolean,
) {
    val size = floatArrayOf(width.toFloat(), height.toFloat())

    /** Время по кругу: у больших чисел теряется дробная часть, и движение стало бы рваным. */
    val time = (state.time % 3600).toFloat()
}

/** Что эффект получает при создании. */
class SceneTools(
    val files: ShaderFiles,
    /** Собственный код приложения. */
    val code: CodeShelf,
    /** Точек экрана в одной точке интерфейса. */
    private val screen: Float,
    /** Самая высокая картинка, которую примет видеочип. */
    val largest: Int,
    /** Просит перемотать ролик, секунды от начала. */
    val jump: (seconds: Double) -> Unit,
) {
    /** С какой чёткостью печатать буквы: картинке грубее экрана лишние точки только мешают. */
    val density get() = if (files.isLight) minOf(screen, Sharpness.LIGHT) else screen
}

/** Живая картинка: каждый кадр получает услышанное и рисует его по-своему. Живёт в потоке видеочипа. */
interface EffectScene {
    /** Рисует кадр прямо на экран. */
    fun draw(frame: EffectFrame)

    /** Замерла до конца: до новых событий рисовать нечего. */
    fun isSettled(state: SoundState): Boolean = state.isSettled

    /** Новости от экрана: слова, касания, время. */
    fun tell(news: Map<String, Any?>) = Unit
}

/** Пять оттенков темы: от фона до самого яркого места. */
class Palette(vararg hex: Int) {
    val colors = FloatArray(20) { at ->
        if (at % 4 == 3) 1f else (hex[at / 4] shr (16 - 8 * (at % 4)) and 0xFF) / 255f
    }

    companion object {
        private val matrix = Palette(0x030B07, 0x06402A, 0x12A05A, 0x4FFF94, 0xE4FFEF)
        private val dark = Palette(0x14181D, 0x163A5F, 0x2272B8, 0x3EA6FF, 0xE6F4FF)
        private val light = Palette(0xF2F4F7, 0xC4DBF5, 0x74ABEA, 0x1F74DB, 0x04306E)

        fun named(name: String?) = when (name) {
            "matrix" -> matrix
            "light" -> light
            else -> dark
        }
    }
}
