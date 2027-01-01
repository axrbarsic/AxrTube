package app.axrtube.android.talk

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Команды переводчику: слушать, говорить, сохранять сказанное. */
class TalkChannel(private val activity: Activity, messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, "axrtube/talk").also { it.setMethodCallHandler(this) }
    private val main = Handler(Looper.getMainLooper())
    private val talk = Talk { news -> main.post { channel.invokeMethod("news", news) } }
    private val reciter = Reciter()

    /** Что начать, когда человек разрешит микрофон. */
    private var waiting: TalkOrder? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        fun <T> asked(name: String): T = call.argument<T>(name)!!
        fun later(answer: Boolean) {
            main.post { result.success(answer) }
        }
        when (call.method) {
            "start" -> start(
                TalkOrder(asked("folder"), asked("languages"), asked("people"), asked("patience"), asked("quiet"), asked("clean")),
            )
            "mute" -> talk.mute(call.arguments as Boolean)
            "stop" -> {
                waiting = null
                talk.stop()
            }
            "say" -> return reciter.say(asked("text"), asked("language"), asked("folder"), asked("speaker"), ::later)
            "play" -> return reciter.play(call.arguments as String, ::later)
            "keep" -> return result.success(
                runCatching { talk.keep(asked<Number>("from").toLong(), asked<Number>("to").toLong(), File(asked<String>("path"))) }.getOrDefault(false),
            )
            "hush" -> reciter.hush()
            "rest" -> reciter.rest()
            else -> return result.notImplemented()
        }
        result.success(null)
    }

    private fun start(order: TalkOrder) {
        if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) return talk.start(order)
        waiting = order
        activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), REQUEST)
    }

    /** `true`, если ответ был для нас. */
    fun answered(request: Int, answers: IntArray): Boolean {
        if (request != REQUEST) return false
        // Пока спрашивали, экран могли закрыть.
        val order = waiting ?: return true
        waiting = null
        if (answers.firstOrNull() == PackageManager.PERMISSION_GRANTED) talk.start(order) else channel.invokeMethod("news", mapOf("state" to "denied"))
        return true
    }

    fun close() {
        channel.setMethodCallHandler(null)
        talk.shutdown()
        reciter.shutdown()
    }

    private companion object {
        const val REQUEST = 4119
    }
}
