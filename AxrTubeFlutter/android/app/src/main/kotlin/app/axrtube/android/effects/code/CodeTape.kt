package app.axrtube.android.effects.code

import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Бесконечная лента кода и курсор на ней. Куски выпадают случайно, и ни один не повторится, пока не прочитан весь код,
 * даже после перезапуска приложения. Полоса и весь экран читают одну ленту из разных потоков.
 */
class CodeTape(private val library: CodeLibrary, saved: ByteArray?, private val save: (ByteArray) -> Unit) {
    /** Где курсор: строка, слово в ней и сколько строк уже набрано. */
    data class Place(val line: Int, val word: Int, val count: Int)

    private val lines = mutableListOf<List<CodeWord>>()
    private var queue = mutableListOf<Int>()
    private val read = marks(saved ?: ByteArray(0)).toMutableSet()
    private var line = 0
    private var word = 0
    private var waited = 0.0

    init {
        fill(0)
    }

    val place get() = synchronized(this) { Place(line, word, lines.size) }

    /** Снимок строк: набор идёт в стороне, а лента тем временем растёт. */
    fun slice(range: IntRange): List<List<CodeWord>> = synchronized(this) { lines.slice(range) }

    /** Ведёт курсор, как глаз: короткое слово пробегает, на длинном и в конце строки задерживается. */
    fun advance(elapsed: Double) = synchronized(this) {
        waited += elapsed
        while (waited >= pause) {
            waited -= pause
            step()
        }
    }

    /** Сколько курсор стоит на нынешнем слове. */
    val pause: Double get() {
        val words = lines[line]
        return 0.055 + 0.011 * words[word].length + if (word == words.lastIndex) 0.09 else 0.0
    }

    private fun step() {
        if (word < lines[line].lastIndex) {
            word++
            return
        }
        line++
        word = 0
        if (lines.size < line + AHEAD) fill(line + 30)
    }

    private fun fill(line: Int) {
        while (lines.size < line + AHEAD) {
            val piece = next()
            lines += CodeLexer.words("// " + piece.file)
            piece.lines.forEachIndexed { index, text ->
                CodeLexer.words(text, isQuoted = index in piece.quoted).takeIf { it.isNotEmpty() }?.let { lines += it }
            }
        }
    }

    private fun next(): CodePiece {
        if (queue.isEmpty()) queue = library.pieces.indices.filter { library.pieces[it].mark !in read }.shuffled().toMutableList()
        if (queue.isEmpty()) {
            read.clear()
            queue = library.pieces.indices.shuffled().toMutableList()
        }
        val piece = library.pieces[queue.removeAt(queue.lastIndex)]
        read += piece.mark
        save(bytes(read))
        return piece
    }

    companion object {
        /** Столько строк лента держит впереди курсора: полотно успевает набрать их заранее. */
        const val AHEAD = 90

        fun bytes(marks: Set<Int>): ByteArray =
            ByteBuffer.allocate(marks.size * 4).order(ByteOrder.LITTLE_ENDIAN).also { list -> marks.forEach(list::putInt) }.array()

        fun marks(bytes: ByteArray): Set<Int> =
            ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN).let { list -> List(bytes.size / 4) { list.getInt() }.toSet() }
    }
}
