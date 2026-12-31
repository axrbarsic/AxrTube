package app.axrtube.android.dub

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.Executors

/** Команды русскому голосу и новости от него. */
class DubChannel(messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, "axrtube/dub").also { it.setMethodCallHandler(this) }
    private val work = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    init {
        Dubber.news = { channel.invokeMethod("news", it) }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> {
                val texts = call.argument<List<String>>("texts").orEmpty()
                val times = call.argument<List<Number>>("times").orEmpty()
                val phrases = texts.mapIndexed { index, text -> Phrase(times[index * 2].toLong(), times[index * 2 + 1].toLong(), text) }
                result.success(Dubber.start(call.argument("id")!!, call.argument("folder")!!, call.argument("speaker")!!, phrases))
            }
            "stop" -> {
                Dubber.stop()
                result.success(null)
            }
            "hash" -> {
                val path = call.arguments as String
                work.execute {
                    val hash = runCatching { hash(File(path)) }.getOrNull()
                    main.post { result.success(hash) }
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun hash(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        val bytes = ByteArray(1 shl 16)
        file.inputStream().use { input ->
            while (true) {
                val count = input.read(bytes)
                if (count < 0) break
                digest.update(bytes, 0, count)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    fun close() {
        Dubber.stop()
        Dubber.news = null
        channel.setMethodCallHandler(null)
        work.shutdown()
    }
}
