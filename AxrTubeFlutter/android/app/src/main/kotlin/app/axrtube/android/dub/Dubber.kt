package app.axrtube.android.dub

import androidx.media3.common.Player

/**
 * Русский голос поверх ролика. Готовит фразы заранее в своём потоке, говорит их по часам плеера,
 * а оригинал на это время делает тише. Живёт рядом с плеером в службе, поэтому работает и при погашенном экране.
 * Когда ролик идёт на телевизоре, телефон готовит голос, а телевизор им говорит.
 */
object Dubber {
    private var job: DubJob? = null
    private var away: AwayPlayer? = null

    /** Новости для приложения: готов ли голос, насколько он быстрый, не сломался ли. */
    var news: ((Map<String, Any?>) -> Unit)? = null

    /** Готовые фразы, которые прозвучат на телевизоре. */
    var pieces: ((Map<String, Any?>) -> Unit)? = null

    /** Плеер службы. `null` — служба закрыта, и голос замолкает вместе с ней. */
    var player: Player? = null
        set(value) {
            if (value !== field && away == null) stop()
            field = value
        }

    /** Запас для телевизора больше: дорога к нему медленная, и телефон могут ненадолго свернуть. */
    private const val FAR = 240_000L

    fun start(id: String, folder: String, speaker: Int, phrases: List<Phrase>, isAway: Boolean): Boolean {
        val choice = VoiceChoice(folder, speaker)
        if (isAway) {
            stop()
            val there = AwayPlayer(id).also { away = it }
            return begin(DubJob(id, Script(phrases, FAR), there, choice, { pieces?.invoke(it) }) { news?.invoke(it) })
        }
        val here = HerePlayer(player ?: return false)
        stop()
        return begin(DubJob(id, Script(phrases), here, choice, null) { news?.invoke(it) })
    }

    /** Телевизор: голос для этого ролика пришлёт телефон. */
    fun listen(id: String): Boolean {
        val here = HerePlayer(player ?: return false)
        stop()
        return begin(DubJob(id, Script(emptyList(), FAR), here, null, null) { news?.invoke(it) })
    }

    private fun begin(next: DubJob): Boolean {
        job = next
        next.start()
        return true
    }

    /** `false` — этот ролик уже никто не озвучивает. */
    fun give(id: String, index: Int, at: Long, end: Long, sound: ByteArray): Boolean {
        val job = job?.takeIf { it.id == id } ?: return false
        job.give(index, at, end, sound)
        return true
    }

    /** Телевизор рассказал, где сейчас ролик. */
    fun follow(id: String, position: Long, isPlaying: Boolean) {
        away?.takeIf { it.id == id }?.tell(position, isPlaying)
    }

    /** Готов перевод ещё нескольких фраз. */
    fun add(id: String, places: List<Int>, texts: List<String>) {
        job?.takeIf { it.id == id }?.let { job -> places.zip(texts).forEach { (place, text) -> job.script.tell(place, text) } }
    }

    /** У каждого человека в ролике свой голос. */
    fun cast(id: String, places: List<Int>, voices: List<Int>, isWhole: Boolean) {
        job?.takeIf { it.id == id }?.cast(places.zip(voices).toMap(), isWhole)
    }

    /** Дальше в ролике услышаны ещё фразы. */
    fun more(id: String, phrases: List<Phrase>) {
        job?.takeIf { it.id == id }?.script?.more(phrases)
    }

    fun stop() {
        job?.stop()
        job = null
        away = null
    }
}
