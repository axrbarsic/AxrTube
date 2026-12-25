package app.axrtube.android

import android.app.Activity
import android.app.PictureInPictureParams
import android.os.Build
import android.util.Rational
import io.flutter.plugin.common.EventChannel

/** «Картинка в картинке»: видео остаётся в окошке, когда человек уходит из приложения. */
class FloatingWindow(private val activity: Activity) : EventChannel.StreamHandler {
    private var sink: EventChannel.EventSink? = null

    /** Отношение сторон видео; `null` — окошко сейчас не нужно. */
    private var aspect: Double? = null

    fun allow(aspect: Double?) {
        this.aspect = aspect
        // С Android 12 система сворачивает в окошко сама, плавно и по жесту «домой».
        if (Build.VERSION.SDK_INT >= 31) runCatching { activity.setPictureInPictureParams(params(aspect)) }
    }

    /** До Android 12 об уходе из приложения надо просить самим. */
    fun leaving() {
        val aspect = aspect ?: return
        if (Build.VERSION.SDK_INT in 26..30) runCatching { activity.enterPictureInPictureMode(params(aspect)) }
    }

    /** Кнопка в плеере. `false`, если окошко сейчас невозможно. */
    fun enter(): Boolean {
        if (Build.VERSION.SDK_INT < 26 || aspect == null) return false
        return runCatching { activity.enterPictureInPictureMode(params(aspect)) }.getOrDefault(false)
    }

    fun changed(isFloating: Boolean) {
        sink?.success(isFloating)
    }

    @androidx.annotation.RequiresApi(26)
    private fun params(aspect: Double?): PictureInPictureParams {
        val builder = PictureInPictureParams.Builder()
        if (aspect != null) builder.setAspectRatio(ratio(aspect))
        if (Build.VERSION.SDK_INT >= 31) builder.setAutoEnterEnabled(aspect != null)
        return builder.build()
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    companion object {
        /** Слишком узкое или широкое окно система отвергает с ошибкой. */
        fun thousandths(aspect: Double): Int = (aspect * 1000).toInt().coerceIn(419, 2389)

        private fun ratio(aspect: Double) = Rational(thousandths(aspect), 1000)
    }
}
