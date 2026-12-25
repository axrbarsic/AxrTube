package app.axrtube.android

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat

/** Пока идёт закачка, не даёт системе усыпить свёрнутое приложение. Сама ничего не качает. */
class DownloadService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val type = if (Build.VERSION.SDK_INT >= 29) ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC else 0
        // Приложение успели свернуть: система откажет, и служба не нужна.
        runCatching { ServiceCompat.startForeground(this, 2, notification(), type) }.onFailure { stopSelf() }
        return START_NOT_STICKY
    }

    /** Качает само приложение: без него служба только висела бы в шторке. */
    override fun onTaskRemoved(rootIntent: Intent?) = stopSelf()

    /** Android 15 даёт таким службам 6 часов в сутки. Дальше закачка идёт, только пока приложение открыто. */
    override fun onTimeout(startId: Int, fgsType: Int) = stopSelf()

    private fun notification(): Notification {
        if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java)
                .createNotificationChannel(NotificationChannel(CHANNEL, "Закачка", NotificationManager.IMPORTANCE_LOW))
        }
        val screen = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        return NotificationCompat.Builder(this, CHANNEL)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle("Скачиваю звук")
            .setContentIntent(screen)
            .setOngoing(true)
            .build()
    }

    companion object {
        private const val CHANNEL = "downloads"

        fun set(context: Context, isNeeded: Boolean) {
            val service = Intent(context, DownloadService::class.java)
            if (!isNeeded) {
                context.stopService(service)
                return
            }
            // Из свёрнутого приложения система может отказать; закачка тогда идёт без службы.
            runCatching { context.startService(service) }
        }
    }
}
