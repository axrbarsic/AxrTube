package app.axrtube.android.effects

/** Тексты для видеочипа. Строка `#include имя` заменяется содержимым файла. */
class ShaderFiles(private val read: (String) -> String) {
    fun source(name: String) = "#version 300 es\n" + open(name)

    private fun open(name: String): String = read(name).lines().joinToString("\n") { line ->
        if (line.startsWith(INCLUDE)) open(line.removePrefix(INCLUDE).trim()) else line
    }

    private companion object {
        const val INCLUDE = "#include "
    }
}
