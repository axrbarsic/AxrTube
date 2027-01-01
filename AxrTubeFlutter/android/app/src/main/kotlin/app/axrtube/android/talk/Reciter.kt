package app.axrtube.android.talk

import android.media.MediaPlayer
import android.os.Process
import app.axrtube.android.dub.Speaker
import app.axrtube.android.dub.Speech
import app.axrtube.android.dub.Voice
import java.util.concurrent.Executors

/** Читает перевод вслух, фразу за фразой, и проигрывает сохранённые записи. */
class Reciter {
    private val work = Executors.newSingleThreadExecutor()
    private var voice: Voice? = null
    private var folder = ""
    @Volatile private var turn = 0

    /** В ответ `true`, если договорили до конца. [speaker] — который из десяти голосов. */
    fun say(text: String, language: String, folder: String, speaker: Int, answer: (Boolean) -> Unit) {
        val mine = turn
        work.execute {
            Process.setThreadPriority(-2)
            answer(runCatching { recite(text, language, folder, speaker) { turn == mine } }.getOrDefault(false))
        }
    }

    private fun recite(text: String, language: String, folder: String, speaker: Int, isOn: () -> Boolean): Boolean {
        if (!isOn()) return false
        if (this.folder != folder) {
            forget()
            voice = Voice(folder, speaker)
            this.folder = folder
        }
        val voice = voice!!
        val sound = voice.say(text, STEPS, 1.05f, language, speaker)
        if (sound.isEmpty() || !isOn()) return false
        val mouth = Speaker(Speech(0, 0, sound), voice.rate)
        try {
            mouth.follow(true, 1f)
            val most = sound.size * 1000L / voice.rate + 1500
            val began = System.nanoTime()
            while (isOn() && !mouth.isOver && (System.nanoTime() - began) / 1_000_000 < most) Thread.sleep(20)
        } finally {
            mouth.close()
        }
        return isOn()
    }

    /** Сохранённая запись голоса. */
    fun play(path: String, answer: (Boolean) -> Unit) {
        val mine = turn
        work.execute {
            val isWhole = runCatching {
                val player = MediaPlayer()
                try {
                    player.setDataSource(path)
                    player.prepare()
                    player.start()
                    while (turn == mine && player.isPlaying) Thread.sleep(30)
                } finally {
                    player.release()
                }
                turn == mine
            }
            answer(isWhole.getOrDefault(false))
        }
    }

    fun hush() {
        turn++
    }

    /** Модель занимает сотни мегабайт: без нужды не держим. */
    fun rest() {
        hush()
        work.execute(::forget)
    }

    private fun forget() {
        voice?.close()
        voice = null
        folder = ""
    }

    fun shutdown() {
        rest()
        work.shutdown()
    }

    private companion object {
        const val STEPS = 5
    }
}
