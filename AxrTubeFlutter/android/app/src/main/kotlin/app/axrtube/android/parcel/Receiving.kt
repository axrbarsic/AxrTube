package app.axrtube.android.parcel

import java.io.File

/** Где что лежит у принимающего: записи, недокачанное и папка человека. */
class Places(val notes: File, val yard: File, val target: File)

/** Приём одной посылки. */
class Receiving(private val line: Line, private val places: Places) {
    /** Пускаем ли это устройство; `null` — человек отказал. `wait` говорит той стороне, что его ещё спрашивают. */
    var onHello: (hello: Hello, wait: () -> Unit) -> String? = { _, _ -> null }

    /** Прежний разговор об этой же посылке должен закончиться: двое в один файл не пишут. */
    var onClaim: (String) -> Unit = {}
    var isDone: (String) -> Boolean = { false }
    var freeSpace: (File) -> Long = File::getUsableSpace

    /** Как часто рассказывать, сколько принято, в миллисекундах. */
    var every = 300L
    var onCargo: (Hello, Cargo) -> Unit = { _, _ -> }
    var onProgress: (String, Long) -> Unit = { _, _ -> }

    fun run(): List<File> = try {
        talk().also { line.close() }
    } catch (error: Exception) {
        val why = Inbox.words(error)
        // Отправитель должен узнать причину, а не гадать об обрыве.
        if (!why.isLost) line.finish(Kind.FAIL, Words.of(why))
        line.close(why)
        throw why
    }

    private fun talk(): List<File> {
        line.open()
        val hello = Words.hello(expect(Kind.HELLO))
        val cargo = Words.cargo(expect(Kind.OFFER))
        if (!cargo.isSafe) throw Trouble("В посылке недопустимые имена файлов", isFinal = true)
        if (isDone(cargo.id)) {
            line.finish(Kind.FINISHED, Words.got(cargo.size))
            return emptyList()
        }
        val pass = onHello(hello) {
            line.say(Kind.WAIT)
            line.flush()
        } ?: throw Trouble("На другом устройстве отказались принять", isFinal = true)
        onClaim(cargo.id)
        line.say(Kind.HELLO, Words.pass(pass))
        onCargo(hello, cargo)
        val inbox = Inbox(cargo, places.notes, places.yard, places.target)
        try {
            if (freeSpace(places.yard) - (cargo.size - inbox.ready()) <= SPARE) {
                throw Trouble("Не хватает места на принимающем устройстве", isFinal = true)
            }
            tell(cargo.id, inbox.ready())
            while (true) {
                val needs = inbox.needs().ifEmpty { break }
                line.say(Kind.NEED, Words.of(needs))
                line.flush()
                take(cargo, inbox, needs)
            }
        } finally {
            inbox.close()
        }
        val ready = inbox.deliver()
        onProgress(cargo.id, cargo.size)
        line.finish(Kind.FINISHED, Words.got(cargo.size))
        return ready
    }

    private fun expect(kind: Kind): ByteArray {
        val (came, body) = line.hear()
        return if (came == kind) body else throw Trouble.lost()
    }

    private fun take(cargo: Cargo, inbox: Inbox, needs: List<Need>) {
        val froms = needs.associate { it.index to it.from }
        var got = inbox.ready()
        var toldAt = System.nanoTime()
        while (true) {
            val (kind, body) = line.hear()
            when (kind) {
                Kind.FILE -> {
                    val (index, from) = Words.read(body) { it.getInt("index") to it.getLong("from") }
                    // Отправитель начал раньше, чем мы просили: наше начало было от прежнего файла.
                    got -= (froms[index] ?: 0).minus(from).coerceAtLeast(0)
                    inbox.begin(index, from)
                }
                Kind.DATA, Kind.PACKED -> {
                    val whole = if (kind == Kind.DATA) body else Packing.unpack(body) ?: throw Trouble("Данные пришли повреждёнными")
                    inbox.add(whole)
                    got += whole.size
                }
                Kind.END -> inbox.end(String(body))
                Kind.ALL -> return
                else -> throw Trouble.lost()
            }
            if (System.nanoTime() - toldAt >= every * 1_000_000) {
                toldAt = System.nanoTime()
                tell(cargo.id, got)
            }
        }
    }

    private fun tell(id: String, bytes: Long) {
        onProgress(id, bytes)
        line.say(Kind.GOT, Words.got(bytes))
        line.flush()
    }

    companion object {
        /** Место, которое должно остаться устройству. */
        const val SPARE = 500L shl 20
    }
}
