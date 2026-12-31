package app.axrtube.android.dub

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.media.PlaybackParams

/** Говорит одну фразу. */
interface Mouth {
    val isOver: Boolean
    fun follow(isPlaying: Boolean, speed: Float)
    fun close()
}

/** Звучит фраза на телевизоре, а телефон только следит, началась ли она и закончилась ли. */
class Mime(private val end: Long, private val player: DubbedPlayer) : Mouth {
    override val isOver get() = player.place >= end
    override fun follow(isPlaying: Boolean, speed: Float) = Unit
    override fun close() = Unit
}

/** Проигрывает одну готовую фразу и останавливается вместе с роликом. */
class Speaker(speech: Speech, rate: Int) : Mouth {
    private val frames = speech.sound.size
    private var speed = 1f
    private var isPlaying = false
    private val track = AudioTrack.Builder()
        .setAudioAttributes(
            AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build(),
        )
        .setAudioFormat(
            AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_16BIT).setSampleRate(rate)
                .setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build(),
        )
        .setTransferMode(AudioTrack.MODE_STATIC)
        .setBufferSizeInBytes(frames * 2)
        .build()
        .apply { write(speech.sound, 0, frames) }

    override val isOver get() = track.playbackHeadPosition >= frames

    override fun follow(isPlaying: Boolean, speed: Float) {
        if (speed != this.speed) {
            runCatching { track.playbackParams = PlaybackParams().setSpeed(speed).setPitch(1f) }
            this.speed = speed
            // Смена скорости сама запускает звук.
            this.isPlaying = track.playState == AudioTrack.PLAYSTATE_PLAYING
        }
        if (isPlaying == this.isPlaying) return
        if (isPlaying) track.play() else track.pause()
        this.isPlaying = isPlaying
    }

    override fun close() = track.release()
}
