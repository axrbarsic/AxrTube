package app.axrtube.android.parcel

import android.app.Activity
import android.app.DownloadManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import androidx.core.content.IntentCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Передача файлов для экрана: просьбы, новости и системные окна выбора. */
class ParcelChannel(private val activity: Activity, messenger: BinaryMessenger) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    // Телевизору курьер не нужен, пока о нём не попросят.
    private val desk by lazy { ParcelDesk.of(activity) }
    private var screen: ((Map<String, Any?>) -> Unit)? = null

    init {
        MethodChannel(messenger, "axrtube/parcels").setMethodCallHandler(this)
        EventChannel(messenger, "axrtube/parcels/news").setStreamHandler(this)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        close()
        screen = events::success
        desk.enter(screen!!)
    }

    override fun onCancel(arguments: Any?) = close()

    fun close() {
        screen?.let { desk.leave(it) }
        screen = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val text = call.arguments as? String
        when (call.method) {
            "start" -> desk.start(text)
            "wake" -> desk.wake()
            "pick" -> if (!pick(text)) return result.error("pick", "На телефоне нет приложения для файлов", null)
            "clear" -> desk.clear()
            "send" -> if (!desk.send(text)) return result.error("send", "Этого устройства уже нет рядом", null)
            "answer" -> desk.answer(call.arguments == true)
            "retry" -> desk.retry(text.orEmpty())
            "forget" -> desk.forget(text.orEmpty())
            "show", "open" -> {
                val places = desk.places(text.orEmpty())
                val first = places.firstOrNull() ?: return result.error("show", "Этого файла здесь больше нет", null)
                val isShown = call.method == "open" && places.size == 1 && first.isFile && open(first)
                if (!isShown) show(if (first.isDirectory && places.size == 1) first else first.parentFile!!)
            }
            "folder" -> show(desk.target.apply { mkdirs() })
            "chime" -> desk.chime(text.orEmpty())
            else -> return result.notImplemented()
        }
        result.success(null)
    }

    private fun pick(what: String?): Boolean {
        val request = when {
            what == "folder" -> Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
            what == "photos" && Build.VERSION.SDK_INT >= 33 ->
                Intent(MediaStore.ACTION_PICK_IMAGES).putExtra(MediaStore.EXTRA_PICK_IMAGES_MAX, MediaStore.getPickImagesMaxLimit())
            else -> Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*").putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                .apply { if (what == "photos") putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("image/*", "video/*")) }
        }
        @Suppress("DEPRECATION")
        return runCatching { activity.startActivityForResult(request, REQUEST) }.isSuccess
    }

    /** `true`, если ответ был для нас. */
    fun answer(request: Int, code: Int, data: Intent?): Boolean {
        if (request != REQUEST) return false
        if (code == Activity.RESULT_OK && data != null) desk.offer(all(data) ?: listOfNotNull(data.data))
        return true
    }

    /** Файлы из «Поделиться»; `false` — их там нет. */
    fun receive(intent: Intent?): Boolean {
        val files = when (intent?.action) {
            Intent.ACTION_SEND -> listOfNotNull(IntentCompat.getParcelableExtra(intent, Intent.EXTRA_STREAM, Uri::class.java))
            Intent.ACTION_SEND_MULTIPLE -> IntentCompat.getParcelableArrayListExtra(intent, Intent.EXTRA_STREAM, Uri::class.java).orEmpty()
            else -> return false
        }
        // Чужому приложению незачем подсовывать нам наши же внутренние файлы.
        val safe = files.filter { it.scheme == "content" && it.authority != "${activity.packageName}.files" }
        if (safe.isEmpty()) return false
        desk.offer(safe)
        return true
    }

    private fun all(data: Intent) = data.clipData?.let { clip -> List(clip.itemCount) { clip.getItemAt(it).uri }.filterNotNull() }?.ifEmpty { null }

    /** Открыть файл в подходящем приложении; `false` — такого нет. */
    private fun open(file: File): Boolean = runCatching {
        val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.files", file)
        val kind = MimeTypeMap.getSingleton().getMimeTypeFromExtension(file.extension.lowercase()) ?: "*/*"
        activity.startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri, kind).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
    }.isSuccess

    /** Папка с принятым в «Файлах»; если их нет — список загрузок. */
    private fun show(folder: File) {
        val inside = folder.path.removePrefix(Environment.getExternalStorageDirectory().path).trimStart('/')
        val place = DocumentsContract.buildDocumentUri("com.android.externalstorage.documents", "primary:$inside")
        try {
            activity.startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(place, DocumentsContract.Document.MIME_TYPE_DIR))
        } catch (_: ActivityNotFoundException) {
            runCatching { activity.startActivity(Intent(DownloadManager.ACTION_VIEW_DOWNLOADS)) }
        }
    }

    private companion object {
        const val REQUEST = 4109
    }
}
