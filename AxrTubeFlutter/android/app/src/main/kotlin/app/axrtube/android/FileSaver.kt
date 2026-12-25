package app.axrtube.android

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Сохраняет текст в файл: место выбирает человек в системном окне. */
class FileSaver(private val activity: Activity) {
    private var waiting: Pair<String, MethodChannel.Result>? = null

    fun save(call: MethodCall, result: MethodChannel.Result) {
        waiting?.second?.success(false)
        waiting = call.argument<String>("text").orEmpty() to result
        val request = Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
            .setType(call.argument<String>("type")).putExtra(Intent.EXTRA_TITLE, call.argument<String>("name"))
        try {
            activity.startActivityForResult(request, REQUEST)
        } catch (_: ActivityNotFoundException) {
            waiting = null
            result.error("no_files", "На телефоне нет приложения для файлов", null)
        }
    }

    /** `true`, если ответ был для нас. */
    fun answer(request: Int, code: Int, data: Intent?): Boolean {
        if (request != REQUEST) return false
        val (text, result) = waiting ?: return true
        waiting = null
        val place = data?.data
        // Человек передумал.
        if (code != Activity.RESULT_OK || place == null) return true.also { result.success(false) }
        runCatching { activity.contentResolver.openOutputStream(place, "wt")!!.use { it.write(text.toByteArray()) } }
            .onSuccess { result.success(true) }
            .onFailure { result.error("not_saved", it.message, null) }
        return true
    }

    private companion object {
        const val REQUEST = 4107
    }
}
