package app.axrtube.android.talk

import android.os.Build
import android.os.Process
import app.axrtube.android.dub.InterpreterEngine
import app.axrtube.android.dub.SoundFile
import java.util.concurrent.Executors

/** Кто из людей говорит: blood-stt и модель NVIDIA. Машинный код собирает `Tools/crowd_engine.sh`. */
object CrowdEngine {
    val isHere get() = InterpreterEngine.isHere && Build.VERSION.SDK_INT >= 28 && Process.is64Bit()

    @JvmStatic external fun open(model: String): Long
    @JvmStatic external fun hear(crowd: Long, sound: FloatArray, rate: Int): String?
    @JvmStatic external fun close(crowd: Long)
}

/** Слушает звук ролика из файла и рассказывает, кто когда говорил. Одна работа за раз. */
class Crowd {
    private val work = Executors.newSingleThreadExecutor()
    @Volatile private var turn = 0

    /** [news] — что изменилось и до какого места, в миллисекундах, звук прослушан. В ответ `true`, если дослушали. */
    fun hear(path: String, model: String, news: (String, Long) -> Unit, answer: (Boolean) -> Unit) {
        val mine = ++turn
        work.execute {
            // Голос ролика важнее: пока он готовится, уступаем ему.
            Process.setThreadPriority(6)
            answer(turn == mine && CrowdEngine.isHere && runCatching { listen(path, model, news) { turn == mine } }.getOrDefault(false))
        }
    }

    private fun listen(path: String, model: String, news: (String, Long) -> Unit, isOn: () -> Boolean): Boolean {
        val crowd = CrowdEngine.open(model)
        check(crowd != 0L)
        try {
            var place = 0.0
            var rate = 0
            var isFine = true
            fun pass(sound: FloatArray): Boolean {
                val lines = CrowdEngine.hear(crowd, sound, rate) ?: error("сбой")
                place += sound.size * 1000.0 / rate
                news(lines, place.toLong())
                return isOn()
            }
            SoundFile.read(path) { part, now ->
                rate = now
                isFine = pass(part)
                isFine
            }
            return isFine && rate > 0 && pass(FloatArray(0))
        } finally {
            CrowdEngine.close(crowd)
        }
    }

    fun stop() {
        turn++
    }

    fun shutdown() {
        stop()
        work.shutdown()
    }
}
