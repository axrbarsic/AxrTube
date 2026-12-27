package app.axrtube.android.film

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

/** Телевизор читает фильм с телефона: пока он идёт, телефон не засыпает, даже с погашенным экраном. */
class FilmService : Service() {
    private var awake: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val type = if (Build.VERSION.SDK_INT >= 29) ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE else 0
        val title = intent?.getStringExtra(TITLE).orEmpty()
        runCatching { ServiceCompat.startForeground(this, 3, notification(title), type) }.onFailure { stopSelf() }
        if (awake == null) {
            awake = getSystemService(PowerManager::class.java).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "axrtube:film")
                .apply { acquire(LONGEST) }
        }
        return START_NOT_STICKY
    }

    /** Приложение выгрузили: отдавать фильм больше некому. */
    override fun onTaskRemoved(rootIntent: Intent?) {
        if (Build.VERSION.SDK_INT >= 33) FilmShare.stopIfAny()
        stopSelf()
    }

    override fun onDestroy() {
        awake?.takeIf { it.isHeld }?.release()
        awake = null
        super.onDestroy()
    }

    private fun notification(title: String): Notification {
        if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java)
                .createNotificationChannel(NotificationChannel(CHANNEL, "Фильм на телевизоре", NotificationManager.IMPORTANCE_LOW))
        }
        val screen = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        return NotificationCompat.Builder(this, CHANNEL)
            .setSmallIcon(android.R.drawable.stat_sys_upload)
            .setContentTitle("Фильм идёт на телевизоре")
            .setContentText(title)
            .setContentIntent(screen)
            .setOngoing(true)
            .build()
    }

    companion object {
        private const val CHANNEL = "films"
        private const val TITLE = "title"
        private const val LONGEST = 8 * 60 * 60 * 1000L

        fun start(context: Context, title: String) {
            runCatching { context.startForegroundService(Intent(context, FilmService::class.java).putExtra(TITLE, title)) }
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, FilmService::class.java))
        }
    }
}
