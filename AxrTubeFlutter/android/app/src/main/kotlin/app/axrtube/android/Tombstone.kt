package app.axrtube.android

/**
 * След системного сбоя: сигнал, причина и верхние вызовы упавшего потока.
 * Android отдаёт его в двоичном виде (`tombstone.proto`), и здесь читаются только нужные поля.
 */
object Tombstone {
    private const val DEPTH = 14

    fun read(bytes: ByteArray): String {
        val root = Fields(bytes)
        val signal = root.inner(10)
        val told = root.words(14)
        val threads = root.all(16).map { Fields(it) }
        val fallen = root.number(6)
        val thread = threads.firstOrNull { it.number(1) == fallen }?.inner(2)
        val calls = thread?.all(4).orEmpty().take(DEPTH).map { bare ->
            val call = Fields(bare)
            val file = call.words(6).orEmpty().substringAfterLast('/')
            val name = call.words(4).orEmpty().ifEmpty { "0x" + call.number(1).toString(16) }
            "$file ${name.take(80)}+${call.number(5)}"
        }
        val head = listOfNotNull(signal?.words(2), signal?.words(4), told?.takeIf(String::isNotEmpty), thread?.words(2)?.let { "поток $it" })
        return (listOf(head.joinToString(", ")) + calls).joinToString("\n")
    }

    /** Поля одного сообщения protobuf. */
    private class Fields(private val bytes: ByteArray) {
        private val numbers = HashMap<Int, Long>()
        private val parts = HashMap<Int, MutableList<ByteArray>>()
        private var at = 0

        init {
            while (at < bytes.size) {
                val key = varint()
                val field = (key ushr 3).toInt()
                when ((key and 7).toInt()) {
                    0 -> numbers[field] = varint()
                    1 -> at += 8
                    2 -> {
                        val size = varint().toInt()
                        require(size >= 0 && at + size <= bytes.size) { "запись оборвана" }
                        parts.getOrPut(field) { mutableListOf() }.add(bytes.copyOfRange(at, at + size))
                        at += size
                    }
                    5 -> at += 4
                    else -> error("незнакомое поле")
                }
            }
        }

        fun number(field: Int) = numbers[field] ?: 0
        fun all(field: Int): List<ByteArray> = parts[field].orEmpty()
        fun words(field: Int) = parts[field]?.last()?.decodeToString()
        fun inner(field: Int) = parts[field]?.last()?.let { Fields(it) }

        private fun varint(): Long {
            var value = 0L
            var shift = 0
            while (true) {
                val byte = bytes[at++].toLong()
                value = value or ((byte and 127) shl shift)
                if (byte >= 0) return value
                shift += 7
            }
        }
    }
}
