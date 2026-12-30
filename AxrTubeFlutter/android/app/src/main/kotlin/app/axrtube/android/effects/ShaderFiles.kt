package app.axrtube.android.effects

/** Тексты для видеочипа. Строка `#include имя` заменяется содержимым файла. */
class ShaderFiles(
    /** Видеочип телевизора вдесятеро слабее телефонного: ему те же картины, но посчитанные проще. */
    val isLight: Boolean = false,
    private val read: (String) -> String,
) {
    fun source(name: String) = "#version 300 es\n" + (if (isLight) "#define LIGHT\n" else "") + open(name)

    private fun open(name: String): String = read(name).lines().joinToString("\n") { line ->
        if (line.startsWith(INCLUDE)) open(line.removePrefix(INCLUDE).trim()) else line
    }

    private companion object {
        const val INCLUDE = "#include "
    }
}
