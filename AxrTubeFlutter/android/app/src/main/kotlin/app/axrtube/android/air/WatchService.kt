package app.axrtube.android.air

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import app.axrtube.android.SecretStore

/**
 * Держит сторожа, пока AxrTube на телевизоре закрыт. Только до Android 9 (Fire OS 7) включительно:
 * дальше система не даёт открывать приложение из фона.
 */
class WatchService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        startForeground(4, notification())
        val key = SecretStore(this).read(KEY)
        Watchman.guard(this, key)
        if (key == null) stopSelf()
        return if (key == null) START_NOT_STICKY else START_STICKY
    }

    override fun onDestroy() {
        Watchman.guard(this, null)
        super.onDestroy()
    }

    private fun notification(): Notification {
        if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java)
                .createNotificationChannel(NotificationChannel(CHANNEL, "Связь с телефоном", NotificationManager.IMPORTANCE_MIN))
        }
        return NotificationCompat.Builder(this, CHANNEL)
            .setSmallIcon(android.R.drawable.stat_sys_data_bluetooth)
            .setContentTitle("AxrTube ждёт телефон")
            .setPriority(NotificationCompat.PRIORITY_MIN)
            .build()
    }

    /** Телевизор включили или приложение обновили. */
    class Morning : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action in setOf(Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED)) start(context)
        }
    }

    companion object {
        private const val CHANNEL = "watch"
        private const val KEY = "airKey"

        /** `null` — из аккаунта вышли, сторожить нечего. */
        fun keep(context: Context, key: String?) {
            if (Build.VERSION.SDK_INT > 28) return
            SecretStore(context).write(KEY, key)
            if (key == null) context.stopService(Intent(context, WatchService::class.java)) else start(context)
        }

        private fun start(context: Context) {
            if (Build.VERSION.SDK_INT > 28 || SecretStore(context).read(KEY) == null) return
            runCatching { androidx.core.content.ContextCompat.startForegroundService(context, Intent(context, WatchService::class.java)) }
        }
    }
}
