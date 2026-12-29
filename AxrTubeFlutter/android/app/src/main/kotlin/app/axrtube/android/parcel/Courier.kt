package app.axrtube.android.parcel

import java.io.File
import java.io.IOException
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.UUID
import java.util.concurrent.Callable
import java.util.concurrent.CompletableFuture
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

class Peer(val id: String, val name: String, val hosts: List<InetAddress>, val port: Int)

/** Объявляет это устройство и слышит свои же рядом. */
interface Radio {
    fun start(me: String, name: String, tag: (String) -> String, port: Int, onPeers: (List<Peer>) -> Unit)
    fun stop()
}

/** Другая дорога, когда сеть к устройству не пускает. */
interface Road {
    fun start(me: String, name: String, secret: Secret, port: Int, onPeers: (List<Peer>) -> Unit, onNote: (id: String, word: Char, text: String) -> Unit)
    fun stop()

    /** Записка; `false` — сейчас не передать. */
    fun tell(id: String, word: Char, text: String): Boolean

    /** `null` — так до него сейчас не добраться. */
    fun call(id: String): Socket?
}

/** Что показывать человеку. */
class Desk(val peers: List<Peer>, val parcels: List<Parcel>, val question: String?)

/**
 * Файлы и папки между своими устройствами: очередь, разрешения, повторы. Всё состояние живёт в одном потоке [desk],
 * сами разговоры — в своих. Близнец `Courier.swift`.
 */
