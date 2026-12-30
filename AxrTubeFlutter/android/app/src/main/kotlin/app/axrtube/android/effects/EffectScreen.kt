package app.axrtube.android.effects

import android.content.Context
import android.os.Build
import android.view.Surface
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.ViewGroup
import app.axrtube.android.FastScreen
import io.flutter.view.TextureRegistry

/** Куда эффект отдаёт готовые кадры. Все вызовы из главного потока. */
interface EffectScreen {
    interface Owner {
        /** Поверхность появилась или сменила размер: её пора взять через [fit]. */
        fun surfaceReady()

        /** Поверхность сейчас исчезнет. */
        fun surfaceLeaves()
    }

    val id: Long

    /** Поверхность нужного размера; `null`, если её ещё нет и о ней скажет [Owner.surfaceReady]. */
    fun fit(width: Int, height: Int): Surface?
    fun release()
}

/** Кадры забирает Flutter и вставляет в свой экран: для небольших окошек среди других частей. */
class TextureScreen(textures: TextureRegistry, private val owner: EffectScreen.Owner) :
    EffectScreen, TextureRegistry.SurfaceProducer.Callback {
    private val producer = textures.createSurfaceProducer().also { it.setCallback(this) }

    override val id get() = producer.id()

    override fun fit(width: Int, height: Int): Surface? {
        producer.setSize(width, height)
        return producer.surface
    }

    override fun release() = producer.release()
    override fun onSurfaceAvailable() = owner.surfaceReady()
    override fun onSurfaceCleanup() = owner.surfaceLeaves()
}

/**
 * Кадры идут прямо на экран телефона, в обход Flutter: так выводят картинку игры и видео.
 * Flutter не ждёт видеочип и не собирает заново весь экран ради каждого кадра.
 */
class WindowScreen(override val id: Long, private val fast: FastScreen, private val owner: EffectScreen.Owner, private val isUnder: Boolean = false) :
    EffectScreen, SurfaceHolder.Callback {
    private var view: SurfaceView? = null
    private var wanted = 0 to 0
    private var actual = 0 to 0

    fun show(context: Context): SurfaceView = SurfaceView(context).also {
        view = it
        fast.follow(it.holder)
        it.holder.addCallback(this)
    }

    /** Меньшую картинку до размера экрана растягивает сам экран, видеочип на это не тратится. */
    override fun fit(width: Int, height: Int): Surface? {
        val holder = view?.holder ?: return null
        val size = width to height
        if (wanted != size) {
            wanted = size
            holder.setFixedSize(width, height)
        }
        return holder.surface.takeIf { actual == size && it.isValid }
    }

    override fun surfaceCreated(holder: SurfaceHolder) = Unit

    override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
        actual = width to height
        owner.surfaceReady()
    }

    override fun surfaceDestroyed(holder: SurfaceHolder) {
        actual = 0 to 0
        owner.surfaceLeaves()
    }

    override fun release() {
        view?.holder?.removeCallback(this)
        // Окно под экраном Flutter убирать больше некому.
        view?.let { gone -> (gone.parent as? ViewGroup)?.takeIf { isUnder }?.removeView(gone) }
        view = null
    }

    companion object {
        /** До Android 10 такое окно внутри Flutter само стоит дорого. */
        val isPossible get() = Build.VERSION.SDK_INT >= 29
    }
}
