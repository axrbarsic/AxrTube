package app.axrtube.android.dub

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Команды распознаванию речи и услышанные слова. */
class EarChannel(messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, "axrtube/ears").also { it.setMethodCallHandler(this) }
    private val main = Handler(Looper.getMainLooper())
    private val ear = Ear()

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        fun asked(name: String) = call.argument<String>(name)!!
        when (call.method) {
            "language" -> ear.language(asked("path"), asked("folder")) { main.post { result.success(it) } }
            "hear" -> {
                val id = asked("id")
                ear.hear(
                    asked("path"), asked("folder"), asked("model"), asked("language"),
                    heard = { words, place ->
                        main.post { channel.invokeMethod("heard", mapOf("id" to id, "words" to words, "place" to place)) }
                    },
                    answer = { main.post { result.success(it) } },
                )
            }
            "stop" -> {
                ear.stop()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        ear.shutdown()
    }
}
