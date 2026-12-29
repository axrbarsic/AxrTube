package app.axrtube.android.parcel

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

/** Пока идёт передача, не даёт системе усыпить свёрнутое приложение. Сама ничего не передаёт. */
class ParcelService : Service() {
    private var awake: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val type = if (Build.VERSION.SDK_INT >= 29) ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC else 0
        val title = intent?.getStringExtra(TITLE) ?: "Передаю файлы"
        runCatching { ServiceCompat.startForeground(this, 9, notification(title), type) }.onFailure { stopSelf() }
        if (awake == null) {
            awake = getSystemService(PowerManager::class.java).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "axrtube:parcel")
                .apply { acquire(LONGEST) }
        }
        return START_NOT_STICKY
    }

    /** Приложение убрали: без него передача не идёт, а начатое продолжится при следующем запуске. */
    override fun onTaskRemoved(rootIntent: Intent?) {
        ParcelDesk.of(this).leave()
        isOn = false
        stopSelf()
    }

    override fun onTimeout(startId: Int, fgsType: Int) = stopSelf()

    override fun onDestroy() {
        awake?.takeIf { it.isHeld }?.release()
        awake = null
        super.onDestroy()
    }

    private fun notification(title: String): Notification {
        if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java)
                .createNotificationChannel(NotificationChannel(CHANNEL, "Передача файлов", NotificationManager.IMPORTANCE_LOW))
        }
        val screen = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        return NotificationCompat.Builder(this, CHANNEL)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle(title)
            .setContentIntent(screen)
            .setOngoing(true)
            .build()
    }

    companion object {
        private const val CHANNEL = "parcels"
        private const val TITLE = "title"
        private const val LONGEST = 6 * 60 * 60 * 1000L
        private var isOn = false

        /** Звать из главного потока; `null` — ничего не идёт. */
        fun set(context: Context, title: String?) {
            if ((title != null) == isOn) return
            isOn = title != null
            val service = Intent(context, ParcelService::class.java).putExtra(TITLE, title)
            // Из свёрнутого приложения система может отказать; передача тогда идёт без службы.
            if (isOn) runCatching { context.startService(service) } else context.stopService(service)
        }
    }
}
