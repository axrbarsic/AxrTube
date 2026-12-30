package app.axrtube.android.effects

import android.app.Activity
import android.app.UiModeManager
import android.content.Context
import android.content.res.Configuration
import android.view.SurfaceView
import android.view.ViewGroup

/**
 * Место под прозрачным экраном Flutter. На телевизоре эффект занимает весь экран, и вставлять его картинкой нельзя:
 * слабый видеочип собирал бы каждый кадр дважды. Здесь кадр идёт на экран сам, а Flutter тем временем отдыхает.
 */
class UnderScreen(private val activity: Activity) {
    fun put(view: SurfaceView) {
        val root = activity.findViewById<ViewGroup>(android.R.id.content) ?: return
        root.addView(view, 0, ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
    }

    companion object {
        fun isTv(context: Context) = context.getSystemService(UiModeManager::class.java).currentModeType == Configuration.UI_MODE_TYPE_TELEVISION
    }
}
