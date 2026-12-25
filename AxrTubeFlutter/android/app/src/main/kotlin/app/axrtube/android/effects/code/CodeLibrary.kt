package app.axrtube.android.effects.code

/** Законченный кусок кода. [mark] не зависит от версии приложения: прочитанное не повторится и после обновления. */
class CodePiece(
    val file: String,
    val lines: List<String>,
    /** Какие строки лежат внутри текста в тройных кавычках. */
    val quoted: Set<Int>,
) {
    /** В тройных кавычках лежит шейдер, а не просто текст: его строки кончаются точкой с запятой. */
    val isShader = quoted.any { lines[it].substringBefore("//").trimEnd().endsWith(";") }

    val mark: Int = lines.joinToString("\n").toByteArray().fold(-2_128_831_035) { sum, byte -> (sum xor (byte.toInt() and 0xFF)) * 16_777_619 }
}

/** На каком языке строка куска. */
fun CodePiece.tongue(line: Int) = when {
    line !in quoted -> CodeTongue.SWIFT
    isShader -> CodeTongue.SHADER
    else -> CodeTongue.TEXT
}

/** Собственный код приложения, разрезанный на куски. Архив собирает `Tools/pack_code.py`. */
class CodeLibrary(text: String) {
    val pieces: List<CodePiece> = text.split(DIVIDER).filter { it.isNotEmpty() }
        .flatMap { file -> file.split("\n").let { cut(it.drop(1), it.first()) } }
        .distinctBy { it.mark }

    /** Режет по пустым строкам: так кусок кончается вместе с мыслью. */
    private fun cut(lines: List<String>, file: String): List<CodePiece> {
        val pieces = mutableListOf<CodePiece>()
        var kept = mutableListOf<String>()
        var quoted = mutableSetOf<Int>()
        var isQuoted = false
        fun flush() {
            // Одни `import` и обрывки читать неинтересно.
            if (kept.size >= SHORTEST && kept.any { '{' in it || '=' in it }) {
                val indent = kept.minOf { line -> line.takeWhile { it == ' ' }.length }
                pieces += CodePiece(file, kept.map { it.drop(indent) }, quoted)
            }
            kept = mutableListOf()
            quoted = mutableSetOf()
        }
        for (line in lines) {
            if (line.isBlank()) {
                if (kept.size >= SHORTEST) flush()
                continue
            }
            if (skipped.any(line::startsWith)) continue
            if (kept.size >= LONGEST) flush()
            val turns = line.split("\"\"\"").size - 1
            if (isQuoted && turns == 0) quoted += kept.size
            if (turns % 2 != 0) isQuoted = !isQuoted
            kept += line
        }
        flush()
        return pieces
    }

    companion object {
        /** Файл в архиве начинается этим знаком и своим именем. */
        const val DIVIDER = '\u0001'
        private const val SHORTEST = 6
        private const val LONGEST = 26
        private val skipped = listOf("import ", "@testable", "#if os", "#endif")
    }
}
