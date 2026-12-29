package app.axrtube.android.web

import android.app.Activity
import android.graphics.Color
import android.view.View
import android.view.ViewGroup
import android.webkit.WebChromeClient
import android.widget.FrameLayout
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat

/** Видео сайта на весь экран телефона: система даёт только сам вид, показать его должны мы. */
class WebFull(private val activity: Activity, private val say: (String, Any?) -> Unit) {
    private var place: FrameLayout? = null
    private var done: WebChromeClient.CustomViewCallback? = null
    private val bars get() = WindowCompat.getInsetsController(activity.window, activity.window.decorView)

    fun show(view: View, callback: WebChromeClient.CustomViewCallback) {
        if (place != null) return callback.onCustomViewHidden()
        done = callback
        place = FrameLayout(activity).also {
            it.setBackgroundColor(Color.BLACK)
            it.keepScreenOn = true
            it.addView(view, whole())
            (activity.window.decorView as ViewGroup).addView(it, whole())
        }
        bars.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        bars.hide(WindowInsetsCompat.Type.systemBars())
        say("full", true)
    }

    fun hide() {
        val place = place ?: return
        this.place = null
        place.removeAllViews()
        (place.parent as? ViewGroup)?.removeView(place)
        bars.show(WindowInsetsCompat.Type.systemBars())
        done?.onCustomViewHidden()
        done = null
        say("full", false)
    }

    private fun whole() = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
}
