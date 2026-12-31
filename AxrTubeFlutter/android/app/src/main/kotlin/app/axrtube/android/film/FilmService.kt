package app.axrtube.android.film

import android.content.Context
import android.content.Intent
import android.os.Build
import app.axrtube.android.air.AwakeService

/** Телевизор читает фильм с телефона. */
class FilmService : AwakeService(3, "films", "Фильм на телевизоре", "Фильм идёт на телевизоре") {
    /** Отдавать фильм больше некому. */
    override fun onTaskRemoved(rootIntent: Intent?) {
        if (Build.VERSION.SDK_INT >= 33) FilmShare.stopIfAny()
        super.onTaskRemoved(rootIntent)
    }

    companion object {
        fun start(context: Context, title: String) {
            runCatching { context.startForegroundService(Intent(context, FilmService::class.java).putExtra(TEXT, title)) }
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, FilmService::class.java))
        }
    }
}
