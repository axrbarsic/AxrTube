package app.axrtube.android.effects.code

/** Чем слово кода отличается на вид. Номера те же, что ждёт `sheet_color.frag`. */
enum class CodeInk { PLAIN, KEYWORD, TYPE, CALL, STRING, NUMBER, COMMENT, SIGN }

/** Кусок слова одного цвета. */
data class CodeRun(val text: String, val ink: CodeInk)

/** Слово кода между пробелами: подсветка внутри него может меняться. [gap] — сколько пробелов перед ним. */
class CodeWord(val gap: Int, val runs: List<CodeRun>) {
    val length = runs.sumOf { it.text.length }
}

/** Разбирает Swift ровно настолько, чтобы его раскрасить. */
object CodeLexer {
    /** Длиннее слово не помещается в строку телефона и переносится частями. */
    const val WIDEST = 26

    private val keywords = (
        "actor any as associatedtype async await break case catch class continue convenience default defer deinit do else enum " +
            "extension fallthrough false fileprivate final for func get guard if import in indirect init inout internal is isolated " +
            "lazy let mutating nil nonisolated open operator override package private protocol public repeat required rethrows " +
            "return self Self set some static struct subscript super switch throw throws true try typealias unowned var weak where " +
            "while willSet didSet"
        ).split(" ").toSet()

    /** @param isQuoted строка лежит внутри текста в тройных кавычках. */
    fun words(line: String, isQuoted: Boolean = false): List<CodeWord> {
        val words = mutableListOf<CodeWord>()
        var current = mutableListOf<CodeRun>()
        var gap = 0
        fun flush() {
            if (current.isEmpty()) return
            words += pieces(CodeWord(gap, current))
            gap = 0
            current = mutableListOf()
        }
        for (run in if (isQuoted) listOf(CodeRun(line, CodeInk.STRING)) else runs(line)) {
            for (letter in run.text) {
                if (letter.isWhitespace()) {
                    flush()
                    gap += if (letter == '\t') 4 else 1
                } else if (current.lastOrNull()?.ink == run.ink) {
                    current[current.lastIndex] = CodeRun(current.last().text + letter, run.ink)
                } else {
                    current += CodeRun(letter.toString(), run.ink)
                }
            }
        }
        flush()
        return words
    }

    private fun runs(line: String): List<CodeRun> {
        val runs = mutableListOf<CodeRun>()
        var at = 0
        fun take(ink: CodeInk, fits: (Char) -> Boolean) {
            val from = at++
            while (at < line.length && fits(line[at])) at++
            runs += CodeRun(line.substring(from, at), ink)
        }
        while (at < line.length) {
            val letter = line[at]
            when {
                line.startsWith("//", at) -> {
                    runs += CodeRun(line.substring(at), CodeInk.COMMENT)
                    at = line.length
                }
                letter == '"' -> {
                    var isEscaped = false
                    var isOpen = true
                    take(CodeInk.STRING) { next ->
                        val fits = isOpen
                        if (!isEscaped && next == '"') isOpen = false
                        isEscaped = !isEscaped && next == '\\'
                        fits
                    }
                }
                letter == '@' || letter == '#' -> take(CodeInk.KEYWORD, ::isName)
                letter in '0'..'9' -> take(CodeInk.NUMBER) { it in '0'..'9' || it in 'a'..'f' || it in 'A'..'F' || it in "xo_." }
                isName(letter) -> {
                    val from = at
                    while (at < line.length && isName(line[at])) at++
                    val name = line.substring(from, at)
                    val isMember = from > 0 && line[from - 1] == '.'
                    runs += CodeRun(
                        name,
                        when {
                            !isMember && name in keywords -> CodeInk.KEYWORD
                            letter.isUpperCase() -> CodeInk.TYPE
                            line.getOrNull(at) == '(' -> CodeInk.CALL
                            else -> CodeInk.PLAIN
                        },
                    )
                }
                letter.isWhitespace() -> take(CodeInk.PLAIN) { it.isWhitespace() }
                else -> take(CodeInk.SIGN) { !isName(it) && !it.isWhitespace() && it !in "\"@#/" }
            }
        }
        return runs
    }

    private fun isName(letter: Char) = letter.isLetterOrDigit() || letter == '_' || letter == '$'

    /** Длинное слово вроде `player.currentItem?.loadedTimeRanges` делится по границам подсветки. */
    private fun pieces(word: CodeWord): List<CodeWord> {
        if (word.length <= WIDEST) return listOf(word)
        val parts = mutableListOf(mutableListOf<CodeRun>())
        for (run in word.runs) for (part in run.text.chunked(WIDEST)) {
            if (parts.last().sumOf { it.text.length } + part.length > WIDEST) parts += mutableListOf<CodeRun>()
            parts.last() += CodeRun(part, run.ink)
        }
        return parts.filter { it.isNotEmpty() }.mapIndexed { index, runs -> CodeWord(if (index == 0) word.gap else 0, runs) }
    }
}
