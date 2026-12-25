package app.axrtube.android.streams

import android.content.Context
import android.os.Handler
import android.os.Looper
import app.axrtube.android.StreamStats
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/** Кэш просмотра для экранов: сколько занято, предел, очистка и следующий ролик заранее. */
class StreamChannel(private val context: Context) : MethodChannel.MethodCallHandler {
    private val screen = Handler(Looper.getMainLooper())
    private val disk = Executors.newSingleThreadExecutor()
    private val ahead = Executors.newSingleThreadExecutor()
    private val head = StreamHead(context)

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "size" -> answer(result) { StreamCache.of(context).size }
            "has" -> answer(result) { StreamCache.of(context).has(StreamKeys.video(call.arguments as String)) }
            "isWhole" -> {
                val video = StreamKeys.video(call.argument<String>("id").orEmpty())
                answer(result) { StreamCache.of(context).isWholeVideo(video, isSound = call.argument<Boolean>("sound") == true) }
            }
            "limit" -> answer(result) { StreamCache.of(context).ceiling = (call.arguments as Number).toLong() * 1024 * 1024 }
            "clear" -> {
                head.cancel()
                StreamFill.isCleared = true
                answer(result) { StreamCache.of(context).clear() }
            }
            "prepare" -> prepare(call, result)
            else -> result.notImplemented()
        }
    }

    private fun prepare(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<String>("id")
        val address = call.argument<String>("url")
        val agent = call.argument<String>("agent")
        if (id == null || address == null || agent == null) return result.error("no_url", "Нет адреса ролика", null)
        // Качество то же, что у играющего; пока оно неизвестно, среднее.
        val height = StreamStats.height.takeIf { it > 0 } ?: 720
        head.cancel()
        ahead.execute { runCatching { head.load(id, address, agent, call.argument<Boolean>("hls") == true, height) } }
        result.success(null)
    }

    private fun answer(result: MethodChannel.Result, work: () -> Any?) = disk.execute {
        val found = runCatching(work)
        screen.post {
            found.fold({ result.success(it.takeUnless { value -> value is Unit }) }, { result.error("cache", "${it.message}", null) })
        }
    }
}
