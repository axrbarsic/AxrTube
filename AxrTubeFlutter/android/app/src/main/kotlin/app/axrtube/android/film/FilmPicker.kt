package app.axrtube.android.film

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.system.Os
import android.system.OsConstants
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

/** Человек выбирает фильм в системном окне. Доступ к файлу остаётся и после перезапуска, сам файл не копируется. */
class FilmPicker(private val activity: Activity) {
    private var waiting: MethodChannel.Result? = null

    fun pick(result: MethodChannel.Result) {
        waiting?.success(null)
        waiting = result
        // Скачанное торрентом система часто не узнаёт и зовёт просто файлом.
        val request = Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*")
            .putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("video/*", "application/octet-stream", "application/x-matroska", "application/x-bittorrent"))
        @Suppress("DEPRECATION")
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
        val result = waiting ?: return true
        waiting = null
        val film = data?.data
        if (code != Activity.RESULT_OK || film == null) return true.also { result.success(null) }
        runCatching { activity.contentResolver.takePersistableUriPermission(film, Intent.FLAG_GRANT_READ_URI_PERMISSION) }
        val main = Handler(Looper.getMainLooper())
        thread(name = "film-about") {
            val about = runCatching { about(film) }
            main.post {
                about.onSuccess(result::success).onFailure { result.error("no_film", it.message ?: "Файл не открылся", null) }
            }
        }
        return true
    }

    private fun about(film: Uri): Map<String, Any?> {
        val files = activity.contentResolver
        val name = files.query(film, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { if (it.moveToFirst()) it.getString(0) else null } ?: film.lastPathSegment.orEmpty()
        val size = files.openFileDescriptor(film, "r")!!.use { file ->
            // Файл из облака читается только подряд: ни перемотать, ни отдать телевизору.
            runCatching { Os.lseek(file.fileDescriptor, 0, OsConstants.SEEK_CUR) }
                .onFailure { error("Файл лежит в облаке. Сначала скачайте его на телефон") }
            file.statSize
        }
        return mapOf("uri" to "$film", "name" to name, "size" to size, "duration" to duration(film))
    }

    /** Длину знает не всякий файл: её потом скажет плеер. */
    private fun duration(film: Uri): Int? {
        val reader = MediaMetadataRetriever()
        return try {
            reader.setDataSource(activity, film)
            reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toIntOrNull()
        } catch (_: RuntimeException) {
            null
        } finally {
            runCatching { reader.release() }
        }
    }

    private companion object {
        const val REQUEST = 4108
    }
}
