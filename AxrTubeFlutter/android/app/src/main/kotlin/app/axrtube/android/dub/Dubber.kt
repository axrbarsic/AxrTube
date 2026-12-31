package app.axrtube.android.dub

import android.os.Handler
import android.os.Looper
import android.os.Process
import android.os.SystemClock
import androidx.media3.common.Player
import java.util.concurrent.Executors
import kotlin.math.abs

/**
 * Русский голос поверх ролика. Готовит фразы заранее в своём потоке, говорит их по часам плеера,
 * а оригинал на это время делает тише. Живёт рядом с плеером в службе, поэтому работает и при погашенном экране.
 */
object Dubber {
    private val clock = Handler(Looper.getMainLooper())

    /** Один поток на всех: две модели разом заняли бы гигабайт памяти. */
    private val work = Executors.newSingleThreadExecutor()
    private var job: Job? = null

    /** Новости для приложения: готов ли голос, насколько он быстрый, не сломался ли. */
    var news: ((Map<String, Any?>) -> Unit)? = null

    /** Плеер службы. `null` — служба закрыта, и голос замолкает вместе с ней. */
    var player: Player? = null
        set(value) {
            if (value !== field) stop()
            field = value
        }

    fun start(id: String, folder: String, speaker: Int, phrases: List<Phrase>): Boolean {
        val player = player ?: return false
        stop()
        job = Job(id, folder, speaker, Script(phrases), player).also(Job::start)
        return true
    }

    /** Готов перевод ещё нескольких фраз. */
    fun add(id: String, places: List<Int>, texts: List<String>) {
        job?.takeIf { it.id == id }?.let { job -> places.zip(texts).forEach { (place, text) -> job.script.tell(place, text) } }
    }

    /** Дальше в ролике услышаны ещё фразы. */
    fun more(id: String, phrases: List<Phrase>) {
        job?.takeIf { it.id == id }?.script?.more(phrases)
    }

    fun stop() {
        job?.stop()
        job = null
    }

    private class Job(
        val id: String,
        private val folder: String,
        private val voice: Int,
        val script: Script,
        private val player: Player,
    ) : Runnable {
        @Volatile private var isOn = true
        @Volatile private var position = player.currentPosition
        @Volatile private var rate = 0
        private var speaker: Speaker? = null
        private var volume = 1f
        private var seenAt = 0L
        private var told = 0L
        private var talked = false
        private var turn = -1

        fun start() {
            script.jump(position)
            // Чуть уступает экрану, но не уходит на медленные ядра: там голос не успел бы.
            work.execute {
                Process.setThreadPriority(4)
                if (isOn) runCatching(::prepare).onFailure { tell("error" to it.toString()) }
            }
            clock.post(this)
        }

        private fun prepare() {
            Voice(folder, voice).use { voice ->
                rate = voice.rate
                while (isOn) {
                    val task = script.task(position)
                    if (task == null) {
                        Thread.sleep(150)
                        continue
                    }
                    val from = SystemClock.elapsedRealtime()
                    val sound = voice.say(task.text, task.steps, task.speed)
                    script.keep(task, sound, voice.rate, SystemClock.elapsedRealtime() - from)
                }
            }
        }

        override fun run() {
            if (!isOn) return
            val isPlaying = player.isPlaying && player.currentMediaItem?.mediaId == id
            step(isPlaying)
            clock.postDelayed(this, if (isPlaying) 30 else 150)
        }

        private fun step(isPlaying: Boolean) {
            val now = player.currentPosition
            val time = SystemClock.elapsedRealtime()
            val speed = player.playbackParameters.speed
            // Место прыгнуло дальше, чем ролик успел бы пройти сам: это перемотка.
            if (seenAt > 0 && (now < position - 400 || now - position > (time - seenAt) * speed + 1200)) {
                hush()
                script.jump(now)
            }
            position = now
            seenAt = time
            if (speaker?.isOver == true) hush()
            if (isPlaying && speaker == null) script.due(now)?.let { if (it.sound.isNotEmpty()) speaker = Speaker(it, rate) }
            speaker?.follow(isPlaying, speed)
            fade(if (speaker != null || script.isNear(now)) QUIET else 1f)
            // Раз в секунду, а о начале и конце фразы сразу: по ним светится значок.
            val talks = speaker != null && isPlaying
            if (time - told > 1000 || talks != talked) {
                told = time
                talked = talks
                script.clean(now)
                val isNew = script.turn != turn
                turn = script.turn
                tell(
                    "supply" to script.supply(now), "ratio" to script.ratio, "talks" to talks,
                    "plan" to if (isNew) script.plan() else emptyList(),
                )
            }
        }

        private fun hush() {
            speaker?.close()
            speaker = null
        }

        /** Громкость оригинала меняется плавно, за четверть секунды. */
        private fun fade(goal: Float) {
            if (abs(goal - volume) < .001f) return
            volume = if (goal < volume) maxOf(goal, volume - .1f) else minOf(goal, volume + .1f)
            player.volume = volume
        }

        private fun tell(vararg facts: Pair<String, Any?>) {
            clock.post { if (isOn) news?.invoke(mapOf("id" to id, *facts)) }
        }

        fun stop() {
            isOn = false
            clock.removeCallbacks(this)
            hush()
            player.volume = 1f
        }
    }

    private const val QUIET = .18f
}
