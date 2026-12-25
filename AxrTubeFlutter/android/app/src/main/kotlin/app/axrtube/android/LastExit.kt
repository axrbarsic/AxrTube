package app.axrtube.android

import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.os.Build

/** Чем кончились прошлые запуски. Обычное закрытие сбоем не считается. */
object LastExit {
    /** Столько последних запусков просматриваем: сбой мог случиться не в самый последний раз. */
    private const val DEPTH = 16

    /** Сбои, случившиеся после [seen], старые первыми. */
    fun read(context: Context, seen: Long): List<Map<String, Any>> {
        if (Build.VERSION.SDK_INT < 30) return emptyList()
        return context.getSystemService(ActivityManager::class.java)
            .getHistoricalProcessExitReasons(null, 0, DEPTH)
            .filter { it.timestamp > seen }
            .mapNotNull { exit ->
                val reason = named(exit.reason) ?: return@mapNotNull null
                val words = listOfNotNull(reason, exit.description).joinToString(": ")
                mapOf("at" to exit.timestamp, "reason" to listOfNotNull(words, trace(exit)).joinToString("\n"))
            }.reversed()
    }

    private fun named(reason: Int) = when (reason) {
        ApplicationExitInfo.REASON_CRASH -> "ошибка в приложении"
        ApplicationExitInfo.REASON_CRASH_NATIVE -> "ошибка в системной части"
        ApplicationExitInfo.REASON_ANR -> "приложение не отвечало"
        ApplicationExitInfo.REASON_LOW_MEMORY -> "не хватило памяти"
        ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE -> "слишком большой расход ресурсов"
        ApplicationExitInfo.REASON_INITIALIZATION_FAILURE -> "не удалось запуститься"
        else -> null
    }

    /** След системного сбоя Android хранит с 12-й версии, след зависания — с 11-й. */
    private fun trace(exit: ApplicationExitInfo): String? = runCatching {
        if (Build.VERSION.SDK_INT < 30) return null
        val bytes = exit.traceInputStream?.use { it.readBytes() } ?: return null
        when (exit.reason) {
            ApplicationExitInfo.REASON_CRASH_NATIVE -> Tombstone.read(bytes)
            ApplicationExitInfo.REASON_ANR -> mainThread(bytes.decodeToString())
            else -> null
        }
    }.getOrNull()

    /** Из многостраничного следа зависания нужен только главный поток. */
    private fun mainThread(text: String) =
        text.substringAfter("\"main\"", "").lineSequence().map(String::trim).filter { it.startsWith("at ") || it.startsWith("native: #") }
            .take(12).joinToString("\n").ifEmpty { null }
}
