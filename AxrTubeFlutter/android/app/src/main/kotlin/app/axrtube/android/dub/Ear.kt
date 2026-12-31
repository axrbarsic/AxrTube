package app.axrtube.android.dub

import android.os.Process
import java.util.concurrent.Executors

/** Распознавание речи TinyASR: лежит в одной библиотеке с переводчиком. */
object EarEngine {
    @JvmStatic external fun language(folder: String, sound: FloatArray, rate: Int): String?
    @JvmStatic external fun open(folder: String, model: String, language: String): Long
    @JvmStatic external fun hear(ear: Long, sound: FloatArray, rate: Int): String?
    @JvmStatic external fun close(ear: Long)
}

/** Слышит речь в звуке ролика, взятом из файла. Работает в своём потоке, одна работа за раз. */
class Ear {
    private val work = Executors.newSingleThreadExecutor()
    @Volatile private var turn = 0

    /** На каком языке говорят; `null` — речи не слышно. */
    fun language(path: String, folder: String, answer: (String?) -> Unit) = run(answer) { _ ->
        val parts = mutableListOf<FloatArray>()
        var rate = 0
        SoundFile.read(path) { part, now ->
            parts += part
            rate = now
            parts.sumOf { it.size } < ENOUGH * now
        }
        val whole = FloatArray(parts.sumOf { it.size })
        parts.fold(0) { at, part -> part.copyInto(whole, at).let { at + part.size } }
        EarEngine.language(folder, whole, rate)
    }

    /**
     * Рассказывает услышанное по ходу дела: слова и до какого места, в миллисекундах, звук уже прослушан.
     * В ответ `true`, если дослушали до конца.
     */
    fun hear(path: String, folder: String, model: String, language: String, heard: (String, Long) -> Unit, answer: (Boolean) -> Unit) =
        run({ answer(it ?: false) }) { isOn ->
            val ear = EarEngine.open(folder, model, language)
            check(ear != 0L)
            try {
                var place = 0.0
                var rate = 0
                var isFine = true
                fun pass(sound: FloatArray): Boolean {
                    val words = EarEngine.hear(ear, sound, rate) ?: error("сбой распознавания")
                    place += sound.size * 1000.0 / rate
                    heard(words, place.toLong())
                    return isOn()
                }
                SoundFile.read(path) { part, now ->
                    rate = now
                    isFine = pass(part)
                    isFine
                }
                isFine && pass(FloatArray(0))
            } finally {
                EarEngine.close(ear)
            }
        }

    fun stop() {
        turn++
    }

    private fun <Answer> run(answer: (Answer?) -> Unit, job: (isOn: () -> Boolean) -> Answer?) {
        val mine = ++turn
        work.execute {
            // Чуть уступает экрану, но не уходит на медленные ядра.
            Process.setThreadPriority(4)
            val isOn = { turn == mine }
            answer(if (isOn() && InterpreterEngine.isHere) runCatching { job(isOn) }.getOrNull() else null)
        }
    }

    fun shutdown() {
        stop()
        work.shutdown()
    }

    private companion object {
        /** Столько секунд хватает, чтобы узнать язык даже после долгой музыки. */
        const val ENOUGH = 180
    }
}
