package app.axrtube.android.dub

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.Executors

/** Команды русскому голосу и новости от него. */
class DubChannel(private val context: Context, messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, "axrtube/dub").also { it.setMethodCallHandler(this) }
    private val work = Executors.newSingleThreadExecutor()
    private val interpreter = Interpreter()
    private val main = Handler(Looper.getMainLooper())

    init {
        Dubber.news = { channel.invokeMethod("news", it) }
        Dubber.pieces = { channel.invokeMethod("piece", it) }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> {
                val id = call.argument<String>("id")!!
                val isAway = call.argument<Boolean>("away") == true
                result.success(Dubber.start(id, call.argument("folder")!!, call.argument("speaker")!!, phrases(call), isAway))
            }
            "place" -> {
                Dubber.follow(call.argument("id")!!, call.argument<Number>("at")!!.toLong(), call.argument("playing")!!)
                result.success(null)
            }
            "listen" -> result.success(Dubber.listen(call.arguments as String))
            "give" -> result.success(
                Dubber.give(
                    call.argument("id")!!, call.argument("index")!!, call.argument<Number>("at")!!.toLong(),
                    call.argument<Number>("end")!!.toLong(), call.argument("sound")!!,
                ),
            )
            "more" -> {
                Dubber.more(call.argument("id")!!, phrases(call))
                result.success(null)
            }
            "hold" -> runCatching { VoiceService.set(context, call.arguments as Boolean) }
                .onSuccess { result.success(null) }.onFailure { result.error("hold", it.message, null) }
            "stop" -> {
                Dubber.stop()
                result.success(null)
            }
            "add" -> {
                Dubber.add(call.argument("id")!!, call.argument("places")!!, call.argument("texts")!!)
                result.success(null)
            }
            "cast" -> {
                Dubber.cast(call.argument("id")!!, call.argument("places")!!, call.argument("voices")!!, call.argument("whole")!!)
                result.success(null)
            }
            "translate" -> interpreter.translate(
                call.argument("folder")!!, call.argument("language")!!, call.argument("target")!!, call.argument("texts")!!,
                result::success,
            )
            "rest" -> {
                interpreter.rest()
                result.success(null)
            }
            "hash" -> count(call, result) { hash(it, "SHA-256") }
            // Так считает суммы git: перед файлом стоит его размер.
            "blob" -> count(call, result) { hash(it, "SHA-1", "blob ${it.length()}\u0000") }
            else -> result.notImplemented()
        }
    }

    private fun phrases(call: MethodCall): List<Phrase> {
        val times = call.argument<List<Number>>("times").orEmpty()
        return call.argument<List<String?>>("texts").orEmpty().mapIndexed { index, text ->
            Phrase(times[index * 2].toLong(), times[index * 2 + 1].toLong(), text)
        }
    }

    private fun count(call: MethodCall, result: MethodChannel.Result, hash: (File) -> String) {
        val file = File(call.arguments as String)
        work.execute {
            val answer = runCatching { hash(file) }.getOrNull()
            main.post { result.success(answer) }
        }
    }

    private fun hash(file: File, kind: String, before: String = ""): String {
        val digest = MessageDigest.getInstance(kind)
        digest.update(before.toByteArray())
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
        Dubber.pieces = null
        channel.setMethodCallHandler(null)
        interpreter.shutdown()
        work.shutdown()
    }
}
