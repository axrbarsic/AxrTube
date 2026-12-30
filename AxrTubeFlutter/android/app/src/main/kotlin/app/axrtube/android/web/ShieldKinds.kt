package app.axrtube.android.web

/** Чем для страницы будет этот запрос. Сама система говорит только, что страница готова принять. */
object ShieldKinds {
    private val scripts = setOf("js", "mjs")
    private val pictures = setOf("png", "jpg", "jpeg", "gif", "webp", "svg", "avif", "ico", "bmp")
    private val films = setOf("mp4", "webm", "mp3", "m4a", "m4s", "ogg", "ts", "m3u8", "mpd", "aac")
    private val letters = setOf("woff", "woff2", "ttf", "otf")

    /** Не знаем точно — спрашиваем про самые вероятные виды по очереди. */
    fun of(url: String, accept: String?, headers: Map<String, String>): List<String> {
        val takes = accept.orEmpty()
        val ending = url.substringBefore('?').substringBefore('#').substringAfterLast('/').substringAfterLast('.', "").lowercase()
        return when {
            headers.keys.any { it.equals("X-Requested-With", true) && headers[it] == "XMLHttpRequest" } -> listOf("xmlhttprequest")
            takes.startsWith("text/html") -> listOf("subdocument")
            takes.startsWith("text/css") || ending == "css" -> listOf("stylesheet")
            takes.startsWith("image/") || ending in pictures -> listOf("image")
            ending in scripts -> listOf("script")
            ending in films -> listOf("media", "xmlhttprequest")
            ending in letters -> listOf("font")
            else -> listOf("script", "xmlhttprequest")
        }
    }
}
