package app.axrtube.android.parcel

import java.io.InputStream
import java.security.MessageDigest
import java.text.Normalizer
import java.util.UUID

/** Один файл посылки. Путь считается от того, что выбрал человек: «Отпуск/день 1/море.jpg». */
data class Item(val path: String, val size: Long, val time: Long, val isProgram: Boolean = false) {
    /** Другой размер или время значат другой файл. Под этим именем лежит недокачанное. */
    val mark: String by lazy { sha256().digest("$path\n$size\n$time".toByteArray()).copyOf(16).hex() }
    val root get() = path.substringBefore('/')
}

/** Полный список того, что в посылке. Отправитель составляет его перед каждой попыткой заново. */
class Cargo(val id: String, val title: String, val items: List<Item>, val folders: List<String>) {
    val size get() = items.sumOf { it.size }
    val roots get() = (items.map { it.root } + folders.map { it.substringBefore('/') }).toSortedSet().toList()

    /** Чужому списку не верим: путь не должен вывести за пределы посылки. */
    val isSafe
        get() = isId(id) && items.map { it.path }.toSet().size == items.size &&
            items.all { isSafe(it.path) && it.size >= 0 } && folders.all(::isSafe)

    companion object {
        fun isId(text: String) = text.length == 36 && runCatching { UUID.fromString(text) }.isSuccess

        fun isSafe(path: String) = path.isNotEmpty() && path.toByteArray().size < 4000 && '\u0000' !in path &&
            path.split('/').all { it.isNotEmpty() && it != "." && it != ".." && it.toByteArray().size <= 255 }
    }
}

/** Выбранное на этом устройстве: список и как открыть каждый файл с нужного места. */
class Source(val cargo: Cargo, private val doors: Map<String, (Long) -> InputStream>) {
    fun open(item: Item, from: Long): InputStream = doors.getValue(item.path)(from)
}

/** Собирает [Source], обходя выбранное. */
class Gathering {
    val items = mutableListOf<Item>()
    val folders = mutableListOf<String>()
    private val doors = mutableMapOf<String, (Long) -> InputStream>()
    private val roots = mutableSetOf<String>()

    /** Два файла с одним именем из разных папок. */
    fun root(name: String): String {
        val free = if (name in roots) generateSequence(2) { it + 1 }.map { Names.numbered(name, it) }.first { it !in roots } else name
        return free.also(roots::add)
    }

    fun folder(path: String) {
        folders += path
    }

    fun file(path: String, size: Long, time: Long, open: (Long) -> InputStream) {
        items += Item(path, size, time)
        doors[path] = open
    }

    fun source(id: String): Source {
        val names = roots.toList()
        return Source(Cargo(id, title(names), items, folders), doors)
    }

    companion object {
        /** Служебное, что системы кладут в папки сами. */
        val litter = setOf(".DS_Store", ".localized", "Thumbs.db", "desktop.ini")

        fun title(names: List<String>) = if (names.size == 1) names[0] else "${names.firstOrNull().orEmpty()} и ещё ${names.size - 1}"
    }
}

object Names {
    /** «Отчёт.pdf» → «Отчёт 2.pdf». */
    fun numbered(name: String, number: Int): String {
        val base = name.substringBeforeLast('.', "")
        val end = name.substringAfterLast('.')
        return if (base.isEmpty() || end.isEmpty()) "$name $number" else "$base $number.$end"
    }

    /** Без знаков, которых не терпит общая память Android. «й» с Mac приходит двумя знаками, собираем в один. */
    fun clean(name: String) = Normalizer.normalize(name, Normalizer.Form.NFC).map { if (it < ' ' || it in "\"*:<>?\\|") '_' else it }.joinToString("")
}

fun sha256(): MessageDigest = MessageDigest.getInstance("SHA-256")

fun ByteArray.hex() = joinToString("") { "%02x".format(it) }
