package app.axrtube.android.effects

import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt

/** Поворот в пространстве (кватернион). */
data class Turn(val x: Double, val y: Double, val z: Double, val w: Double) {
    operator fun times(o: Turn) = Turn(
        w * o.x + x * o.w + y * o.z - z * o.y,
        w * o.y - x * o.z + y * o.w + z * o.x,
        w * o.z + x * o.y - y * o.x + z * o.w,
        w * o.w - x * o.x - y * o.y - z * o.z,
    )

    fun normalized(): Turn {
        val long = sqrt(x * x + y * y + z * z + w * w)
        return Turn(x / long, y / long, z / long, w / long)
    }

    /** Часть пути к другому повороту самой короткой дорогой. */
    fun toward(goal: Turn, part: Double): Turn {
        var near = x * goal.x + y * goal.y + z * goal.z + w * goal.w
        val side = if (near < 0) -1.0 else 1.0
        near = abs(near)
        var mine = 1 - part
        var other = part
        if (near < 0.9995) {
            val angle = acos(near)
            mine = sin(mine * angle) / sin(angle)
            other = sin(other * angle) / sin(angle)
        }
        other *= side
        return Turn(x * mine + goal.x * other, y * mine + goal.y * other, z * mine + goal.z * other, w * mine + goal.w * other).normalized()
    }

    /** Три столбца по четыре числа, как их ждёт видеочип. */
    fun columns(): FloatArray = floatArrayOf(
        (1 - 2 * (y * y + z * z)).toFloat(), (2 * (x * y + z * w)).toFloat(), (2 * (x * z - y * w)).toFloat(), 0f,
        (2 * (x * y - z * w)).toFloat(), (1 - 2 * (x * x + z * z)).toFloat(), (2 * (y * z + x * w)).toFloat(), 0f,
        (2 * (x * z + y * w)).toFloat(), (2 * (y * z - x * w)).toFloat(), (1 - 2 * (x * x + y * y)).toFloat(), 0f,
    )

    companion object {
        val none = Turn(0.0, 0.0, 0.0, 1.0)

        /** @param axis единичной длины. */
        fun around(axis: DoubleArray, angle: Double): Turn {
            val s = sin(angle / 2)
            return Turn(axis[0] * s, axis[1] * s, axis[2] * s, cos(angle / 2))
        }
    }
}
