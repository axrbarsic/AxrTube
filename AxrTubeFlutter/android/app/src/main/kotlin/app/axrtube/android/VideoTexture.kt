package app.axrtube.android

import androidx.media3.common.Player
import io.flutter.view.TextureRegistry

/** Картинка ролика внутри экрана Flutter. Без неё плеер играет только звук. */
class VideoTexture(textures: TextureRegistry) : TextureRegistry.SurfaceProducer.Callback {
    private val producer = textures.createSurfaceProducer().also { it.setCallback(this) }
    private var player: Player? = null

    val id: Long get() = producer.id()

    fun attach(player: Player) {
        this.player = player
        player.setVideoSurface(producer.surface)
    }

    fun resize(width: Int, height: Int) {
        if (width > 0 && height > 0) producer.setSize(width, height)
    }

    /** Приложение вернулось на экран: прежней поверхности уже нет. */
    override fun onSurfaceAvailable() {
        player?.setVideoSurface(producer.surface)
    }

    override fun onSurfaceCleanup() {
        player?.clearVideoSurface()
    }

    fun release() {
        player?.clearVideoSurface()
        player = null
        producer.release()
    }
}
