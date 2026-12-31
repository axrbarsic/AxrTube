package app.axrtube.android.air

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

/** Телефон работает для телевизора: пока идёт ролик, он не засыпает, даже с погашенным экраном. */
abstract class AwakeService(private val number: Int, private val channel: String, private val about: String, private val title: String) :
    Service() {
    private var awake: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val type = if (Build.VERSION.SDK_INT >= 29) ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE else 0
        val text = intent?.getStringExtra(TEXT).orEmpty()
        runCatching { ServiceCompat.startForeground(this, number, notification(text), type) }.onFailure { stopSelf() }
        if (awake == null) {
            awake = getSystemService(PowerManager::class.java).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "axrtube:$channel")
                .apply { acquire(LONGEST) }
        }
        return START_NOT_STICKY
    }

    /** Приложение выгрузили: работать для телевизора больше некому. */
    override fun onTaskRemoved(rootIntent: Intent?) = stopSelf()

    override fun onDestroy() {
        awake?.takeIf { it.isHeld }?.release()
        awake = null
        super.onDestroy()
    }

    private fun notification(text: String): Notification {
        if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java)
                .createNotificationChannel(NotificationChannel(channel, about, NotificationManager.IMPORTANCE_LOW))
        }
        val screen = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        return NotificationCompat.Builder(this, channel)
            .setSmallIcon(android.R.drawable.stat_sys_upload)
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(screen)
            .setOngoing(true)
            .build()
    }

    companion object {
        const val TEXT = "text"
        private const val LONGEST = 8 * 60 * 60 * 1000L
    }
}
