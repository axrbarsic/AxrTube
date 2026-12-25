package app.axrtube.android.streams

/** Общий список качеств ролика. Без сети в нём должно остаться только то, что лежит на телефоне. */
object MasterText {
    private val address = Regex("URI=\"([^\"]+)\"")

    /** [bytes] отвечает, сколько скачано по адресу списка дорожки; ноль — дорожки нет. */
    fun keptOnly(text: String, bytes: (String) -> Long): String {
        val lines = text.lines().map(String::trim).filter(String::isNotEmpty)
        val pictures = lines.indices.filter { lines[it].startsWith("#EXT-X-STREAM-INF:") && it + 1 < lines.size }
        // Из нескольких качеств берём самое докачанное, при равенстве лучшее по порядку списка.
        val best = pictures.filter { bytes(lines[it + 1]) > 0 }.reversed().maxByOrNull { bytes(lines[it + 1]) } ?: return text
        return buildList {
            for ((index, line) in lines.withIndex()) {
                val isPicture = index in pictures || index - 1 in pictures
                val isKept = when {
                    isPicture -> index == best || index == best + 1
                    line.startsWith("#EXT-X-MEDIA:") -> address.find(line)?.let { bytes(it.groupValues[1]) > 0 } ?: true
                    line.startsWith("#EXT-X-I-FRAME") -> false
                    else -> true
                }
                if (isKept) add(line)
            }
        }.joinToString("\n", postfix = "\n")
    }
}
