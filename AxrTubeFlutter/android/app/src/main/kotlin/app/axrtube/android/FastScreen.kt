package app.axrtube.android

import android.app.Activity
import android.os.Build
import android.view.Display
import android.view.Surface
import android.view.SurfaceHolder
import android.view.Window

/**
 * Просит у экрана наибольшую частоту, какая у него есть: 90, 120, 144 Гц.
 * Многие телефоны держат приложения на 60, пока те прямо не попросят больше.
 */
class FastScreen(private val activity: Activity) : SurfaceHolder.Callback {
    @Suppress("DEPRECATION")
    private val screen: Display get() = activity.windowManager.defaultDisplay

    private val fastest: Display.Mode
        get() {
            val now = screen.mode
            return screen.supportedModes
                .filter { it.physicalWidth == now.physicalWidth && it.physicalHeight == now.physicalHeight }
                .maxByOrNull { it.refreshRate } ?: now
        }

    fun ask(window: Window) {
        val best = fastest
        window.attributes = window.attributes.apply {
            preferredDisplayModeId = best.modeId
            preferredRefreshRate = best.refreshRate
            // Android 15 сам убавляет частоту ради батареи, если от этого не отказаться.
            if (Build.VERSION.SDK_INT >= 35) isFrameRatePowerSavingsBalanced = false
        }
    }

    /** Поверхность, на которой рисует Flutter, голосует за частоту отдельно от окна. */
    fun follow(holder: SurfaceHolder) = holder.addCallback(this)

    override fun surfaceCreated(holder: SurfaceHolder) {
        if (Build.VERSION.SDK_INT < 30) return
        runCatching { holder.surface.setFrameRate(fastest.refreshRate, Surface.FRAME_RATE_COMPATIBILITY_DEFAULT) }
    }

    override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) = Unit

    override fun surfaceDestroyed(holder: SurfaceHolder) = Unit
}
