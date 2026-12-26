package app.axrtube.android

import android.app.ActivityManager
import android.content.Context
import android.media.AudioManager
import android.os.Handler
import android.os.Looper
import android.os.Process
import java.io.File

/**
 * Закрытие приложения насовсем. Каждый шаг пишется в файл: журнал живёт в интерфейсе, а его в эту минуту уже нет.
 * Записи попадут в журнал при следующем запуске.
 */
object Farewell {
    private const val LONGEST = 16_000L
    private val main = Handler(Looper.getMainLooper())

    /** Экраны, которые сейчас видны, и экраны внутри чужого приложения (открыты из «Поделиться»). */
    var visible = 0
    var guests = 0

    /** Приложения нет ни на экране, ни в списке запущенных. */
    fun isGone(context: Context) = visible == 0 && guests == 0 &&
        runCatching { context.getSystemService(ActivityManager::class.java).appTasks.isEmpty() }.getOrDefault(false)

    fun note(context: Context, text: String) {
        runCatching {
            val file = file(context)
            if (file.length() < LONGEST) file.appendText("${System.currentTimeMillis()} $text\n")
        }
    }

    /** Записанное с прошлого раза: время и слова. */
    fun take(context: Context): List<String> = runCatching {
        val file = file(context)
        if (!file.exists()) emptyList() else file.readLines().also { file.delete() }
    }.getOrDefault(emptyList())

    /**
     * Плеер уже выключен. Через мгновение проверяем, стало ли тихо, и завершаем процесс:
     * вместе с ним исчезнет всё, что могло бы ещё звучать. Если человек успел вернуться, не трогаем.
     */
    fun finish(context: Context) {
        main.removeCallbacksAndMessages(null)
        main.postDelayed({
            val isLoud = context.getSystemService(AudioManager::class.java).isMusicActive
            val isGone = isGone(context)
            note(context, "через секунду: ${if (isLoud) "на телефоне ещё идёт звук" else "тихо"}, ${if (isGone) "завершаю процесс" else "процесс оставляю: видно экранов $visible, чужих $guests"}")
            if (isGone) Process.killProcess(Process.myPid())
        }, 1200)
    }

    private fun file(context: Context) = File(context.filesDir, "closing.txt")
}
