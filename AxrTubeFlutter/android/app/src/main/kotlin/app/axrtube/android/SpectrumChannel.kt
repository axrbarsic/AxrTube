package app.axrtube.android

import android.view.Choreographer
import io.flutter.plugin.common.EventChannel

/** Отдаёт эффекту громкость полос на каждый кадр. Пока эффект не смотрят, ничего не считает. */
class SpectrumChannel : EventChannel.StreamHandler, Choreographer.FrameCallback {
    private var sink: EventChannel.EventSink? = null
    private var spectrum: Spectrum? = null
    private var rate = 0
    private val samples = FloatArray(Spectrum.SIZE)
    private var last = -1L

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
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
        if (!SoundTap.read(now, samples)) return
        if (rate != SoundTap.rate) {
            rate = SoundTap.rate
            spectrum = Spectrum(rate)
        }
        spectrum?.let { sink.success(it.bands(samples)) }
    }
}
