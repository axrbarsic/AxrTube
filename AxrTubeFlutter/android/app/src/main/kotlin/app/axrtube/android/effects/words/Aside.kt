package app.axrtube.android.effects.words

import java.util.concurrent.ExecutionException
import java.util.concurrent.Executors
import java.util.concurrent.Future

/** Долгая подготовка в стороне: кадры тем временем идут. Одновременно не больше одной работы. */
class Aside<T> {
    private var work: Future<T>? = null

    val isBusy get() = work != null

    fun start(make: () -> T) {
        if (!isBusy) work = maker.submit<T>(make)
    }

    /** Отдаёт готовое ровно один раз. */
    fun take(use: (T) -> Unit) {
        val ready = work?.takeIf { it.isDone } ?: return
        work = null
        val made = try {
            ready.get()
        } catch (problem: ExecutionException) {
            throw IllegalStateException("набор текста", problem.cause)
        }
        use(made)
    }

    /** Начатое больше не нужно. */
    fun forget() {
        work?.cancel(false)
        work = null
    }

    private companion object {
        val maker = Executors.newSingleThreadExecutor { Thread(it, "axrtube-letters").apply { isDaemon = true } }
    }
}
