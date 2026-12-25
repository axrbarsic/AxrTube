package app.axrtube.android.effects

import kotlin.random.Random

/** Виды фигур. Порядок тот же, что в `swarm_choice.glsl`. */
enum class Shape {
    BLOOM, KNOT, URCHIN, MANDALA, GALAXY, HELIX, CRYSTAL, LOOPS, FLOWER, HEART, BUTTERFLY, STAR, COMETS, TORNADO, RINGS,
    TESSERACT, LATTICE, GYROID, BRAID, GLOBE,
    NEBULA, MASS, SHEETS, STREAMS, GRID, DUST, TUNNEL;

    val fillsScreen get() = this in space

    /** Помещаются на экран только в одиночку. */
    val isWide get() = this == HELIX || this == GALAXY || this == COMETS

    /** У них есть верх и низ: узнать их можно только прямо. */
    val isUpright get() = this == HEART || this == BUTTERFLY || this == TORNADO || this == HELIX

    companion object {
        /** Фигуры «Роя». */
        val flowing = entries.take(15)

        /** Фигуры «Импульса»: только то, что объёмно с любой стороны. */
        val solid = listOf(TESSERACT, LATTICE, GYROID, BRAID, GLOBE, CRYSTAL, KNOT, URCHIN, STAR, BLOOM, LOOPS, HELIX)

        /** Формы во весь экран. */
        val space = listOf(NEBULA, MASS, SHEETS, STREAMS, GRID, DUST, TUNNEL)

        /** Хороша вторым голосом: обнимает главную фигуру, а не спорит с ней. */
        val companions = listOf(MANDALA, GALAXY, LOOPS, COMETS, RINGS)
    }
}

internal fun Random.within(range: ClosedFloatingPointRange<Float>) =
    range.start + nextFloat() * (range.endInclusive - range.start)

internal fun Random.within(range: ClosedFloatingPointRange<Double>) =
    range.start + nextDouble() * (range.endInclusive - range.start)

/** Одна фигура роя. Поля те же, что у `Figure` в `swarm_solids.glsl`. */
data class SwarmFigure(
    val shape: Shape,
    /** Сколько лепестков, витков или лучей. */
    val folds: Int,
    /** Сколько одинаковых фигур стоит в ряд; соседние отражены, как в калейдоскопе. */
    val copies: Int,
    /** Второе целое число: у каждой фигуры своё значение. */
    val turns: Int,
    val a: List<Float>,
    val b: List<Float>,
    val c: List<Float>,
    val gap: Float,
    val size: Float,
    val seed: Float,
    val pace: Float,
) {
    fun scaled(by: Float) = copy(size = size * by, gap = gap * by)

    /** Новые числа у той же фигуры. Место, размер и ход времени прежние, поэтому она не прыгает. */
    fun reshaped(luck: Random): SwarmFigure {
        val fresh = random(listOf(shape), luck)
        return copy(folds = fresh.folds, turns = fresh.turns, a = fresh.a, b = fresh.b, c = fresh.c)
    }

    companion object {
        /** Случайная фигура: вид, симметрия и ещё шестнадцать дробных чисел. */
        fun random(shapes: List<Shape>, luck: Random, alone: Boolean = false): SwarmFigure {
            fun four() = List(4) { luck.nextFloat() }
            val shape = shapes.random(luck)
            val copies = if (alone || shape.isWide || shape.fillsScreen) 1 else listOf(1, 1, 1, 2, 3, 3, 5).random(luck)
            val room = when (copies) {
                1 -> 1f
                2 -> 0.86f
                3 -> 0.74f
                else -> 0.52f
            }
            val size = if (shape.fillsScreen) luck.within(0.92f..1.12f) else room * luck.within(0.88f..1.18f)
            return SwarmFigure(
                shape, folds = luck.nextInt(3, 10), copies = copies, turns = luck.nextInt(2, 8), a = four(), b = four(), c = four(),
                gap = size * luck.within(1.75f..2.1f), size = size, seed = luck.nextFloat() * 100,
                pace = luck.within(0.5f..1.5f) * if (luck.nextBoolean()) 1 else -1,
            )
        }
    }
}
