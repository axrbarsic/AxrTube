package app.axrtube.android.parcel

import android.content.Context
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.FlutterInjector
import java.io.File
import kotlin.concurrent.thread

/**
 * Курьер на всё приложение: из «Поделиться» открывается второй экран, а передача у них одна. Звать из главного потока.
 */
class ParcelDesk private constructor(private val context: Context) {
    private val main = Handler(Looper.getMainLooper())
    private val documents = Documents(context.contentResolver)
    private val room = places()

    /** Папка с принятым. */
    val target get() = room.target
    private val courier = Courier(Build.MODEL, File(context.filesDir, "courier"), room, NsdRadio(context), AirRoad(context), OwnWifi(context), documents::gather)
    private val screens = mutableSetOf<(Map<String, Any?>) -> Unit>()
    private var desk = Desk(emptyList(), emptyList(), null)
    private var tray = listOf<Pair<Uri, String>>()
    private var isDue = false
    private var chimed = "" to 0L

    init {
        courier.onChange = { news -> main.post { desk = news; tellLater() } }
        courier.onArrival = { parcel, files ->
            main.post { tell(parcel.title) }
            // Фото и музыка сразу появляются в своих приложениях.
            val all = files.asSequence().flatMap { it.walkTopDown() }.filter { it.isFile }.take(1000).map { it.path }.toList()
            MediaScannerConnection.scanFile(context, all.toTypedArray(), null, null)
        }
    }

    fun enter(screen: (Map<String, Any?>) -> Unit) {
        screens += screen
        screen(state(null))
    }

    fun leave(screen: (Map<String, Any?>) -> Unit) {
        screens -= screen
    }

    /** Приложение убрали с экрана насовсем. */
    fun leave() = courier.stop()

    fun start(word: String?) = courier.start(word)
    fun wake() = courier.wake()
    fun answer(isWelcome: Boolean) = courier.answer(isWelcome)
    fun retry(id: String) = courier.retry(id)
    fun forget(id: String) = courier.forget(id)
    fun places(id: String) = desk.parcels.find { it.id == id }?.places.orEmpty().map(::File).filter { it.exists() }

    /** Человек выбрал, что отправить; куда — спросит экран. */
    fun offer(chosen: List<Uri>) {
        if (chosen.isEmpty()) return
        thread(name = "parcel-tray") {
            documents.hold(chosen)
            val named = chosen.map { it to documents.name(it) }
            main.post {
                tray = named
                tell()
            }
        }
    }

    fun clear() {
        tray = emptyList()
        tell()
    }

    /** `false` — этого устройства уже нет рядом. */
    fun send(id: String?): Boolean {
        val peer = desk.peers.find { it.id == id } ?: return false
        if (tray.isNotEmpty()) courier.send(tray.map { "${it.first}" }, Gathering.title(tray.map { it.second }), peer)
        tray = emptyList()
        tell()
        return true
    }

    /** Экранов может быть два, а сигнал нужен один. */
    fun chime(name: String) {
        val now = SystemClock.elapsedRealtime()
        if (chimed.first == name && now - chimed.second < 2000) return
        chimed = name to now
        val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset("assets/sounds/parcel-$name.wav")
        runCatching {
            val sound = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_NOTIFICATION).setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            MediaPlayer().apply {
                setAudioAttributes(sound.build())
                context.assets.openFd(key).use { setDataSource(it.fileDescriptor, it.startOffset, it.length) }
                setOnCompletionListener { it.release() }
                prepare()
                start()
            }
        }
    }

    /** Чаще пяти раз в секунду глазу незачем. */
    private fun tellLater() {
        if (isDue) return
        isDue = true
        main.postDelayed({
            isDue = false
            tell()
        }, 200)
    }

    private fun tell(arrived: String? = null) {
        val moving = desk.parcels.find { it.stage == Stage.moving }
        ParcelService.set(context, moving?.let { if (it.isMine) "Отправляю на ${it.peerName}" else "Принимаю с ${it.peerName}" })
        screens.toList().forEach { it(state(arrived)) }
        // Только что отправленное в списке курьера появится чуть позже.
        main.removeCallbacks(tidy)
        main.postDelayed(tidy, 3000)
    }

    private val tidy = Runnable {
        val needed = desk.parcels.filter { it.isMine && it.stage != Stage.done }.flatMap { it.chosen } + tray.map { "${it.first}" }
        documents.release(needed.toSet())
    }

    private fun state(arrived: String?): Map<String, Any?> = mapOf(
        "peers" to desk.peers.map { mapOf("id" to it.id, "name" to it.name) },
        "tray" to tray.map { it.second },
        "question" to desk.question,
        "arrived" to arrived,
        "parcels" to desk.parcels.map {
            mapOf(
                "id" to it.id, "mine" to it.isMine, "peer" to it.peerName, "title" to it.title, "files" to it.files,
                "size" to it.size, "done" to it.done, "stage" to it.stage.name, "problem" to it.problem,
            )
        },
    )

    /** Принятое — в «Загрузки/AxrTube». Куда система туда не пускает, лежит в папке самого приложения. */
    private fun places(): Places {
        val notes = File(context.filesDir, "courier/inbox")
        val common = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), "AxrTube")
        val target = if (isWritable(common)) common else File(context.getExternalFilesDir(null) ?: context.filesDir, "Принято")
        return Places(notes, File(target, ".parts"), target)
    }

    private fun isWritable(folder: File) = runCatching {
        val yard = File(folder, ".parts").apply { mkdirs() }
        val probe = File(yard, "проба")
        probe.writeText("1")
        val moved = File(yard, "проба 2")
        probe.renameTo(moved) && moved.delete()
    }.getOrDefault(false)

    companion object {
        private var shared: ParcelDesk? = null

        fun of(context: Context): ParcelDesk = shared ?: ParcelDesk(context.applicationContext).also { shared = it }
    }
}
