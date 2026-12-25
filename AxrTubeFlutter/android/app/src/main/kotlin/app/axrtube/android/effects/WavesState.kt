package app.axrtube.android.effects

import kotlin.math.max
import kotlin.math.pow

/** Что знают «Волны 3D» и «Рой»: какие частоты звучали только что и сколько в ролике голоса. */
class WavesState {
    /** Подряд: полосы нынешнего мгновения, затем всё более давних. */
    val history = FloatArray(BANDS * SLOTS)

    /** Доля мгновения до следующего сдвига: без неё волна шла бы ступеньками. */
    var shift = 0f
        private set

    /** Сколько голоса было за последнюю секунду. */
    var energy = 0f
        private set
    var flash = 0f
        private set
    private val live = FloatArray(BANDS)
    private var loudest = 0.6f
    private var sinceSlot = 0.0

    fun advance(state: SoundState) {
        val step = state.step
        val sound = state.level * state.presence
        val hit = state.hit * state.presence
        energy += (sound - energy) * share(step, if (sound > energy) 0.5 else 1.4).toFloat()
        flash += (hit - flash) * share(step, if (hit > flash) 0.03 else 0.3).toFloat()
        hear(state, step)

        sinceSlot += step
        while (sinceSlot >= SLOT_STEP) {
            sinceSlot -= SLOT_STEP
            history.copyInto(history, BANDS, 0, history.size - BANDS)
            live.copyInto(history)
        }
        live.copyInto(history)
        shift = (sinceSlot / SLOT_STEP).toFloat()
    }

    /** Уровень подстраивается под ролик: тихая запись поднимает волны так же высоко, как громкая. */
    private fun hear(state: SoundState, step: Double) {
        val isSilent = state.bands.isEmpty()
        val bands = if (isSilent) FloatArray(BANDS) else resample(state.bands, BANDS)
        val peak = max(bands.max(), 0.5f)
        if (!isSilent) loudest += (peak - loudest) * share(step, if (peak > loudest) 0.12 else 4.0).toFloat()
        for (index in live.indices) {
            val part = ((bands[index] - loudest + DEPTH) / DEPTH).coerceIn(0f, 1.1f)
            val goal = part.pow(1.5f) * (0.1f + 0.9f * state.level) * state.presence
            live[index] += (goal - live[index]) * share(step, if (goal > live[index]) 0.03 else 0.16).toFloat()
        }
    }

    companion object {
        const val BANDS = 24

        /** Столько мгновений помнят волны, это 1,7 секунды: за них звук доходит до горизонта. */
        const val SLOTS = 40
        private const val SLOT_STEP = 1.0 / 24

        /** Тише самой громкой полосы на столько — уже ровная вода. */
        private const val DEPTH = 0.5f
    }
}
