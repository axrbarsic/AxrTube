package app.axrtube.android.dub

import android.content.Context
import android.content.Intent
import app.axrtube.android.air.AwakeService

/** Телефон готовит русский голос для телевизора. */
class VoiceService : AwakeService(NUMBER, "voice", "Русский голос на телевизоре", "Телевизор говорит по-русски") {
    companion object {
        private const val NUMBER = 10

        fun set(context: Context, isNeeded: Boolean) {
            val service = Intent(context, VoiceService::class.java)
            if (isNeeded) context.startForegroundService(service.putExtra(TEXT, "Перевод готовит этот телефон")) else context.stopService(service)
        }
    }
}
