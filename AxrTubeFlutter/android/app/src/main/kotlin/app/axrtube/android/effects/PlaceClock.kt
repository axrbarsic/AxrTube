package app.axrtube.android.effects

/** Что слышно в эту минуту: место ролика и как быстро оно движется; 0 — стоит. */
class Place(val ms: Long, val speed: Float)

/**
 * Место ролика для потока видеочипа. Плеер отвечает только главному потоку, а тот бывает занят,
 * поэтому между ответами время идёт само: кадры не ждут интерфейс.
 */
class PlaceClock {
    private class Known(val place: Place, val atMs: Long)

    @Volatile private var known: Known? = null

    fun set(place: Place?, nowMs: Long) {
        known = place?.let { Known(it, nowMs) }
    }

    fun at(nowMs: Long): Long? {
        val known = known ?: return null
        // Ответа давно нет: дальше гадать нельзя, пусть лучше картинка постоит.
        val passed = (nowMs - known.atMs).coerceIn(0, LONGEST)
        return known.place.ms + (passed * known.place.speed).toLong()
    }

    companion object {
        /** Как часто спрашивать плеер. */
        const val EVERY = 100L
        private const val LONGEST = 1_000L
    }
}
