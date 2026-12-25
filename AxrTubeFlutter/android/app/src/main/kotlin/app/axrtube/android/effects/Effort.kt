package app.axrtube.android.effects

import android.content.Context
import android.os.Build
import android.os.PerformanceHintManager
import android.os.Process
import androidx.annotation.RequiresApi

/**
 * Договор с телефоном, которым пользуются игры: сообщаем, сколько времени есть на кадр и сколько ушло,
 * а он поднимает частоту процессора и видеочипа ровно настолько, чтобы успевать.
 */
@RequiresApi(31)
class Effort private constructor(private val session: PerformanceHintManager.Session, private var target: Long) {
    fun spent(nanos: Long, granted: Int) {
        val wanted = budget(granted)
        if (wanted != target) {
            target = wanted
            session.updateTargetWorkDuration(wanted)
        }
        if (nanos > 0) session.reportActualWorkDuration(nanos)
    }

    fun release() = session.close()

    companion object {
        /** Для текущего потока; `null`, если телефон так не умеет. */
        fun of(context: Context): Effort? {
            if (Build.VERSION.SDK_INT < 31) return null
            return runCatching {
                val target = budget(120)
                context.getSystemService(PerformanceHintManager::class.java)
                    ?.createHintSession(intArrayOf(Process.myTid()), target)?.let { Effort(it, target) }
            }.getOrNull()
        }

        private fun budget(granted: Int) = 1_000_000_000L / granted.coerceIn(30, 240)
    }
}
