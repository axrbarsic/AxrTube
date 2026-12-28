package app.axrtube.android.torrent

import android.content.Context
import android.os.Environment
import org.libtorrent4j.AddTorrentParams
import org.libtorrent4j.AlertListener
import org.libtorrent4j.ErrorCode
import org.libtorrent4j.Priority
import org.libtorrent4j.SessionHandle
import org.libtorrent4j.SessionManager
import org.libtorrent4j.SessionParams
import org.libtorrent4j.SettingsPack
import org.libtorrent4j.Sha1Hash
import org.libtorrent4j.TorrentFlags
import org.libtorrent4j.TorrentHandle
import org.libtorrent4j.TorrentInfo
import org.libtorrent4j.alerts.Alert
import org.libtorrent4j.alerts.AlertType
import org.libtorrent4j.alerts.SaveResumeDataAlert
import org.libtorrent4j.alerts.TorrentAlert
import org.libtorrent4j.swig.error_code
import org.libtorrent4j.swig.settings_pack.bool_types
import org.libtorrent4j.swig.settings_pack.int_types
import java.io.File
import java.io.IOException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/** Файл раздачи: имя, папка внутри раздачи, размер, велено ли его качать. */
class TorrentPart(val name: String, val folder: String, val size: Long, val isWanted: Boolean)

/** Раздача глазами экрана. */
class TorrentNews(
    val id: String, val name: String, val order: Int, val files: List<TorrentPart>, val done: LongArray,
    val isLive: Boolean, val speed: Double, val peers: Int, val problem: String?,
)

/**
 * Качает торренты внутри приложения. Все вызовы, кроме [of], могут ждать: звать не из главного потока.
 * Роутер ни о чём не просит, раздаёт в меру, а докачанное перестаёт раздавать: телефон не сервер.
 */
class TorrentEngine(memory: File, private val room: File) : AlertListener {
    private val store = TorrentStore(memory)
    private val problems = ConcurrentHashMap<String, String>()
    private val changing = ConcurrentHashMap<String, CountDownLatch>()
    private var session: SessionManager? = null

    private var isOnWifi = true
    private var mayRoam = false

    /** Можно ли качать сейчас: мобильный интернет фильмом не тратим, пока человек сам не разрешил. */
    @Volatile var hasWifi = true
        private set

    @Synchronized
    fun start(): SessionManager = session ?: SessionManager(false).also { fresh ->
        val settings = SettingsPack()
            .setBoolean(bool_types.enable_upnp.swigValue(), false)
            .setBoolean(bool_types.enable_natpmp.swigValue(), false)
            .listenInterfaces("0.0.0.0:0,[::]:0")
            .uploadRateLimit(1 shl 20)
            .connectionsLimit(120)
            // Просим у каждого понемногу: иначе после перемотки ждали бы всё, что заказано для прежнего места.
            .setInteger(int_types.request_queue_time.swigValue(), 1)
        fresh.addListener(this)
        // Память телефона через обычные чтение и запись: так записанный кусок виден плееру сразу.
        fresh.start(SessionParams(settings).apply { setPosixDiskIO() })
        session = fresh
        for (known in store.all()) runCatching { add(fresh, store.read(known) ?: return@runCatching) }
        if (!hasWifi) fresh.pause()
    }

    /** Есть что показывать или докачивать. */
    fun hasWork() = session != null || store.all().isNotEmpty()

    /** Ссылка magnet или содержимое файла .torrent. */
    fun add(what: ByteArray): TorrentNews {
        if (!hasWifi) throw IOException("Торренты качаются только по Wi-Fi. Мобильный интернет разрешает переключатель в «Фильмах и торрентах»")
        val session = start()
        val params = if (what.startsWith("magnet:")) {
            AddTorrentParams.parseMagnetUri(String(what).trim())
        } else {
            AddTorrentParams().apply { torrentInfo = TorrentInfo(what) }
        }
        val known = session.find(params.infoHashes.best)?.takeIf { it.isValid }
        // Ничего не качаем, пока не сказано, что смотреть.
        params.flags = params.flags.or_(TorrentFlags.DEFAULT_DONT_DOWNLOAD)
        val torrent = known ?: add(session, params)
        torrent.resume()
        val end = System.nanoTime() + TimeUnit.SECONDS.toNanos(LONGEST)
        while (!torrent.status().hasMetadata()) {
            if (System.nanoTime() > end) {
                if (known == null) remove(torrent.infoHash().toHex(), withFiles = true)
                throw IOException("Раздача не отвечает: никто её сейчас не раздаёт")
            }
            Thread.sleep(200)
        }
        if (known == null) torrent.prioritizeFiles(Priority.array(Priority.IGNORE, torrent.torrentFile().numFiles()))
        store.remember(torrent.infoHash().toHex())
        save(torrent)
        return news(torrent)
    }

    private fun add(session: SessionManager, params: AddTorrentParams): TorrentHandle {
        room.mkdirs()
        params.savePath = room.path
        // Очередью управляем сами: библиотека не должна ставить фильм на паузу или снимать с неё.
        params.flags = params.flags.and_(TorrentFlags.AUTO_MANAGED.inv()).or_(TorrentFlags.SEQUENTIAL_DOWNLOAD)
        val error = ErrorCode(error_code())
        val torrent = SessionHandle(session.swig()).addTorrent(params, error)
        if (error.isError) throw IOException("Раздача не открылась: ${error.message}")
        return torrent
    }

