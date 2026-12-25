package app.axrtube.android.effects

import kotlin.math.max
import kotlin.math.min

/** Что слышно сейчас: столбики громкости за две секунды, форма звуковой волны и полосы частот. */
class Heard(val bars: FloatArray, val wave: FloatArray, val bands: FloatArray) {
    companion object {
        val nothing = Heard(FloatArray(0), FloatArray(0), FloatArray(0))
    }
}

/** Что эффект слышит: громкость сейчас, удары, форму луча и как быстро он движется. */
class SoundState {
    /** Подряд: нынешний луч, затем отпечатки от свежего к старому. */
    val waves = FloatArray(WAVE * TRAILS)

    /** На сколько сдвинулась каждая точка луча за этот кадр: так он толкает дым. */
    val pushes = FloatArray(WAVE)

    /** Громкость прямо сейчас, 0…1. */
    var level = 0f
        private set

    /** Удар: насколько звук громче, чем был только что. */
    var hit = 0f
        private set

    /** Скорость изменения громкости: плюс раздувает облако, минус сжимает. */
    var surge = 0f
        private set
    var presence = 0f
        private set
    var time = 0.0
        private set

    /** Длина этого кадра для движения. */
    var step = 0.0
        private set

    /** Полосы частот от басов к шипящим. Пусто, когда ничего не звучит. */
    var bands = FloatArray(0)
        private set
    private var usual = 0f
    private var sincePrint = 0.0

    /** Громче или тише обычного: этим дышит полотно стенограммы. */
    val swing get() = level - usual

    /** Рассеялся до конца: рисовать больше нечего. */
    val isSettled get() = presence < 0.004f

    /** @param calm «Уменьшение движения»: толчки почти не видны. */
    fun advance(elapsed: Double, sound: Heard, isPlaying: Boolean, calm: Boolean) {
        val passed = elapsed.coerceIn(0.0, 0.05)
        val force = if (calm) 0.2f else 1f
        step = passed * if (calm) 0.4 else 1.0
        time += step
        val isHeard = isPlaying && sound.bars.isNotEmpty()
        bands = if (isHeard) sound.bands else FloatArray(0)
        presence += ((if (isHeard) 1 else 0) - presence) * share(passed, if (isHeard) 0.35 else 0.9).toFloat()

        val from = max(sound.bars.size - RECENT, 0)
        var sum = 0f
        for (index in from until sound.bars.size) sum += sound.bars[index]
        val loud = if (isHeard) (sum / (sound.bars.size - from)).coerceIn(0f, 1f) else 0f
        val before = level
        level += (loud - level) * share(passed, if (loud > level) 0.025 else 0.11).toFloat()
        surge = if (passed > 0) ((level - before) / passed.toFloat()).coerceIn(-5f, 9f) * force else 0f
        usual += (level - usual) * share(passed, 0.35).toFloat()
        hit = min(max(level - usual - 0.04f, 0f) * 2.2f, 1f) * force

        leavePrint(passed)
        val line = if (isHeard && sound.wave.size > 1) resample(sound.wave, WAVE) else FloatArray(WAVE)
        val follow = share(passed, if (isHeard) 0.022 else 0.25).toFloat()
        for (index in line.indices) {
            val shift = (line[index].coerceIn(-1f, 1f) - waves[index]) * follow
            waves[index] += shift
            pushes[index] = if (isHeard) shift * force else 0f
        }
    }

    private fun leavePrint(elapsed: Double) {
        sincePrint += elapsed
        if (sincePrint < TRAIL_STEP) return
        sincePrint = 0.0
        waves.copyInto(waves, WAVE, 0, waves.size - WAVE)
    }

    companion object {
        const val WAVE = 128
        const val TRAILS = 6

        /** Через столько секунд луч оставляет новый отпечаток. */
        private const val TRAIL_STEP = 0.045

        /** Столько последних столбиков громкости — это «сейчас», около 0,1 с. */
        private const val RECENT = 3
    }
}
