package app.axrtube.android.effects.words

import app.axrtube.android.effects.SoundState
import kotlin.math.sin

/**
 * Как летит камера над водой: кренится в поворот, ныряет и набирает высоту.
 * Голос прибавляет скорости, а узор манёвров не повторяется минутами.
 */
class SeaCruise {
    /** Сколько волн пролетело, с долей. */
    var flight = 0.0
        private set
    private var time = 0.0

    val roll get() = (0.27 * turn).toFloat()

    /** Куда смотрит нос, в долях дальности: чуть вперёд поворота. */
    val yaw get() = (0.24 * turn).toFloat()

    /** Высота полёта: единица — обычная. */
    val height get() = (1 + 0.30 * (0.6 * sin(time * 0.41 + 2) + 0.4 * sin(time * 0.73))).toFloat()
    private val turn get() = 0.62 * sin(time * 0.50) + 0.38 * sin(time * 0.83 + 1.1)

    fun advance(state: SoundState, energy: Float, flash: Float) {
        val step = state.step * state.presence
        flight += step * (1.1 + 2.6 * energy + 1.2 * flash)
        time += step * (0.75 + energy)
    }
}