    /** Качаем только выбранное. */
    fun choose(id: String, files: Set<Int>) {
        val torrent = find(id) ?: return
        val wanted = Array(torrent.torrentFile().numFiles()) { if (it in files) Priority.DEFAULT else Priority.IGNORE }
        if (torrent.filePriorities().contentEquals(wanted)) return
        // Пока библиотека перекладывает общие куски в файл, читать его рано.
        val change = CountDownLatch(1).also { changing[id] = it }
        torrent.prioritizeFiles(wanted)
        change.await(3, TimeUnit.SECONDS)
        changing.remove(id)
        save(torrent)
    }

    fun resume(id: String) {
        problems.remove(id)
        find(id)?.resume()
    }

    fun pause(id: String) {
        find(id)?.let {
            it.pause()
            save(it)
        }
    }

    fun remove(id: String, withFiles: Boolean) {
        val torrent = find(id)
        store.forget(id)
        problems.remove(id)
        if (torrent == null) return
        if (withFiles) session?.remove(torrent, SessionHandle.DELETE_FILES) else session?.remove(torrent)
    }

    fun find(id: String): TorrentHandle? = start().find(Sha1Hash.parseHex(id))?.takeIf { it.isValid }

    /** Папка, где лежат файлы раздачи. */
    fun folder(torrent: TorrentHandle): String = torrent.savePath()

    /** Качается ли что-нибудь прямо сейчас. */
    fun isBusy(all: List<TorrentNews>) = hasWifi && all.any { it.isLive }

    fun news(): List<TorrentNews> = if (!hasWork()) emptyList() else store.all().mapNotNull { find(it)?.let(::news) }

    private fun news(torrent: TorrentHandle): TorrentNews {
        val id = torrent.infoHash().toHex()
        val status = torrent.status()
        val info = if (status.hasMetadata()) torrent.torrentFile() else null
        val files = info?.files()
        val wishes = if (files == null) emptyArray() else torrent.filePriorities()
        val isLive = !status.isFinished && !TorrentFlags.PAUSED.isIn(status.flags())
        return TorrentNews(
            id, status.name(), store.order(id),
            files?.let {
                (0 until it.numFiles()).map { index ->
                    val isWanted = wishes.getOrNull(index)?.let { wish -> wish != Priority.IGNORE } ?: false
                    TorrentPart(it.fileName(index), it.filePath(index).substringBeforeLast('/', ""), it.fileSize(index), isWanted)
                }
            }.orEmpty(),
            if (files == null) LongArray(0) else torrent.fileProgress(),
            isLive, status.downloadPayloadRate().toDouble(), status.numPeers(),
            problems[id] ?: if (!hasWifi && isLive) "Жду Wi-Fi" else null,
        )
    }

    /** Сеть сменилась. */
    @Synchronized
    fun setWifi(has: Boolean) {
        isOnWifi = has
        look()
    }

    /** Человек разрешил или запретил мобильный интернет. */
    @Synchronized
    fun setRoaming(may: Boolean) {
        mayRoam = may
        look()
    }

    private fun look() {
        val has = isOnWifi || mayRoam
        if (has == hasWifi) return
        hasWifi = has
        val session = session ?: return
        if (has) session.resume() else session.pause()
    }

    /** Приложение выгрузили: без него ничего качаться не должно. Скачанное остаётся. */
    @Synchronized
    fun stop() {
        val session = session ?: return
        saveAll()
        session.removeListener(this)
        this.session = null
        session.stop()
    }

    fun saveAll() {
        val session = session ?: return
        for (id in store.all()) session.find(Sha1Hash.parseHex(id))?.takeIf { it.isValid && it.needSaveResumeData() }?.let(::save)
    }

    private fun save(torrent: TorrentHandle) = torrent.saveResumeData(TorrentHandle.SAVE_INFO_DICT)

    override fun types(): IntArray = intArrayOf(
        AlertType.SAVE_RESUME_DATA.swig(), AlertType.TORRENT_FINISHED.swig(), AlertType.TORRENT_ERROR.swig(),
        AlertType.FILE_ERROR.swig(), AlertType.FILE_PRIO.swig(),
    )

    override fun alert(alert: Alert<*>) {
        val torrent = (alert as? TorrentAlert<*>)?.handle()?.takeIf { it.isValid } ?: return
        val id = torrent.infoHash().toHex()
        when (alert.type()) {
            AlertType.SAVE_RESUME_DATA -> store.write(id, AddTorrentParams.writeResumeDataBuf((alert as SaveResumeDataAlert).params()))
            // Раздача, в которой ещё ничего не выбрано, тоже считается докачанной.
            AlertType.TORRENT_FINISHED -> if (torrent.status().totalWanted() > 0) save(torrent)
            AlertType.FILE_PRIO -> changing[id]?.countDown()
            else -> problems[id] = "Закачка остановилась: ${alert.message()}"
        }
    }

    companion object {
        private const val LONGEST = 90L
        private var known: TorrentEngine? = null

        @Synchronized
        fun of(context: Context) = known ?: TorrentEngine(
            File(context.filesDir, "torrents"),
            context.getExternalFilesDir(Environment.DIRECTORY_MOVIES) ?: File(context.filesDir, "films"),
        ).also { known = it }

        private fun ByteArray.startsWith(text: String) =
            size > text.length && String(this, 0, text.length, Charsets.US_ASCII).equals(text, ignoreCase = true)
    }
}

private fun org.libtorrent4j.swig.torrent_flags_t.isIn(all: org.libtorrent4j.swig.torrent_flags_t) = and_(all).non_zero()
