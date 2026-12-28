package app.axrtube.android

import android.content.Context
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.system.Os
import java.io.File
import kotlin.concurrent.thread

/** Сколько места приложение занимает на самом деле: недокачанный фильм длинный, а на диске его ещё нет. */
object DiskUse {
    /** Меряет в стороне, отвечает в главном потоке. */
    fun measure(context: Context, answer: (Map<String, Long>) -> Unit) {
        val films = context.getExternalFilesDir(Environment.DIRECTORY_MOVIES)
        val places = listOfNotNull(
            context.dataDir, context.getExternalFilesDir(null), context.externalCacheDir, File(context.applicationInfo.sourceDir),
        )
        thread(name = "disk-use") {
            val about = mapOf("total" to places.sumOf(::of), "films" to (films?.let(::of) ?: 0L))
            Handler(Looper.getMainLooper()).post { answer(about) }
        }
    }

    fun of(place: File): Long = place.walk().filter(File::isFile).sumOf {
        runCatching { Os.lstat(it.path).st_blocks * BLOCK }.getOrDefault(0L)
    }

    private const val BLOCK = 512L
}
