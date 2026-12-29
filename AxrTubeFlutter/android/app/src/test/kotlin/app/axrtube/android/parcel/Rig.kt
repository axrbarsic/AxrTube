package app.axrtube.android.parcel

import java.io.File
import java.io.FileInputStream
import java.net.ServerSocket
import java.net.Socket
import java.nio.file.Files
import java.util.UUID
import kotlin.concurrent.thread
import kotlin.random.Random

/** Собирает посылку из обычных файлов, как это делает телефон со своими. */
fun gather(id: String, chosen: List<String>): Source = Gathering().run {
    fun look(file: File, path: String) {
        if (file.isDirectory) {
            folder(path)
            file.listFiles()!!.filter { it.name !in Gathering.litter }.forEach { look(it, "$path/${it.name}") }
        } else {
            file(path, file.length(), file.lastModified()) { from -> FileInputStream(file).also { it.channel.position(from) } }
        }
    }
    chosen.map(::File).forEach { look(it, root(it.name)) }
    source(id)
}

/** Две стороны на одном компьютере, соединённые настоящей сетью. */
class Rig : AutoCloseable {
    val root: File = Files.createTempDirectory("parcel").toFile()
    val from = File(root, "from")
    val places = Places(File(root, "notes"), File(root, "yard"), File(root, "target"))
    val id = UUID.randomUUID().toString()
    val progress = mutableListOf<Long>()
    var welcome: String? = "pass"
    var room = Long.MAX_VALUE

    fun write(path: String, data: ByteArray) = File(from, path).apply {
        parentFile!!.mkdirs()
        writeBytes(data)
    }

    fun read(path: String) = File(places.target, path).takeIf { it.isFile }?.readBytes()

    /** Одна попытка: чем кончилось у отправителя и у принимающего. [cutAt] рвёт связь, когда принято столько байт. */
    fun pass(vararg chosen: File, cutAt: Long? = null, other: String = "ключ"): Pair<Trouble?, Result<List<File>>> {
        val door = ServerSocket(0)
        var sent: Trouble? = null
        val sender = thread {
            val line = Line(Socket("127.0.0.1", door.localPort), Secret(other), isCaller = true, patience = 6000)
            try {
                Sending(line, Hello("a", "Pixel", null), gather(id, chosen.map { it.path })).run()
            } catch (trouble: Trouble) {
                sent = trouble
            }
            line.close()
        }
        val line = Line(door.accept(), Secret("ключ"), isCaller = false, patience = 6000)
        val got = runCatching {
            Receiving(line, places).apply {
                onHello = { _, _ -> welcome }
                freeSpace = { room }
                if (cutAt != null) every = 0
                onProgress = { _, bytes ->
                    progress += bytes
                    if (cutAt != null && bytes >= cutAt) line.close()
                }
            }.run()
        }
        sender.join(20_000)
        door.close()
        return sent to got
    }

    override fun close() {
        root.deleteRecursively()
    }

    companion object {
        fun noise(size: Int) = Random.nextBytes(size)
    }
}
