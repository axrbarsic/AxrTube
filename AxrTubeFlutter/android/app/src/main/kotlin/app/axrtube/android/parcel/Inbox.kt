package app.axrtube.android.parcel

import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.InputStream
import java.security.MessageDigest

/** Чего не хватает: номер файла в списке, сколько его уже есть и отпечаток этой части. */
class Need(val index: Int, val from: Long, val print: String)

/**
 * Недополученная посылка на диске: обрыв, вылет и перезагрузка ничего не портят, а в папку человека всё попадает только
 * целым. Файлы лежат в [yard], рядом с папкой человека, чтобы готовое переезжало без копирования. Записи о готовом — в
 * [notes], в памяти самого приложения: общая память Android не всегда хранит точное время файла.
 */
class Inbox(private val cargo: Cargo, notes: File, yard: File, private val target: File) {
    private val folder = File(notes, cargo.id)
    private val tree = File(yard, "${cargo.id}/tree")
    private val parts = File(yard, "${cargo.id}/parts")
    private val doneFile = File(folder, "done")
    private val noteFile = File(folder, "note.json")
    private val done: MutableSet<String>

    /** Уже переехало в папку человека: имя внутри посылки и готовое имя. */
    private val placed: JSONObject
    private val locals = mutableMapOf<String, String>()
    private var open: Writing? = null

    private class Writing(val item: Item, val file: FileOutputStream, val print: MessageDigest, var at: Long)

    init {
        for (place in listOf(folder, tree, parts)) if (!place.isDirectory && !place.mkdirs()) throw words(IOException("нет доступа к папке"))
        done = runCatching { doneFile.readLines().toMutableSet() }.getOrDefault(mutableSetOf())
        placed = runCatching { JSONObject(noteFile.readText()) }.getOrDefault(JSONObject())
        name()
        // Недокачанное от файлов, которые с тех пор изменились.
        val marks = cargo.items.map { it.mark }.toSet()
        parts.listFiles()?.filter { it.name !in marks }?.forEach(File::delete)
    }

    /** Имена на этом устройстве: без недопустимых знаков и без совпадений, большие и малые буквы Android не различает. */
    private fun name() {
        val taken = mutableSetOf<String>()
        fun local(path: String): String = locals[path] ?: run {
            val start = if ('/' in path) local(path.substringBeforeLast('/')) + "/" else ""
            val own = Names.clean(path.substringAfterLast('/'))
            val free = generateSequence(1) { it + 1 }.map { start + if (it == 1) own else Names.numbered(own, it) }
                .first { taken.add(it.lowercase()) }
            free.also { locals[path] = it }
        }
        (cargo.folders + cargo.items.map { it.path }).sorted().forEach { local(it) }
    }

    private fun part(item: Item) = File(parts, item.mark)
    private fun ready(item: Item) = File(tree, locals.getValue(item.path))

    private fun isReady(item: Item) =
        placed.has(item.root) || item.mark in done && ready(item).let { it.isFile && it.length() == item.size }

    /** Сколько байт уже здесь. */
    fun ready() = cargo.items.sumOf { if (isReady(it)) it.size else minOf(it.size, part(it).length()) }

    fun needs(): List<Need> = cargo.items.mapIndexedNotNull { index, item ->
        val part = part(item)
        val have = part.length()
        when {
            isReady(item) -> null
            have in 1..item.size -> Need(index, have, part.inputStream().use { print(it, have) }.digest().hex())
            else -> Need(index, 0, "").also { part.delete() }
        }
    }

    fun begin(index: Int, from: Long) {
        val item = cargo.items.getOrNull(index)
        if (item == null || open != null) throw garbled()
        val part = part(item)
        if (from != 0L && from != part.length()) throw garbled()
        val print = if (from == 0L) sha256() else part.inputStream().use { print(it, from) }
        try {
            open = Writing(item, FileOutputStream(part, from != 0L), print, from)
        } catch (error: IOException) {
            throw words(error)
        }
    }

    fun add(data: ByteArray) {
        val now = open
        if (now == null || now.at + data.size > now.item.size) throw garbled()
        try {
            now.file.write(data)
        } catch (error: IOException) {
            throw words(error)
        }
        now.print.update(data)
        now.at += data.size
    }

    /** Файл дошёл. Отпечаток не совпал — начнём его заново. */
    fun end(print: String) {
        val now = open ?: throw garbled()
        close()
        val part = part(now.item)
        if (now.at != now.item.size || now.print.digest().hex() != print) {
            part.delete()
            return
        }
        val ready = ready(now.item)
        ready.parentFile!!.mkdirs()
        ready.delete()
        if (now.item.time > 0) part.setLastModified(now.item.time)
        if (now.item.isProgram) part.setExecutable(true)
        if (!part.renameTo(ready)) throw words(IOException("файл не переносится"))
        done += now.item.mark
        doneFile.appendText(now.item.mark + "\n")
    }

    /** Оборвалось: написанное остаётся, с этого места и продолжим. */
    fun close() {
        runCatching { open?.file?.close() }
        open = null
    }

    /** Всё на месте: переносим к человеку. Ничего чужого не затираем. */
    fun deliver(): List<File> {
        for (path in cargo.folders) if (!placed.has(path.substringBefore('/'))) File(tree, locals.getValue(path)).mkdirs()
        target.mkdirs()
        for (root in cargo.roots) {
            if (placed.has(root)) continue
            val from = File(tree, locals.getValue(root))
            val place = generateSequence(1) { it + 1 }.map { File(target, if (it == 1) from.name else Names.numbered(from.name, it)) }
                .first { !it.exists() }
            move(from, place)
            // С датой исходника система прятала бы только что принятое в глубине «Недавних».
            if (place.isFile) place.setLastModified(System.currentTimeMillis())
            placed.put(root, place.name)
            noteFile.writeText(placed.toString())
        }
        folder.deleteRecursively()
        tree.parentFile!!.deleteRecursively()
        return cargo.roots.map { File(target, placed.getString(it)) }
    }

    /** Между разными хранилищами система переименовать не может, тогда копируем. */
    private fun move(from: File, place: File) {
        if (from.renameTo(place)) return
        try {
            from.copyRecursively(place, overwrite = false)
        } catch (error: IOException) {
            place.deleteRecursively()
            throw words(error)
        }
        from.deleteRecursively()
    }

    companion object {
        fun discard(id: String, notes: File, yard: File) {
            if (!Cargo.isId(id)) return
            File(notes, id).deleteRecursively()
            File(yard, id).deleteRecursively()
        }

        private fun garbled() = Trouble("Данные пришли не по порядку")

        fun words(error: Throwable) = when {
            error is Trouble -> error
            "ENOSPC" in "$error" || "No space" in "$error" -> Trouble("Кончилось место на принимающем устройстве", isFinal = true)
            else -> Trouble("Не записывается: ${error.message}", isFinal = true)
        }

        /** Отпечаток начала файла. */
        fun print(file: InputStream, end: Long): MessageDigest {
            val print = sha256()
            val piece = ByteArray(1 shl 20)
            var left = end
            while (left > 0) {
                val count = file.read(piece, 0, minOf(left, piece.size.toLong()).toInt())
                if (count < 0) throw Trouble.lost()
                print.update(piece, 0, count)
                left -= count
            }
            return print
        }
    }
}
