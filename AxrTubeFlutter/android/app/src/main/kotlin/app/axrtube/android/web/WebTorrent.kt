package app.axrtube.android.web

import android.os.Handler
import android.os.Looper
import android.webkit.CookieManager
import android.webkit.WebView
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/** Раздачи со страниц: ссылка magnet и файл .torrent сразу уходят в плеер, в «Загрузки» ничего не складывается. */
class WebTorrent(private val web: WebView, private val say: (String, Any?) -> Unit) {
    private val hands = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    /** Ссылка magnet: странице её открывать незачем. */
    fun isOurs(url: String): Boolean {
        if (!url.startsWith("magnet:", ignoreCase = true)) return false
        say("torrent", url)
        return true
    }

    /** Сайт отдаёт файл. Берём его теми же входом и браузером, что и страница: чужому сайт файла не даст. */
    fun fetch(url: String, agent: String?, disposition: String?, type: String?) {
        if (!mayBeTorrent(url, disposition, type)) return say("note", "Браузер открывает только раздачи: другие файлы он не качает")
        val page = web.url
        say("fetching", null)
        hands.execute {
            val file = runCatching { load(url, agent, page) }
            main.post {
                file.onSuccess { say("torrent", it) }
                    .onFailure { say("note", (it as? NotTorrent)?.message ?: "Файл с сайта не скачался. Попробуйте ещё раз") }
            }
        }
    }

    /** По переадресации идём сами: вход одного сайта не должен попасть к другому. */
    private fun load(url: String, agent: String?, page: String?): ByteArray {
        var place = URL(url)
        repeat(HOPS) {
            val road = place.openConnection() as? HttpURLConnection ?: throw NotTorrent("Этот файл браузер взять не может")
            road.instanceFollowRedirects = false
            road.connectTimeout = 20_000
            road.readTimeout = 20_000
            agent?.let { road.setRequestProperty("User-Agent", it) }
            CookieManager.getInstance().getCookie(place.toString())?.let { road.setRequestProperty("Cookie", it) }
            page?.takeIf { it.startsWith("http") && URL(it).host == place.host }
                ?.let { road.setRequestProperty("Referer", it.substringBefore('#')) }
            try {
                val code = road.responseCode
                val next = road.getHeaderField("Location")
                if (code !in 300..399 || next == null) {
                    if (code !in 200..299) throw NotTorrent("Сайт не отдал файл: ошибка $code")
                    return check(road.inputStream.use(::read))
                }
                if (next.startsWith("magnet:")) return next.toByteArray()
                place = URL(place, next)
            } finally {
                road.disconnect()
            }
        }
        throw NotTorrent("Сайт гоняет по кругу и файл не отдаёт")
    }

    fun close() {
        hands.shutdownNow()
    }

    class NotTorrent(words: String) : IOException(words)

    companion object {
        private const val MOST = 16 shl 20
        private const val HOPS = 6
        private val vague = listOf("octet-stream", "force-download", "x-download", "application/download")

        /** Часть сайтов не говорит, что это за файл: тогда смотрим внутрь. */
        fun mayBeTorrent(url: String, disposition: String?, type: String?): Boolean {
            val names = "$url ${disposition.orEmpty()}".lowercase()
            val kind = type.orEmpty().lowercase()
            if ("bittorrent" in kind || ".torrent" in names) return true
            return url.startsWith("http", true) && (kind.isEmpty() || vague.any { it in kind }) &&
                listOf(".apk", ".zip", ".rar", ".exe", ".mkv", ".mp4", ".avi").none { it in names }
        }

        /** Внутри .torrent всегда словарь с описанием раздачи. */
        fun check(file: ByteArray): ByteArray {
            if (file.size > MOST) throw NotTorrent("Это не файл .torrent")
            val text = String(file, Charsets.ISO_8859_1)
            if (text.startsWith("d") && "4:info" in text) return file
            throw NotTorrent(
                if (text.trimStart().startsWith("<")) "Вместо файла сайт прислал страницу: возможно, нужно войти" else "Это не файл .torrent",
            )
        }

        private fun read(stream: InputStream): ByteArray {
            val out = java.io.ByteArrayOutputStream()
            val part = ByteArray(64 * 1024)
            while (out.size() <= MOST) {
                val count = stream.read(part)
                if (count < 0) break
                out.write(part, 0, count)
            }
            return out.toByteArray()
        }
    }
}
