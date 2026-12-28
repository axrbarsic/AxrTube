package app.axrtube.android.torrent

import org.libtorrent4j.AddTorrentParams
import org.libtorrent4j.Vectors
import org.libtorrent4j.swig.error_code
import org.libtorrent4j.swig.libtorrent
import java.io.File

/** Что уже скачано: после перезапуска закачка идёт с того же места. По файлу на раздачу и список по порядку. */
class TorrentStore(private val folder: File) {
    private val list = File(folder, "order")
    private var ids: List<String> = runCatching { list.readLines().filter(String::isNotBlank) }.getOrDefault(emptyList())

    /** Старые впереди. */
    @Synchronized
    fun all(): List<String> = ids

    @Synchronized
    fun order(id: String) = ids.indexOf(id)

    @Synchronized
    fun remember(id: String) {
        if (id !in ids) keep(ids + id)
    }

    @Synchronized
    fun forget(id: String) {
        keep(ids - id)
        file(id).delete()
    }

    private fun keep(ids: List<String>) {
        this.ids = ids
        replace(list, ids.joinToString("\n").toByteArray())
    }

    @Synchronized
    fun write(id: String, state: ByteArray) {
        // Ответ библиотеки мог прийти уже после удаления.
        if (id in ids) replace(file(id), state)
    }

    fun read(id: String): AddTorrentParams? {
        val state = file(id).takeIf(File::exists)?.readBytes() ?: return null
        val error = error_code()
        val params = libtorrent.read_resume_data_ex(Vectors.bytes2byte_vector(state), error)
        return if (error.value() == 0) AddTorrentParams(params) else null
    }

    private fun file(id: String) = File(folder, "$id.resume")

    /** Прерванная запись не должна испортить прежнюю. */
    private fun replace(file: File, bytes: ByteArray) {
        folder.mkdirs()
        val draft = File(folder, "${file.name}.new")
        draft.writeBytes(bytes)
        draft.renameTo(file)
    }
}
