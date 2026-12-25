package app.axrtube.android.effects.code

/** Раскрашивает строку, как редактор: переменные, свойства, вызовы, типы и подписи аргументов различаются. */
object CodeColors {
    private val flow = names("async await break case catch continue default defer do else fallthrough for guard if in repeat return switch throw throws rethrows try where while")
    private val constants = names("false nil self Self super true")
    private val swift = names(
        "actor any as associatedtype class convenience deinit enum extension fileprivate final func get import indirect init inout " +
            "internal is isolated lazy let mutating nonisolated open operator override package private protocol public required set " +
            "some static struct subscript typealias unowned var weak willSet didSet",
    )
    private val shader = names("constant const constexpr device fragment inline kernel namespace static struct thread threadgroup using vertex")
    private val shaderType = Regex("(void|bool|int|uint|half|float|short|ushort|char|uchar)([2-4](x[2-4])?)?|sampler|texture\\w+|array")

    private fun names(text: String) = text.split(" ").toSet()

    fun runs(line: String, tongue: CodeTongue = CodeTongue.SWIFT): List<CodeRun> {
        if (tongue == CodeTongue.TEXT) return listOf(CodeRun(line, CodeInk.STRING))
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
                letter == '"' -> at = quote(line, at, tongue, runs)
                letter == '@' || letter == '#' -> take(CodeInk.ATTRIBUTE, ::isName)
                letter in '0'..'9' -> take(CodeInk.NUMBER) { it in '0'..'9' || it in 'a'..'f' || it in 'A'..'F' || it in "xo_." }
                isName(letter) -> {
                    val from = at
                    while (at < line.length && isName(line[at])) at++
                    runs += CodeRun(line.substring(from, at), ink(line, from, at, tongue))
                }
                letter.isWhitespace() -> take(CodeInk.PLAIN) { it.isWhitespace() }
                letter in BRACKETS -> take(CodeInk.BRACKET) { it in BRACKETS }
                else -> take(CodeInk.SIGN) { !isName(it) && !it.isWhitespace() && it !in "\"@#/" && it !in BRACKETS }
            }
        }
        return runs
    }

    /** Чем красить имя: решают соседи слева и справа. */
    private fun ink(line: String, from: Int, to: Int, tongue: CodeTongue): CodeInk {
        val name = line.substring(from, to)
        val before = line.substring(0, from).trimEnd()
        val next = line.getOrNull(to)
        val isMember = from > 0 && line[from - 1] == '.' && !line.startsWith("..", maxOf(from - 2, 0))
        val isShader = tongue == CodeTongue.SHADER
        return when {
            isMember && next == '(' -> CodeInk.CALL
            // `.default` без хозяина слева — случай перечисления, `player.rate` — свойство.
            isMember -> when {
                name == "self" -> CodeInk.CONSTANT
                name[0].isUpperCase() -> CodeInk.TYPE
                from < 2 || !isName(line[from - 2]) && line[from - 2] !in ")]}?!>" -> CodeInk.CASE
                else -> CodeInk.MEMBER
            }
            // Подпись аргумента важнее ключевого слова: `for: url`, `in: view`.
            next == ':' && !isShader && name != "default" && (before.isEmpty() || before.last() in "(,") -> CodeInk.LABEL
            name in flow && (!isShader || name != "in") -> CodeInk.FLOW
            name in constants -> CodeInk.CONSTANT
            name in if (isShader) shader else swift -> CodeInk.KEYWORD
            isShader && shaderType.matches(name) || name[0].isUpperCase() -> CodeInk.TYPE
            next == '(' || before.endsWith("func") -> CodeInk.CALL
            else -> CodeInk.PLAIN
        }
    }

    /** Красит строку в кавычках; вставки `\(…)` внутри неё — снова код. Возвращает место за ней. */
    private fun quote(line: String, start: Int, tongue: CodeTongue, runs: MutableList<CodeRun>): Int {
        var from = start
        var at = start + 1
        while (at < line.length && line[at] != '"') {
            if (line[at] != '\\') {
                at++
                continue
            }
            val end = if (line.getOrNull(at + 1) == '(') closing(line, at + 1) else null
            if (end == null) {
                at += 2
                continue
            }
            runs += CodeRun(line.substring(from, at), CodeInk.STRING)
            runs += CodeRun("\\(", CodeInk.BRACKET)
            runs += runs(line.substring(at + 2, end), tongue)
            runs += CodeRun(")", CodeInk.BRACKET)
            at = end + 1
            from = at
        }
        at = minOf(at + 1, line.length)
        if (at > from) runs += CodeRun(line.substring(from, at), CodeInk.STRING)
        return at
    }

    /** Скобка, которая закрывает открытую в [open]. */
    private fun closing(line: String, open: Int): Int? {
        var depth = 0
        for (at in open until line.length) {
            if (line[at] == '(') depth++
            if (line[at] == ')' && --depth == 0) return at
        }
        return null
    }

    private fun isName(letter: Char) = letter.isLetterOrDigit() || letter == '_' || letter == '$'

    private const val BRACKETS = "()[]{}"
}
