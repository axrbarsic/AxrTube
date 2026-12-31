package app.axrtube.android.dub

import android.os.Handler
import android.os.Looper
import android.os.Process
import java.util.concurrent.Executors

/** Переводчик TinyTranslate. Машинный код собирает `Tools/voice_engine.sh`. */
object InterpreterEngine {
    val isHere = runCatching { System.loadLibrary("axr_interpreter") }.isSuccess

    @JvmStatic external fun open(folder: String, language: String): Long
    @JvmStatic external fun say(engine: Long, text: String): String?
    @JvmStatic external fun close(engine: Long)
}

/** Переводит на русский в своём потоке. Держит открытым один язык, пока он нужен. */
class Interpreter {
    private val work = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var engine = 0L
    private var opened = ""

    /** Ответ приходит на главный поток; `null` — перевести не вышло. */
    fun translate(folder: String, language: String, texts: List<String>, answer: (List<String>?) -> Unit) = work.execute {
        val done = runCatching {
            Process.setThreadPriority(4)
            check(InterpreterEngine.isHere)
            if (opened != language) {
                close()
                engine = InterpreterEngine.open(folder, language)
                check(engine != 0L)
                opened = language
            }
            texts.map { InterpreterEngine.say(engine, it).orEmpty() }
        }.getOrNull()
        main.post { answer(done) }
    }

    /** Больше не нужен: возвращает память. */
    fun rest() = work.execute(::close)

    private fun close() {
        if (engine != 0L) InterpreterEngine.close(engine)
        engine = 0L
        opened = ""
    }

    fun shutdown() {
        rest()
        work.shutdown()
    }
}
