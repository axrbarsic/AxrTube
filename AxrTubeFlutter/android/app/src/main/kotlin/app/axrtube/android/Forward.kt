package app.axrtube.android

import android.content.Context
import android.content.Intent
import android.os.PowerManager

/** Телефон зовёт, а на телевизоре заставка или другой экран: будим его и выводим AxrTube вперёд. */
object Forward {
    fun come(context: Context) {
        @Suppress("DEPRECATION")
        val bright = PowerManager.SCREEN_BRIGHT_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP
        context.getSystemService(PowerManager::class.java).newWakeLock(bright, "axrtube:guest").acquire(3_000)
        if (Farewell.visible > 0) return
        val screen = Intent(context, MainActivity::class.java)
        context.startActivity(screen.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT))
    }
}