class Courier(
    private val name: String, home: File, private val places: Places, private val radio: Radio, private val road: Road?, private val wifi: Wifi?,
    private val gather: (String, List<String>) -> Source,
) {
    private val desk = Executors.newSingleThreadScheduledExecutor { Thread(it, "parcel-desk").apply { isDaemon = true } }
    private val ledger = Ledger(File(home, "ledger.json"))
    private var word: String? = null
    private var secret: Secret? = null
    private var door: ServerSocket? = null
    private var shortcut: Shortcut? = null
    private var wide = listOf<Peer>()
    private var near = listOf<Peer>()
    private val peers get() = wide + near.filter { one -> wide.none { it.id == one.id } }
    private val sessions = mutableMapOf<String, Line?>()
    private val arrivals = mutableMapOf<String, Line>()
    private val tries = mutableMapOf<String, Pair<Int, Long>>()
    private var question: Pair<Hello, CompletableFuture<Boolean>>? = null

    /** Зовётся из потока курьера. */
    var onChange: (Desk) -> Unit = {}
    var onArrival: (Parcel, List<File>) -> Unit = { _, _ -> }
    var freeSpace: (File) -> Long = File::getUsableSpace

    init {
        desk.scheduleWithFixedDelay({
            runCatching(::kick)
            shortcut?.rest(sessions.isNotEmpty() || arrivals.isNotEmpty())
        }, 1, 1, TimeUnit.SECONDS)
    }

    private fun later(work: () -> Unit) = desk.execute { runCatching(work).onFailure { it.printStackTrace() } }
    private fun <T> now(work: () -> T): T = desk.submit(Callable(work)).get()
    private fun tell() = onChange(Desk(peers, ledger.parcels, question?.first?.name))

    /** Начать или продолжить. С другим ключом всё начинается заново, `null` — в аккаунт не вошли. */
    fun start(word: String?) = later {
        if (word == this.word && door != null) return@later tell()
        silence()
        this.word = word
        begin()
    }

    /** Приложение вернулось на экран: пока его не было, сеть могла смениться. */
    fun wake() = later {
        if (sessions.isNotEmpty() || arrivals.isNotEmpty() || word == null) return@later
        silence()
        begin()
    }

    fun stop() = later {
        silence()
        word = null
    }

    private fun begin() {
        val secret = word?.let(::Secret) ?: return tell()
        val door = ServerSocket(0)
        this.secret = secret
        this.door = door
        thread(name = "parcel-door", isDaemon = true) {
            while (true) receive(Line(runCatching { door.accept() }.getOrNull() ?: break, secret, isCaller = false))
        }
        fun met(old: List<Peer>, new: List<Peer>) {
            // Устройство появилось: ждать больше нечего.
            if (new.any { one -> old.none { it.id == one.id && it.port == one.port } }) tries.clear()
            tell()
            kick()
        }
        radio.start(ledger.me, name, secret::tag, door.localPort) { found ->
            later { if (this.door === door) met(wide.also { wide = found }, found) }
        }
        if (road == null) return tell()
        val shortcut = wifi?.let { Shortcut(it, ledger.me, secret, door.localPort, road::tell) }
        this.shortcut = shortcut
        road.start(
            ledger.me, name, secret, door.localPort,
            onPeers = { found -> later { if (this.door === door) met(near.also { near = found }, found) } },
            onNote = { id, word, text -> thread(name = "parcel-note") { runCatching { shortcut?.heard(id, word, text) } } },
        )
        tell()
    }

    private fun silence() {
        radio.stop()
        road?.stop()
        shortcut?.end()
        shortcut = null
        runCatching { door?.close() }
        door = null
        wide = emptyList()
        near = emptyList()
        (sessions.values.filterNotNull() + arrivals.values).forEach(Line::close)
        tell()
    }

    // Просьбы человека

    fun send(chosen: List<String>, title: String, peer: Peer) = later {
        ledger.parcels = listOf(Parcel(UUID.randomUUID().toString().uppercase(), true, peer.id, peer.name, title, chosen = chosen)) + ledger.parcels
        ledger.save()
        shortcut?.forgive(peer.id)
        tell()
        kick()
    }

    fun retry(id: String) = later {
        ledger.parcels.find { it.id == id }?.let { shortcut?.forgive(it.peer) }
        change(id) { it.copy(stage = Stage.waiting, problem = null) }
        tries -= id
        kick()
    }

    /** Убрать из списка, а начатое остановить. Принятые файлы остаются. */
    fun forget(id: String) = later {
        val parcel = ledger.parcels.find { it.id == id } ?: return@later
        ledger.parcels -= parcel
        ledger.save()
        val line = sessions[id] ?: arrivals[id]
        thread(name = "parcel-forget") {
            line?.finish(Kind.FAIL, Words.of(Trouble(if (parcel.isMine) "Отправку отменили" else "На другом устройстве отменили", true)))
            line?.close()
            if (!parcel.isMine && parcel.stage != Stage.done) {
                freed(id)
                Inbox.discard(id, places.notes, places.yard)
            }
        }
        tell()
    }

    fun answer(isWelcome: Boolean) = later {
        question?.second?.complete(isWelcome)
        question = null
        tell()
    }

    // Отправка

    private fun kick() {
        val secret = secret?.takeIf { door != null } ?: return
        val busy = ledger.parcels.filter { it.id in sessions }.map { it.peer }.toMutableSet()
        for (parcel in ledger.parcels.asReversed()) {
            if (!parcel.isMine || parcel.stage != Stage.waiting || parcel.peer in busy || parcel.id in sessions) continue
            val peer = peers.find { it.id == parcel.peer } ?: continue
            if ((tries[parcel.id]?.second ?: 0) > System.nanoTime()) continue
            busy += parcel.peer
            sessions[parcel.id] = null
            thread(name = "parcel-send") { deliver(parcel, peer, secret) }
        }
    }

    private fun deliver(parcel: Parcel, peer: Peer, secret: Secret) {
        val id = parcel.id
        var trouble: Trouble? = null
        var line: Line? = null
        try {
            val source = gather(id, parcel.chosen)
            val me = now {
                change(id) { it.copy(files = source.cargo.items.size, size = source.cargo.size) }
                Hello(ledger.me, name, ledger.held[peer.id])
            }
            line = Line(connect(peer, id, source.cargo.size), secret, isCaller = true)
            val mine = line
            if (!now { (ledger.parcels.any { it.id == id }).also { if (it) sessions[id] = mine } }) throw Trouble.lost()
            Sending(line, me, source).apply {
                onWait = { later { change(id) { it.copy(stage = Stage.asking) } } }
                onPass = { pass -> later { ledger.held[peer.id] = pass; ledger.save() } }
                onProgress = { bytes -> later { change(id) { it.copy(stage = Stage.moving, done = bytes, problem = null) } } }
            }.run()
        } catch (error: Exception) {
            trouble = error as? Trouble ?: Trouble("Файл не читается: ${error.message}", isFinal = true)
        }
        line?.close()
        later { ended(id, trouble) }
    }

    private fun connect(peer: Peer, id: String, size: Long): Socket {
        for (host in peer.hosts) {
            val socket = Socket()
            try {
                socket.connect(InetSocketAddress(host, peer.port), if (road == null) 5000 else 2500)
                return socket
            } catch (_: IOException) {
                runCatching { socket.close() }
            }
        }
        if (size > BIG && now { near.any { it.id == peer.id } }) {
            later { change(id) { it.copy(problem = "Жду, пока ${peer.name} войдёт в Wi-Fi этого телефона") } }
            shortcut?.call(peer.id)?.let { return it }
        }
        road?.call(peer.id)?.let { return it }
        throw Trouble("${peer.name} рядом, но сеть к нему не пускает")
    }

    private fun ended(id: String, trouble: Trouble?) {
        sessions -= id
        if (trouble == null) {
            tries -= id
            change(id) { it.copy(stage = Stage.done, done = it.size, problem = null, at = System.currentTimeMillis()) }
        } else {
            val count = (tries[id]?.first ?: 0) + 1
            tries[id] = count to System.nanoTime() + minOf(15, 1 shl minOf(count - 1, 4)) * 1_000_000_000L
            change(id) {
                if (trouble.isFinal) it.copy(stage = Stage.stuck, problem = trouble.text)
                else it.copy(stage = Stage.waiting, problem = trouble.text.takeIf { count > 1 })
            }
        }
        ledger.save()
        kick()
    }

    private fun change(id: String, how: (Parcel) -> Parcel) {
        val old = ledger.parcels.find { it.id == id } ?: return
        val new = how(old)
        if (new == old) return
        ledger.parcels = ledger.parcels.map { if (it.id == id) new else it }
        tell()
    }

    // Приём

    private fun receive(line: Line) = thread(name = "parcel-take") {
        var id: String? = null
        var trouble: Trouble? = null
        var ready = emptyList<File>()
        try {
            ready = Receiving(line, places).apply {
                freeSpace = this@Courier.freeSpace
                onHello = ::admit
                isDone = { now { it in ledger.received } }
                onClaim = {
                    now { arrivals[it] }?.close()
                    freed(it)
                    now { arrivals[it] = line }
                    id = it
                }
                onCargo = { hello, cargo -> now { expect(hello, cargo) } }
                onProgress = { parcel, bytes -> later { change(parcel) { it.copy(stage = Stage.moving, done = bytes, problem = null) } } }
            }.run()
        } catch (error: Trouble) {
            trouble = error
        }
        id?.let { later { arrived(it, line, ready, trouble) } }
    }

    /** Своё устройство с пропуском проходит сразу, новое человек пускает один раз. */
    private fun admit(hello: Hello, wait: () -> Unit): String? {
        if (hello.pass != null && now { ledger.given[hello.id] } == hello.pass) return hello.pass
        wait()
        val answer = CompletableFuture<Boolean>()
        while (!now { (question == null).also { if (it) question = hello to answer } }) Thread.sleep(300)
        later(::tell)
        if (!answer.get()) return null
        return "${UUID.randomUUID()}${UUID.randomUUID()}".also { pass -> now { ledger.given[hello.id] = pass; ledger.save() } }
    }

    private fun freed(id: String) {
        repeat(100) { if (now { id in arrivals }) Thread.sleep(50) else return }
    }

    private fun expect(hello: Hello, cargo: Cargo) {
        if (ledger.parcels.none { it.id == cargo.id }) {
            ledger.parcels = listOf(Parcel(cargo.id, false, hello.id, hello.name, cargo.title)) + ledger.parcels
        }
        change(cargo.id) { it.copy(title = cargo.title, files = cargo.items.size, size = cargo.size, problem = null) }
        ledger.save()
    }

    private fun arrived(id: String, line: Line, ready: List<File>, trouble: Trouble?) {
        if (arrivals[id] === line) arrivals -= id
        if (trouble != null) {
            change(id) { if (trouble.isFinal) it.copy(stage = Stage.stuck, problem = trouble.text) else it.copy(stage = Stage.waiting) }
        } else {
            ledger.received += id
            change(id) { it.copy(stage = Stage.done, done = it.size, places = ready.map(File::getPath), at = System.currentTimeMillis()) }
            ledger.parcels.find { it.id == id }?.let { onArrival(it, ready) }
        }
        ledger.save()
    }

    private companion object {
        /** По Bluetooth такое шло бы слишком долго. */
        const val BIG = 10_000_000
    }
}
