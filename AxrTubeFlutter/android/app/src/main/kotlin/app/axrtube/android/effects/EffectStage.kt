package app.axrtube.android.effects

import android.content.Context
import android.opengl.GLES30
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.Process
import android.os.SystemClock
import android.util.Log
import android.view.Choreographer
import app.axrtube.android.effects.code.CodeShelf
import android.view.SurfaceView
import java.util.concurrent.CountDownLatch
import java.util.concurrent.FutureTask
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

/**
 * Место одного эффекта на экране. Кадры просит сам экран прямо у потока видеочипа:
 * ни интерфейс не ждёт эффект, ни эффект — интерфейс. Все открытые методы вызывать из главного потока.
 */
class EffectStage(
    context: Context,
    private val kind: EffectKind,
    files: ShaderFiles,
    code: CodeShelf,
    source: SoundSource,
    private val density: Float,
    /** Что слышно сейчас. Спрашивать из главного потока. */
    private val heard: () -> Place?,
    /** Частота экрана сейчас. */
    private val refresh: () -> Float,
    private val events: Events,
    screen: (EffectScreen.Owner) -> EffectScreen,
) : Choreographer.FrameCallback, EffectScreen.Owner {
    interface Events {
        fun failed(stage: EffectStage)
        fun measured(stage: EffectStage, rate: Int, granted: Int, scale: Float)

        /** Ролик играет, а звук до эффекта не доходит. */
        fun deaf(stage: EffectStage)

        /** Коснулись слова: туда и перемотать. */
        fun jump(stage: EffectStage, seconds: Double)
    }

    /** Чего сейчас хочет экран. */
    data class Wish(val isPlaying: Boolean = false, val isVisible: Boolean = true, val isCalm: Boolean = false, val palette: Palette = Palette.named(null))

    private val main = Handler(Looper.getMainLooper())
    private val screen = screen(this)
    private val thread = HandlerThread("axrtube-effect", Process.THREAD_PRIORITY_URGENT_DISPLAY).apply { start() }
    private val drawer = Handler(thread.looper)
    @Volatile private var isRunning = false
    private var isReady = false
    private var isGone = false
    @Volatile private var granted = 120
    private val place = PlaceClock()
    private val asking = Runnable(::ask)
    private var width = 0f
    private var height = 0f

    @Volatile private var wish = Wish()

    // Дальше всё живёт только в потоке видеочипа.
    private var window: EglWindow? = null
    private var scene: EffectScene? = null
    private val ear = SoundEar(source)
    private val state = SoundState()
    private val sharpness = Sharpness(min(min(density, if (files.isLight) Sharpness.LIGHT else kind.sharpest), learned[kind] ?: Float.MAX_VALUE))
    private var effort: Effort? = null
    private var lastFrame = 0L
    private var pixels = 0 to 0
    private var points = 0f to 0f
    private var moment = 0.0
    private var isChecked = false
    private var silence = 0.0
    private var isDeafTold = false

    val id: Long get() = screen.id

    init {
        onDrawer {
            window = EglWindow()
            effort = Effort.of(context)
            val largest = IntArray(1).also { GLES30.glGetIntegerv(GLES30.GL_MAX_TEXTURE_SIZE, it, 0) }[0]
            scene = kind.scene(SceneTools(files, code, density, min(largest, 8192)) { seconds -> main.post { if (!isGone) events.jump(this, seconds) } })
            main.post {
                isReady = true
                wake()
            }
        }
    }

    /** Окно на экране телефона; `null`, если кадры забирает Flutter. */
    fun show(context: Context): SurfaceView? = (screen as? WindowScreen)?.show(context)

    fun resize(width: Float, height: Float) {
        this.width = width
        this.height = height
        sharpness.limit(sqrt(MOST_PIXELS / max(width * height, 1f)))
        fit(sharpness.scale)
    }

    fun show(wish: Wish) {
        this.wish = wish
        wake()
    }

    fun tell(news: Map<String, Any?>) {
        onDrawer { scene?.tell(news) }
        wake()
    }

    fun release() {
        isGone = true
        rest()
        finish { main.post { screen.release() } }
    }

    /** Движок сейчас исчезнет, а с ним и поверхность: ждём поток видеочипа и отдаём её сразу. */
    fun releaseNow() {
        isGone = true
        rest()
        val done = CountDownLatch(1)
        finish { done.countDown() }
        if (!done.await(1, TimeUnit.SECONDS)) Log.w(TAG, "видеочип не успел остановиться")
        screen.release()
    }

    private fun finish(then: () -> Unit) {
        val isPosted = drawer.post {
            try {
                effort?.release()
                window?.release()
            } finally {
                window = null
                then()
                thread.quitSafely()
            }
        }
        if (!isPosted) then()
    }

    override fun surfaceReady() = fit(sharpness.scale)

    /** Поверхность сейчас исчезнет: дожидаемся, пока поток перестанет в неё рисовать. */
    override fun surfaceLeaves() {
        rest()
        val closing = FutureTask { window?.close() }
        if (!drawer.post(closing)) return
        try {
            closing.get(300, TimeUnit.MILLISECONDS)
        } catch (_: TimeoutException) {
            Log.w(TAG, "видеочип не успел отпустить окно")
        }
    }

    override fun doFrame(frameTimeNanos: Long) {
        if (!isRunning) return
        Choreographer.getInstance().postFrameCallback(this)
        guard { draw(frameTimeNanos, place.at(SystemClock.elapsedRealtime()), granted) }
    }

    /** Сверяет место ролика и частоту экрана, пока эффект движется. */
    private fun ask() {
        place.set(heard(), SystemClock.elapsedRealtime())
        granted = refresh().roundToInt().coerceAtLeast(30)
        main.postDelayed(asking, PlaceClock.EVERY)
    }

    private fun fit(scale: Float) {
        val wide = (width * scale).roundToInt()
        val high = (height * scale).roundToInt()
        if (isGone || wide < 16 || high < 16) return
        val surface = screen.fit(wide, high) ?: return
        val area = width to height
        onDrawer {
            window?.open(surface)
            pixels = wide to high
            points = area
        }
        wake()
    }

    private fun wake() {
        // В фоне рисовать нельзя, без движения — незачем.
        if (isGone || !isReady || !wish.isVisible) return rest()
        if (isRunning) return
        isRunning = true
        ask()
        onDrawer {
            lastFrame = 0
            sharpness.pause()
            Choreographer.getInstance().removeFrameCallback(this)
            Choreographer.getInstance().postFrameCallback(this)
        }
    }

    private fun rest() {
        isRunning = false
        main.removeCallbacks(asking)
    }

    private fun draw(now: Long, atMs: Long?, granted: Int) {
        val began = System.nanoTime()
        val scene = scene ?: return
        val window = window?.takeIf { it.isOpen } ?: return
        val wish = wish
        val heard = if (atMs != null && wish.isPlaying) ear.listen(atMs) else Heard.nothing
        val elapsed = if (lastFrame > 0) (now - lastFrame) / 1e9 else 0.0
        // Место в ролике идёт, а звука нет: об этом должен узнать журнал.
        silence = if (heard.bars.isNotEmpty()) 0.0 else if (atMs != null && atMs / 1000.0 > moment) silence + min(elapsed, 0.1) else silence
        if (silence > DEAF && !isDeafTold) {
            isDeafTold = true
            main.post { if (!isGone) events.deaf(this) }
        }
        if (atMs != null) moment = atMs / 1000.0
        state.advance(elapsed, heard, wish.isPlaying, wish.isCalm)
        lastFrame = now
        scene.draw(EffectFrame(state, wish.palette, wish.isCalm, pixels.first, pixels.second, points.first, points.second, moment, wish.isPlaying))
        if (!isChecked) {
            isChecked = true
            val error = GLES30.glGetError()
            if (error != GLES30.GL_NO_ERROR) throw GraphicsRefused("первый кадр: $error")
        }
        window.show()
        effort?.spent(System.nanoTime() - began, granted)

        val was = sharpness.scale
        sharpness.watch(now / 1e9, granted)?.let { rate ->
            val scale = sharpness.scale
            main.post {
                if (isGone) return@post
                events.measured(this, rate, granted, scale)
                if (scale == was) return@post
                learned[kind] = scale
                fit(scale)
            }
        }
        // Рассеялся: последний кадр остаётся на экране, заряд больше не тратится.
        if (!wish.isPlaying && scene.isSettled(state)) main.post { if (!this.wish.isPlaying) rest() }
    }

    private fun onDrawer(work: () -> Unit) {
        drawer.post { guard(work) }
    }

    /** Любой отказ видеочипа — повод показать запасной вид, а не уронить приложение. */
    private inline fun guard(work: () -> Unit) {
        try {
            work()
        } catch (problem: RuntimeException) {
            refuse(problem)
        } catch (problem: GraphicsRefused) {
            refuse(problem)
        }
    }

    private fun refuse(problem: Exception) {
        Log.e(TAG, "эффект ${kind.id} остановлен", problem)
        main.post {
            if (isGone) return@post
            rest()
            isReady = false
            events.failed(this)
        }
    }

    private companion object {
        const val TAG = "AxrTubeEffects"

        /** На весь экран это две точки экрана на точку интерфейса: движущемуся тексту больше незачем. */
        const val MOST_PIXELS = 1_600_000f

        /** Посильная чёткость каждого эффекта: в следующий раз начинаем с неё, а не с рывков. Только главный поток. */
        val learned = HashMap<EffectKind, Float>()

        /** Столько секунд без звука — уже поломка, а не задержка на старте. */
        const val DEAF = 4.0
    }
}
