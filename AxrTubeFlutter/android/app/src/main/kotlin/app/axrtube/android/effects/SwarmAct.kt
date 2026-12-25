package app.axrtube.android.effects

import kotlin.random.Random

/** Одно выступление роя: главная фигура, спутница и то, как частицы перелетают из прежних фигур в новые. */
data class SwarmAct(
    val main: SwarmFigure,
    val side: SwarmFigure,
    /** Какая доля частиц рисует спутницу. */
    val share: Float,
    /** За сколько секунд снимаются с места все частицы и насколько это идёт по порядку, а не вразнобой. */
    val spread: Float,
    val order: Float,
    /** Пружина, которая тянет частицу на место, и её трение: чем оно меньше, тем дольше фигура колышется. */
    val stiffness: Float,
    val damping: Float,
    /** Как сильно полосы звука раздувают фигуру. */
    val swell: Float,
    val style: Int,
    val length: Double,
) {
    companion object {
        const val STYLES = 6

        fun random(avoiding: List<Shape>, calm: Boolean, temper: SwarmTemper, luck: Random): SwarmAct {
            val fresh = temper.shapes.filter { it !in avoiding }.ifEmpty { temper.shapes }
            val main = SwarmFigure.random(fresh, luck)
            val side = SwarmFigure.random(temper.companions.filter { it != main.shape }, luck, alone = true)
            return SwarmAct(
                main = main.scaled(temper.main),
                side = side.copy(size = side.size * temper.side),
                share = if (luck.nextFloat() < temper.pairs) luck.within(temper.share) else 0.05f,
                spread = luck.within(temper.spread),
                order = luck.nextFloat(),
                stiffness = luck.within(temper.stiffness) * if (calm) 0.4f else 1f,
                damping = if (calm) 1f else luck.within(temper.damping),
                swell = luck.within(temper.swell) * if (calm) 0.4f else 1f,
                style = luck.nextInt(STYLES),
                length = luck.within(temper.length) * if (calm) 2 else 1,
            )
        }
    }
}

/** Характер роя: из каких фигур он выбирает, как часто их меняет и насколько резко летают частицы. */
class SwarmTemper(
    val shapes: List<Shape>,
    val companions: List<Shape>,
    /** Сколько секунд живёт фигура и сколько её нельзя сменить даже громким ударом. */
    val length: ClosedFloatingPointRange<Double>,
    val shortest: Double,
    /** С какой силы звук считается ударом, как часто удары возможны и какая их доля меняет фигуру. */
    val threshold: Float,
    val shockRest: Double,
    val changes: Double,
    /** Какая доля смен оставляет тот же вид фигуры и меняет только её числа. */
    val mutates: Double,
    /** Отдых между кувырками, как они часты и их длительность по сравнению с «Роем». */
    val flipRest: Double,
    val flips: Double,
    val haste: Double,
    /** Размеры главной фигуры и спутницы, как часто спутница заметна и сколько частиц ей достаётся. */
    val main: Float,
    val side: Float,
    val pairs: Float,
    val share: ClosedFloatingPointRange<Float>,
    /** Держать фигуры вдоль экрана, чтобы он всегда был занят от края до края. */
    val isWide: Boolean,
    /** Во сколько раз быстрее течёт время внутри фигур: в тишине и на громком звуке. */
    val rush: ClosedFloatingPointRange<Double>,
    val spread: ClosedFloatingPointRange<Float>,
    val stiffness: ClosedFloatingPointRange<Float>,
    val damping: ClosedFloatingPointRange<Float>,
    val swell: ClosedFloatingPointRange<Float>,
) {
    companion object {
        /** «Рой»: частицы колышутся и подолгу собираются. */
        val flow = SwarmTemper(
            shapes = Shape.flowing, companions = Shape.companions, length = 4.2..8.5, shortest = 2.8,
            threshold = 0.34f, shockRest = 0.28, changes = 0.3, mutates = 0.0, flipRest = 2.0, flips = 0.55, haste = 1.0,
            main = 1f, side = 1.45f, pairs = 0.6f, share = 0.12f..0.34f, isWide = false, rush = 1.0..1.0,
            spread = 0.3f..1.5f, stiffness = 16f..46f, damping = 0.38f..0.85f, swell = 0.25f..0.6f,
        )

        /**
         * «Импульс»: всё занято от края до края, фигуры, массы и россыпи точек сменяют друг друга по нескольку раз в секунду.
         * `stiffness` здесь — быстрота полёта, `damping` — изгиб пути.
         */
        val pulse = SwarmTemper(
            shapes = Shape.solid + Shape.space, companions = Shape.space, length = 0.24..0.75, shortest = 0.13,
            threshold = 0.1f, shockRest = 0.1, changes = 0.85, mutates = 0.35, flipRest = 0.7, flips = 0.25, haste = 0.42,
            main = 1.3f, side = 1f, pairs = 1f, share = 0.25f..0.5f, isWide = true, rush = 2.5..8.0,
            spread = 0f..0.04f, stiffness = 42f..70f, damping = 0.2f..0.8f, swell = 0.4f..0.8f,
        )
    }
}
