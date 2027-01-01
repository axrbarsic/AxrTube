package app.axrtube.android.tale

import android.app.Activity
import android.content.ContentValues
import android.content.Intent
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.view.textclassifier.TextClassificationManager
import android.view.textclassifier.TextLanguage
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/** «Текст в видео»: язык текста, озвучка в файл и сборка квадратного видео. */
class TaleChannel(private val activity: Activity, messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, "axrtube/tale").also { it.setMethodCallHandler(this) }
    private val main = Handler(Looper.getMainLooper())

    private var voice: TaleVoice? = null

    @Volatile private var isGoing = false

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "stop" -> {
                isGoing = false
                result.success(null)
            }
            "watch" -> {
                watch(File(call.arguments as String))
                result.success(null)
            }
            else -> {
                if (call.method == "film" || call.method == "join") isGoing = true
                work.execute {
                    val answer = runCatching { obey(call) }
                    main.post {
                        answer.onSuccess { if (it == Unknown) result.notImplemented() else result.success(it) }
                            .onFailure { result.error("tale", it.message ?: it.javaClass.simpleName, null) }
                    }
                }
            }
        }
    }

    private object Unknown

    private fun obey(call: MethodCall): Any? {
        fun <T> asked(name: String): T = call.argument<T>(name)!!
        when (call.method) {
            "language" -> return language(call.arguments as String)
            "open" -> {
                finish()
                return TaleVoice(asked("folder"), asked("speaker"), File(asked<String>("sound")), asked<Number>("from").toLong()).also { voice = it }.rate
            }
            "say" -> return voice?.say(asked("text"), asked("language"), asked<Double>("speed").toFloat(), asked("steps"), asked("pause"), asked("speaker"))
            "close" -> finish()
            "film" -> return film(call)
            "join" -> return join(call)
            "keep" -> keep(File(call.arguments as String))
            else -> return Unknown
        }
        return null
    }

    private fun finish() {
        voice?.close()
        voice = null
    }

    /** Старые телефоны языка не узнают: тогда догадается экран по буквам. */
    private fun language(text: String): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return null
        val classifier = activity.getSystemService(TextClassificationManager::class.java).textClassifier
        val found = classifier.detectLanguage(TextLanguage.Request.Builder(text).build())
        if (found.localeHypothesisCount == 0) return null
        return found.getLocale(0).takeIf { found.getConfidenceScore(it) >= .5f }?.language
    }

    private fun film(call: MethodCall): Boolean {
        val times = call.argument<List<Int>>("times")!!
        val joined = call.argument<List<Int>>("joined")!!.toHashSet()
        val starts = call.argument<List<Int>>("starts")!!.toHashSet()
        val words = call.argument<List<String>>("texts")!!.mapIndexed { index, text ->
            FilmWord(text, times[index], index in joined, index in starts)
        }
        val film = TaleFilm(File(call.argument<String>("sound")!!), call.argument<Int>("rate")!!, words, File(call.argument<String>("out")!!))
        return film.make(call.argument<Int>("from")!!, call.argument<Int>("to")!!, { isGoing }, ::tell)
    }

    private fun join(call: MethodCall): Boolean {
        val parts = call.argument<List<String>>("parts")!!.map(::File)
        val sound = File(call.argument<String>("sound")!!)
        return TaleJoin(parts, call.argument<Int>("piece")!!, sound, call.argument<Int>("rate")!!, File(call.argument<String>("out")!!))
            .make({ isGoing }, ::tell)
    }

    private fun tell(part: Double) {
        main.post { channel.invokeMethod("part", part) }
    }

    private fun link(file: File) = FileProvider.getUriForFile(activity, "${activity.packageName}.files", file)

    private fun watch(file: File) = activity.startActivity(
        Intent(Intent.ACTION_VIEW).setDataAndType(link(file), TYPE).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION),
    )

    /** В галерею, папка «Movies/AxrTube». */
    private fun keep(file: File) {
        check(Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) { "На этом Android сохраните через «Поделиться»" }
        val shelf = activity.contentResolver
        val about = ContentValues().apply {
            put(MediaStore.Video.Media.DISPLAY_NAME, file.name)
            put(MediaStore.Video.Media.MIME_TYPE, TYPE)
            put(MediaStore.Video.Media.RELATIVE_PATH, "${Environment.DIRECTORY_MOVIES}/AxrTube")
            put(MediaStore.Video.Media.IS_PENDING, 1)
        }
        val place = checkNotNull(shelf.insert(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, about)) { "Галерея не приняла видео" }
        try {
            checkNotNull(shelf.openOutputStream(place)).use { out -> file.inputStream().use { it.copyTo(out) } }
            shelf.update(place, ContentValues().apply { put(MediaStore.Video.Media.IS_PENDING, 0) }, null, null)
        } catch (error: Exception) {
            shelf.delete(place, null, null)
            throw error
        }
    }

    fun close() {
        isGoing = false
        channel.setMethodCallHandler(null)
        work.execute(::finish)
    }

    private companion object {
        /**
         * Голос и видео по очереди: и то и другое занимает телефон целиком. Очередь одна на приложение:
         * открытое заново окно ждёт, пока прошлое отпустит файлы.
         */
        val work: ExecutorService = Executors.newSingleThreadExecutor()
        const val TYPE = "video/mp4"
    }
}
