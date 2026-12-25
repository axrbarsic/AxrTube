package app.axrtube.android.effects.code

/** Чем слово кода отличается на вид. Порядок тот же, что у красок в `sheet_code.glsl`. */
enum class CodeInk {
    PLAIN, KEYWORD, FLOW, TYPE, CALL, STRING, NUMBER, COMMENT, SIGN, MEMBER, LABEL, ATTRIBUTE, BRACKET, CONSTANT, CASE;

    /** Так номер лежит рядом с буквами: ноль значит «краски нет». */
    val mark get() = ((ordinal + 1) * 16).toByte()
}

/** Кусок слова одного цвета. */
data class CodeRun(val text: String, val ink: CodeInk)

/** Слово кода между пробелами: подсветка внутри него может меняться. [gap] — сколько пробелов перед ним. */
class CodeWord(val gap: Int, val runs: List<CodeRun>) {
    val length = runs.sumOf { it.text.length }
}

/** Язык строки: внутри Swift-файлов лежат ещё и шейдеры, текстом в тройных кавычках. */
enum class CodeTongue { SWIFT, SHADER, TEXT }

/** Разбивает строку кода на слова для полотна. */
object CodeLexer {
    /** Длиннее слово не помещается в строку телефона и переносится частями. */
    const val WIDEST = 26

    fun words(line: String, tongue: CodeTongue = CodeTongue.SWIFT): List<CodeWord> {
        val words = mutableListOf<CodeWord>()
        var current = mutableListOf<CodeRun>()
        var gap = 0
        fun flush() {
            if (current.isEmpty()) return
            words += pieces(CodeWord(gap, current))
            gap = 0
            current = mutableListOf()
        }
        for (run in CodeColors.runs(line, tongue)) {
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
