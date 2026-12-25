package app.axrtube.android

import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.os.Build

/** Чем кончился прошлый запуск. Обычное закрытие сбоем не считается. */
object LastExit {
    fun read(context: Context): Map<String, Any>? {
        if (Build.VERSION.SDK_INT < 30) return null
        val last = context.getSystemService(ActivityManager::class.java)
            .getHistoricalProcessExitReasons(null, 0, 1).firstOrNull() ?: return null
        val reason = when (last.reason) {
            ApplicationExitInfo.REASON_CRASH -> "ошибка в приложении"
            ApplicationExitInfo.REASON_CRASH_NATIVE -> "ошибка в системной части"
            ApplicationExitInfo.REASON_ANR -> "приложение не отвечало"
            ApplicationExitInfo.REASON_LOW_MEMORY -> "не хватило памяти"
            ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE -> "слишком большой расход ресурсов"
            ApplicationExitInfo.REASON_INITIALIZATION_FAILURE -> "не удалось запуститься"
            else -> return null
        }
        return mapOf("at" to last.timestamp, "reason" to listOfNotNull(reason, last.description).joinToString(": "))
    }
}
