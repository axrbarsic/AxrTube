package app.axrtube.android.effects

import kotlin.math.atan2
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * Ущелье, по которому летит камера: куда оно сворачивает и как поднимается дно.
 * Периоды подобраны так, что узор холмов и поворотов не повторяется минутами.
 */
object Canyon {
    /** Столько отметок пути получает видеочип и через сколько они стоят. */
    const val MARKS = 200
    const val MARK_STEP = 0.25
    const val MARK_START = -8.0

    /** Через столько узор местности замыкается в круг. */
    const val LAP = 1024.0

    fun center(z: Double) = 2.5 * sin(z * 0.17) + 1.05 * sin(z * 0.31 + 2) + 0.28 * sin(z * 0.67)
    fun floor(z: Double) = 0.72 * sin(z * 0.43) + 0.52 * sin(z * 0.23 + 1.3) + 0.20 * sin(z * 0.89 + 0.4)
}

/**
 * Как летит камера: огибает повороты с креном, ныряет в ложбины и заранее набирает высоту перед холмом.
 * @param calm при «Уменьшении движения» ущелье почти прямое и ровное.
 */
class CanyonFlight(calm: Boolean = false) {
    private val bend = if (calm) 0.08 else 1.0

    /** Сколько пройдено вдоль ущелья. */
    var z = 0.0
        private set
    var x = center(0.0)
        private set
    var y = floor(0.0) + 1.1
        private set

    /** Куда смотрит нос, в радианах: вправо, вверх и крен вправо. */
    var yaw = 0.0
        private set
    var pitch = 0.0
        private set
    var roll = 0.0
        private set
    var speed = 2.0
        private set
    private var drift = 0.0
    private var climb = 0.0

    /** Отметки пути вокруг камеры парами: середина ущелья и высота дна. */
    fun marks(into: FloatArray) {
        for (index in 0 until Canyon.MARKS) {
            val at = z + Canyon.MARK_START + index * Canyon.MARK_STEP
            into[index * 2] = center(at).toFloat()
            into[index * 2 + 1] = floor(at).toFloat()
        }
    }

    private fun center(z: Double) = Canyon.center(z) * bend
    private fun floor(z: Double) = Canyon.floor(z) * bend

    fun advance(step: Double, energy: Double, flash: Double) {
        if (step <= 0) return
        // Вниз разгоняется, в гору теряет ход, голос прибавляет газу.
        val pace = max(1.9 + 3.0 * energy + 1.1 * flash - 1.6 * climb / speed, 1.2)
        speed += (pace - speed) * share(step, 0.45)
        z += speed * step

        // Пружины вместо жёсткого следования: у полёта есть вес.
        drift += ((center(z + 0.5) - x) * 13 - drift * 6.6) * step
        x += drift * step
        val clear = 1.02 + 0.30 * bend * sin(z * 0.11 + 1)
        val hill = max(max(floor(z + 0.2), floor(z + 0.7)), max(floor(z + 1.2), floor(z + 1.8)))
        climb += ((hill + clear - y) * 26 - climb * 9) * step
        y = max(y + climb * step, floor(z) + 0.62)

        val turn = yaw
        val ahead = 3.2
        yaw += (atan2(center(z + ahead) - x, ahead) - yaw) * share(step, 0.22)
        val look = atan2(floor(z + ahead) + clear * 0.62 - y, ahead) * 1.25 - 0.05
        pitch += (look.coerceIn(-0.42, 0.30) - pitch) * share(step, 0.20)
        val bank = ((yaw - turn) / step * 0.95).coerceIn(-0.5, 0.5) * min(bend * 4, 1.0)
        roll += (bank - roll) * share(step, 0.30)
    }
}
