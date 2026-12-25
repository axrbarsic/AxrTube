package app.axrtube.android.streams

/** Когда докачивать ролик: плееру сеть нужнее, поэтому сначала его запас. */
object FillPlan {
    enum class Step { START, STOP, WAIT }

    private const val ENOUGH_MS = 25_000L
    private const val SHORT_MS = 10_000L

    fun next(isRunning: Boolean, positionMs: Long, bufferedMs: Long, durationMs: Long): Step {
        val ahead = bufferedMs - positionMs
        val isReady = durationMs > 0 && bufferedMs >= durationMs - 1000
        return when {
            isRunning && ahead < SHORT_MS && !isReady -> Step.STOP
            !isRunning && durationMs > 0 && (ahead >= ENOUGH_MS || isReady) -> Step.START
            else -> Step.WAIT
        }
    }

    /** Пауза после неудачи. */
    fun retryMs(attempt: Int): Long = minOf(30_000L, 1000L shl minOf(attempt, 5))

    /** Соседние скачанные куски на полосе сливаются в один отрезок, секунды. */
    fun joined(parts: List<Pair<Double, Double>>): List<Pair<Double, Double>> {
        val joined = ArrayList<Pair<Double, Double>>()
        for ((start, end) in parts.sortedBy { it.first }) {
            val last = joined.lastOrNull()
            if (last != null && start <= last.second + 0.05) joined[joined.lastIndex] = last.first to maxOf(last.second, end)
            else joined.add(start to end)
        }
        return joined
    }
}
