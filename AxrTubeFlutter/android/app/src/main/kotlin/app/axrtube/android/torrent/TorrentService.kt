package app.axrtube.android.torrent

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
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import app.axrtube.android.MainActivity
import kotlin.concurrent.thread

/** Пока фильм качается, свёрнутое приложение не засыпает. Выгрузили приложение — закачка кончилась. */
class TorrentService : Service() {
    private var awake: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val type = if (Build.VERSION.SDK_INT >= 29) ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC else 0
        runCatching { ServiceCompat.startForeground(this, 4, notification(), type) }.onFailure { stopSelf() }
        if (awake == null) {
            awake = getSystemService(PowerManager::class.java).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "axrtube:torrent")
                .apply { acquire(LONGEST) }
        }
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        thread(name = "torrent-stop") { TorrentEngine.of(this).stop() }
        isOn = false
        stopSelf()
    }

    /** Android 15 даёт таким службам 6 часов в сутки. Дальше закачка идёт, только пока приложение открыто. */
    override fun onTimeout(startId: Int, fgsType: Int) = stopSelf()

    override fun onDestroy() {
        awake?.takeIf { it.isHeld }?.release()
        awake = null
        super.onDestroy()
    }

    private fun notification(): Notification {
        if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java)
                .createNotificationChannel(NotificationChannel(CHANNEL, "Торренты", NotificationManager.IMPORTANCE_LOW))
        }
        val screen = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        return NotificationCompat.Builder(this, CHANNEL)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle("Фильм качается")
            .setContentIntent(screen)
            .setOngoing(true)
            .build()
    }

    companion object {
        private const val CHANNEL = "torrents"
        private const val LONGEST = 6 * 60 * 60 * 1000L
        private var isOn = false

        /** Звать из главного потока. */
        fun set(context: Context, isNeeded: Boolean) {
            if (isNeeded == isOn) return
            isOn = isNeeded
            val service = Intent(context, TorrentService::class.java)
            // Из свёрнутого приложения система может отказать; закачка тогда идёт без службы.
            if (isNeeded) runCatching { context.startService(service) } else context.stopService(service)
        }
    }
}
