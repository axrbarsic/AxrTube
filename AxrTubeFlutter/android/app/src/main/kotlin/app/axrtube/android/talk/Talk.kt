package app.axrtube.android.talk

import android.os.Process
import android.os.SystemClock
import app.axrtube.android.dub.InterpreterEngine
import java.io.File
import java.util.concurrent.Executors

/** Живой разговор: TinyASR разбирает слова, blood-stt — кто их сказал. */
object TalkEngine {
    @JvmStatic external fun open(folder: String, languages: String, patience: Int, people: String): Long
    @JvmStatic external fun people(talk: Long): Int
    @JvmStatic external fun hear(talk: Long, sound: FloatArray): String?
    @JvmStatic external fun close(talk: Long)
}

/** Что слушать: языки парами «код=модель», [people] — модель, различающая людей, или пусто. */
class TalkOrder(
    val folder: String,
    val languages: String,
    val people: String,
    val patience: Int,
    val isQuiet: Boolean,
    val withoutNoise: Boolean,
)

/** Слушает микрофон, пока не остановят. О словах и громкости рассказывает через [news]. */
class Talk(private val news: (Map<String, Any?>) -> Unit) {
    private val work = Executors.newSingleThreadExecutor()
    private val tape = Tape(Microphone.RATE * 120)
    @Volatile private var turn = 0
    @Volatile private var microphone: Microphone? = null
    @Volatile private var isMuted = false

    fun start(order: TalkOrder) {
        val mine = ++turn
        microphone?.finish()
        isMuted = false
        work.execute {
            Process.setThreadPriority(-2)
            if (turn != mine) return@execute
            val error = runCatching { listen(order) { turn == mine } }.exceptionOrNull()
            news(mapOf("state" to if (error == null) "over" else "failed", "why" to error?.message))
        }
    }

    private fun listen(order: TalkOrder, isOn: () -> Boolean) {
        check(InterpreterEngine.isHere) { "этот телефон не подходит" }
        val isMany = order.people.isNotEmpty() && CrowdEngine.isHere
        val talk = TalkEngine.open(order.folder, order.languages, order.patience, if (isMany) order.people else "")
        check(talk != 0L) { "распознавание не открылось" }
        try {
            Microphone(order.isQuiet, order.withoutNoise).use { source ->
                microphone = source
                source.isMuted = isMuted
                tape.clear()
                news(mapOf("state" to "listening", "people" to (TalkEngine.people(talk) == 1)))
                var told = 0L
                while (source.isAlive) {
                    if (!isOn()) source.finish()
                    val sound = source.next()
                    if (sound != null) {
                        tape.add(sound)
                        say(TalkEngine.hear(talk, sound))
                    }
                    val now = SystemClock.elapsedRealtime()
                    if (now - told > 90) {
                        told = now
                        news(mapOf("level" to source.level.toDouble(), "lost" to source.lost))
                    }
                }
            }
            say(TalkEngine.hear(talk, FloatArray(0)))
        } finally {
            microphone = null
            TalkEngine.close(talk)
        }
    }

    private fun say(lines: String?) {
        if (checkNotNull(lines) { "сбой распознавания" }.isNotEmpty()) news(mapOf("lines" to lines))
    }

    fun mute(isMuted: Boolean) {
        this.isMuted = isMuted
        microphone?.isMuted = isMuted
    }

    /** Сохраняет сказанное с [from] по [to], миллисекунды от начала разговора. `false` — этого уже нет. */
    fun keep(from: Long, to: Long, file: File) = tape.keep(from, to, file, Microphone.RATE)

    /** Дослушивает сказанное и отпускает микрофон. */
    fun stop() {
        turn++
        microphone?.finish()
    }

    fun shutdown() {
        stop()
        work.shutdown()
    }
}
