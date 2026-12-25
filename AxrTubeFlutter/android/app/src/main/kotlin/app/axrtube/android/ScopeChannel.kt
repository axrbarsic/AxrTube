package app.axrtube.android

import android.view.Choreographer
import app.axrtube.android.effects.SoundEar
import io.flutter.plugin.common.EventChannel

/**
 * Отдаёт «Лучу» на каждый кадр столбики громкости и вслед за ними форму волны.
 * Пока его не смотрят, ничего не считает.
 */
class ScopeChannel : EventChannel.StreamHandler, Choreographer.FrameCallback {
    private var sink: EventChannel.EventSink? = null
    private var ear = SoundEar(SoundTap)
    private var last = -1L

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
        ear = SoundEar(SoundTap)
        last = -1
        Choreographer.getInstance().postFrameCallback(this)
    }

    override fun onCancel(arguments: Any?) {
        sink = null
        Choreographer.getInstance().removeFrameCallback(this)
    }

    override fun doFrame(frameTimeNanos: Long) {
        val sink = sink ?: return
        Choreographer.getInstance().postFrameCallback(this)
        val now = SoundTap.heard?.invoke() ?: return
        if (now == last) return // пауза
        last = now
        val heard = ear.listen(now)
        if (heard.bars.isNotEmpty()) sink.success(heard.bars + heard.wave)
    }
}
