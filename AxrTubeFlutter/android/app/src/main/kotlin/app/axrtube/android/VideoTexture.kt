package app.axrtube.android

import androidx.media3.common.Player
import io.flutter.embedding.engine.renderer.FlutterRenderer
import io.flutter.embedding.engine.renderer.FlutterUiDisplayListener
import io.flutter.view.TextureRegistry

/**
 * Картинка ролика внутри экрана Flutter. Без неё плеер играет только звук.
 *
 * Поверхность просим только после первого кадра. Способ рисования Flutter выбирает в своём потоке, и если попросить
 * раньше, движок обрывает всё приложение. Так оно и падало, когда его открывали сразу после закрытия.
 */
class VideoTexture(private val renderer: FlutterRenderer, private val ready: () -> Unit) :
    TextureRegistry.SurfaceProducer.Callback, FlutterUiDisplayListener {
    private var producer: TextureRegistry.SurfaceProducer? = null
    private var player: Player? = null
    private var size: Pair<Int, Int>? = null

    /** Номер картинки для экрана; `null`, пока её ещё нет. */
    val id: Long? get() = producer?.id()

    /** Звать, когда всё готово к ответу: если экран уже показан, [ready] придёт сразу. */
    fun start() = renderer.addIsDisplayingFlutterUiListener(this)

    override fun onFlutterUiDisplayed() {
        if (producer != null) return
        producer = renderer.createSurfaceProducer().also { made ->
            made.setCallback(this)
            size?.let { made.setSize(it.first, it.second) }
            player?.setVideoSurface(made.surface)
        }
        ready()
    }

    override fun onFlutterUiNoLongerDisplayed() = Unit

    fun attach(player: Player) {
        this.player = player
        producer?.let { player.setVideoSurface(it.surface) }
    }

    fun resize(width: Int, height: Int) {
        if (width <= 0 || height <= 0) return
        size = width to height
        producer?.setSize(width, height)
    }

    /** Приложение вернулось на экран: прежней поверхности уже нет. */
    override fun onSurfaceAvailable() {
        producer?.let { player?.setVideoSurface(it.surface) }
    }

    override fun onSurfaceCleanup() {
        player?.clearVideoSurface()
    }

    fun release() {
        renderer.removeIsDisplayingFlutterUiListener(this)
        player?.clearVideoSurface()
        player = null
        producer?.release()
        producer = null
    }
}
