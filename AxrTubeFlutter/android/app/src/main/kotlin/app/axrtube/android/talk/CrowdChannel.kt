package app.axrtube.android.talk

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Команды тому, кто различает людей в ролике. */
class CrowdChannel(messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, "axrtube/crowd").also { it.setMethodCallHandler(this) }
    private val main = Handler(Looper.getMainLooper())
    private val crowd = Crowd()

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isHere" -> result.success(CrowdEngine.isHere)
            "hear" -> {
                val id = call.argument<String>("id")!!
                crowd.hear(
                    call.argument("path")!!, call.argument("model")!!,
                    news = { lines, place ->
                        main.post { channel.invokeMethod("news", mapOf("id" to id, "lines" to lines, "place" to place)) }
                    },
                    answer = { main.post { result.success(it) } },
                )
            }
            "stop" -> {
                crowd.stop()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        crowd.shutdown()
    }
}
