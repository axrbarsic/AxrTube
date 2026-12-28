package app.axrtube.android.torrent

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Торренты для экрана: просьбы и раз в секунду новости обо всех раздачах. */
class TorrentChannel(private val context: Context, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private val engine = TorrentEngine.of(context)
    private val main = Handler(Looper.getMainLooper())
    private val hands = HandlerThread("torrents").apply { start() }
    private val work = Handler(hands.looper)

    /** Раздача может отвечать полторы минуты: остальные просьбы её не ждут. */
    private val opening = HandlerThread("torrent-open").apply { start() }
    private val door = Handler(opening.looper)
    private val net = context.getSystemService(ConnectivityManager::class.java)
    private var sink: EventChannel.EventSink? = null
    private var turns = 0

    init {
        MethodChannel(messenger, "axrtube/torrents").setMethodCallHandler(this)
        EventChannel(messenger, "axrtube/torrents/news").setStreamHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val thread = if (call.method == "add") door else work
        thread.post {
            val answer = runCatching { answer(call) }
            main.post {
                answer.onSuccess { if (it === MISSING) result.notImplemented() else result.success(it.takeIf { it != Unit }) }
                    .onFailure {
                        Log.w("AxrTorrents", it)
                        result.error("torrent", (it as? java.io.IOException)?.message ?: "Эту раздачу открыть не удалось", null)
                    }
            }
        }
    }

    private fun answer(call: MethodCall): Any? = when (call.method) {
        "add" -> pack(engine.add(call.arguments as ByteArray))
        "choose" -> engine.choose(call.argument("id")!!, call.argument<List<Int>>("files")!!.toSet())
        "resume" -> engine.resume(call.arguments as String)
        "pause" -> engine.pause(call.arguments as String)
        "remove" -> engine.remove(call.argument("id")!!, call.argument("files")!!)
        "roam" -> engine.setRoaming(call.arguments as Boolean)
        "read" -> read(Uri.parse(call.arguments as String))
        else -> MISSING
    }

    private fun read(place: Uri): ByteArray {
        val stream = if (place.scheme == null) File(place.path!!).inputStream() else context.contentResolver.openInputStream(place)
        return stream!!.use { file ->
            val bytes = file.readNBytes()
            if (bytes.size > MOST) throw java.io.IOException("Это не файл .torrent")
            bytes
        }
    }

    /** Чуть больше предела, чтобы отличить слишком большой файл, не читая его целиком. */
    private fun java.io.InputStream.readNBytes(): ByteArray {
        val out = java.io.ByteArrayOutputStream()
        val part = ByteArray(64 * 1024)
        while (out.size() <= MOST) {
            val count = read(part)
            if (count < 0) break
            out.write(part, 0, count)
        }
        return out.toByteArray()
    }

    private val watch = object : Runnable {
        override fun run() {
            val news = runCatching { engine.news() }.onFailure { Log.w("AxrTorrents", it) }
            if (++turns % 30 == 0) runCatching { engine.saveAll() }
            main.post {
                news.onSuccess {
                    TorrentService.set(context, engine.isBusy(it))
                    sink?.success(it.map(::pack))
                }.onFailure { sink?.error("torrent", it.message, null) }
            }
            // Движок не загрузился или раздач нет: просыпаться каждую секунду незачем.
            work.postDelayed(this, if (news.getOrNull().isNullOrEmpty()) LAZY else EVERY)
        }
    }

    private val road = object : ConnectivityManager.NetworkCallback() {
        override fun onCapabilitiesChanged(network: Network, able: NetworkCapabilities) {
            val has = !able.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)
            work.post { engine.setWifi(has) }
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
        runCatching { net.registerDefaultNetworkCallback(road) }
        work.post(watch)
    }

    override fun onCancel(arguments: Any?) {
        if (sink == null) return
        sink = null
        runCatching { net.unregisterNetworkCallback(road) }
        work.removeCallbacks(watch)
    }

    fun close() {
        onCancel(null)
        hands.quitSafely()
        opening.quitSafely()
    }

    private companion object {
        val MISSING = Any()
        const val EVERY = 1000L
        const val LAZY = 3000L
        const val MOST = 16 shl 20

        fun pack(one: TorrentNews): Map<String, Any?> = mapOf(
            "info_hash" to one.id, "name" to one.name, "order" to one.order,
            "files" to one.files.map {
                mapOf("name" to it.name, "folder" to it.folder, "length" to it.size, "included" to it.isWanted)
            },
            "done" to one.done, "live" to one.isLive, "speed" to one.speed, "peers" to one.peers, "problem" to one.problem,
        )
    }
}
