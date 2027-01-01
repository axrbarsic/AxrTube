package app.axrtube.android.dub

import android.os.Handler
import android.os.Looper
import android.os.Process
import android.os.SystemClock
import java.util.concurrent.Executors
import kotlin.math.abs

/** Чем говорить: папка модели и номер голоса. */
class VoiceChoice(val folder: String, val speaker: Int)

/**
 * Голос поверх одного ролика. Фразы либо готовит сам ([choice]), либо получает от телефона.
 * [out] — звучать они будут на телевизоре: здесь их только готовят и отдают.
 */
class DubJob(
    val id: String,
    val script: Script,
    private val player: DubbedPlayer,
    private val choice: VoiceChoice?,
    private val out: ((Map<String, Any?>) -> Unit)?,
    private val news: (Map<String, Any?>) -> Unit,
) : Runnable {
    @Volatile private var isOn = true
    @Volatile private var position = player.place
    @Volatile private var rate = 0

    /** Во сколько раз быстрее речи телевизор разбирает присланное. */
    @Volatile private var ease = 0.0
    private var mouth: Mouth? = null
    private var volume = 1f
    private var seenAt = 0L
    private var told = 0L
    private var talked = false
    private var turn = -1

    fun start() {
        script.jump(position)
        if (choice != null) work { prepare(choice) }
        clock.post(this)
    }

    private fun work(what: () -> Unit) = worker.execute {
        // Чуть уступает экрану, но не уходит на медленные ядра: там голос не успел бы.
        Process.setThreadPriority(4)
        if (isOn) runCatching(what).onFailure { tell("error" to it.toString()) }
    }

    private fun prepare(choice: VoiceChoice) {
        Voice(choice.folder, choice.speaker).use { voice ->
            rate = voice.rate
            while (isOn) {
                val task = script.task(position)
                if (task == null) {
                    Thread.sleep(150)
                    continue
                }
                val from = SystemClock.elapsedRealtime()
                val own = Process.getElapsedCpuTime()
                val sound = voice.say(task.text, task.steps, task.speed, speaker = task.voice ?: choice.speaker)
                // Замороженное системой приложение не работает: это время не считаем.
                val spent = minOf(SystemClock.elapsedRealtime() - from, Process.getElapsedCpuTime() - own)
                script.keep(task, sound, voice.rate, spent, isKept = out == null)
                if (out != null && sound.isNotEmpty()) hand(task, Adts.pack(sound, voice.rate), out)
            }
        }
    }

    private fun hand(task: Script.Task, sound: ByteArray, out: (Map<String, Any?>) -> Unit) {
        val (at, end) = script.span(task.index)
        val piece = mapOf("id" to id, "index" to task.index, "at" to at, "end" to end, "text" to task.text, "sound" to sound)
        clock.post { if (isOn) out(piece) }
    }

    /** Телефон прислал готовую фразу. */
    fun give(index: Int, at: Long, end: Long, sound: ByteArray) = work {
        val from = SystemClock.elapsedRealtime()
        val (whole, rate) = Adts.unpack(sound)
        if (whole.isEmpty()) return@work
        ease = whole.size * 1000.0 / rate / maxOf(1, SystemClock.elapsedRealtime() - from)
        this.rate = rate
        script.give(index, at, end, whole, rate)
    }

    /** Стало известно, кто какую фразу говорит. */
    fun cast(voices: Map<Int, Int>, isWhole: Boolean) = script.cast(voices, isWhole, position)

    override fun run() {
        if (!isOn) return
        val isOurs = player.id == id
        val isPlaying = isOurs && player.isSounding
        step(isPlaying, isOurs)
        clock.postDelayed(this, if (isPlaying) 30 else 150)
    }

    private fun step(isPlaying: Boolean, isOurs: Boolean) {
        val now = player.place
        val time = SystemClock.elapsedRealtime()
        val speed = player.pace
        // Место прыгнуло дальше, чем ролик успел бы пройти сам: это перемотка.
        if (seenAt > 0 && (now < position - 400 || now - position > (time - seenAt) * speed + 1200)) {
            hush()
            script.jump(now)
        }
        position = now
        seenAt = time
        if (mouth?.isOver == true || !isOurs) hush()
        if (isPlaying && mouth == null) script.due(now)?.let { mouth = voiceOf(it) }
        mouth?.follow(isPlaying, speed)
        fade(if (mouth != null || isOurs && script.isNear(now)) QUIET else 1f)
        // Раз в секунду, а о начале и конце фразы сразу: по ним светится значок.
        val talks = mouth != null && isPlaying
        if (time - told > 1000 || talks != talked) {
            told = time
            talked = talks
            script.clean(now)
            val isNew = script.turn != turn
            turn = script.turn
            tell(
                "supply" to script.supply(now), "ratio" to if (choice == null) ease else script.ratio, "talks" to talks,
                "plan" to if (isNew) script.plan() else emptyList(),
            )
        }
    }

    private fun voiceOf(speech: Speech): Mouth? = when {
        out != null -> Mime(speech.end, player)
        speech.sound.isEmpty() -> null
        else -> Speaker(speech, rate)
    }

    private fun hush() {
        mouth?.close()
        mouth = null
    }

    /** Громкость оригинала меняется плавно, за четверть секунды. */
    private fun fade(goal: Float) {
        if (abs(goal - volume) < .001f) return
        volume = if (goal < volume) maxOf(goal, volume - .1f) else minOf(goal, volume + .1f)
        player.softness = volume
    }

    private fun tell(vararg facts: Pair<String, Any?>) {
        clock.post { if (isOn) news(mapOf("id" to id, *facts)) }
    }

    fun stop() {
        isOn = false
        clock.removeCallbacks(this)
        hush()
        player.softness = 1f
    }

    private companion object {
        const val QUIET = .18f
        val clock = Handler(Looper.getMainLooper())

        /** Один поток на всех: две модели разом заняли бы гигабайт памяти. */
        val worker = Executors.newSingleThreadExecutor()
    }
}
