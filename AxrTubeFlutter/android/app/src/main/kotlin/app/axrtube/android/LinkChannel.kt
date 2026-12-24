package app.axrtube.android

import android.content.Intent
import io.flutter.plugin.common.EventChannel

/** Ссылки из «Поделиться» других приложений. */
class LinkChannel : EventChannel.StreamHandler {
    private var sink: EventChannel.EventSink? = null
    private var waiting: String? = null

    fun receive(intent: Intent?) {
        if (intent?.action != Intent.ACTION_SEND) return
        val text = intent.getStringExtra(Intent.EXTRA_TEXT) ?: return
        // Экран ещё может загружаться: тогда ссылка его дождётся.
        sink?.success(text) ?: run { waiting = text }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
        waiting?.let(events::success)
        waiting = null
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }
}
