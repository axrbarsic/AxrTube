package app.axrtube.android.effects

import android.content.Context
import android.view.View
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/** Даёт Flutter место под окно эффекта. Номер эффекта приходит вместе с просьбой. */
class EffectWindows(private val stage: (Long) -> EffectStage?) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        // Эффект мог уйти раньше, чем построилось окно.
        val view = (args as? Number)?.let { stage(it.toLong())?.show(context) } ?: View(context)
        return object : PlatformView {
            override fun getView() = view
            override fun dispose() = Unit
        }
    }
}
