package app.axrtube.android.web

import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.util.Base64
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import java.io.ByteArrayInputStream
import java.io.File
import kotlin.concurrent.thread

/** Защита от рекламы: одна на все окна. Движок собирается один раз и потом только читает. */
object WebShield {
    @Volatile private var engine = 0L
    @Volatile var isOn = true
    @Volatile private var open = emptySet<String>()

    val isReady get() = engine != 0L && isOn

    /** Что решил человек: включена ли защита и на каких сайтах её нет. */
    fun settle(about: Any?) {
        val map = about as? Map<*, *> ?: return
        isOn = map["on"] != false
        open = (map["open"] as? List<*>).orEmpty().filterIsInstance<String>().toSet()
    }

    /** Собрать движок из списков, если они новее, и поставить на стражу. */
    fun prepare(folder: String, done: (Boolean) -> Unit) {
        if (!ShieldEngine.isHere) return done(false)
        thread(name = "shield", priority = Thread.MIN_PRIORITY) {
            val ready = File(folder, "engine.dat")
            var fresh = if (ready.exists()) ShieldEngine.open(folder) else 0L
            if (fresh == 0L && ShieldEngine.build(folder)) fresh = ShieldEngine.open(folder)
            // Прежний движок не закрываем: им прямо сейчас могут пользоваться страницы. Обновляется он раз в несколько дней.
            if (fresh != 0L) engine = fresh
            Handler(Looper.getMainLooper()).post { done(fresh != 0L) }
        }
    }

    private fun site(url: String?) = url?.let { Uri.parse(it).host }?.removePrefix("www.")

    fun guards(page: String?) = isReady && site(page) !in open

    fun page(url: String) = ShieldEngine.page(engine, url)

    fun names(about: String) = ShieldEngine.names(engine, about)

    /**
     * Страница рекламы: сайт уводит на неё сам или вместо ссылки, на которую нажали.
     * Правил для целых страниц в списках мало: чужой адрес, который не пустили бы и рамкой, — тоже реклама.
     */
    fun isTrap(url: String, page: String?) = page != null && site(url) != site(page) && guards(page) &&
        listOf("document", "subdocument").any { ShieldEngine.check(engine, url, page, it) != null }

    /** `null` — пусть грузится. */
    fun answer(request: WebResourceRequest, page: String?): WebResourceResponse? {
        val url = request.url.toString()
        if (request.isForMainFrame || page == null || !url.startsWith("http") || !guards(page)) return null
        val from = request.requestHeaders["Referer"]?.takeIf { it.startsWith("http") } ?: page
        for (kind in ShieldKinds.of(url, request.requestHeaders["Accept"], request.requestHeaders)) {
            val words = ShieldEngine.check(engine, url, from, kind) ?: continue
            return if (words.isEmpty()) nothing(kind) else instead(words)
        }
        return null
    }

    private val free = mapOf("Access-Control-Allow-Origin" to "*", "Cache-Control" to "no-store")

    private fun nothing(kind: String): WebResourceResponse {
        val isFrame = kind == "subdocument"
        val empty = ByteArrayInputStream(ByteArray(0))
        return WebResourceResponse(if (isFrame) "text/html" else "text/plain", "utf-8", if (isFrame) 200 else 403, "Blocked", free, empty)
    }

    /** Пустышка вместо рекламного файла: страница получает, что просила, и не ломается. */
    private fun instead(data: String): WebResourceResponse {
        val (about, text) = data.removePrefix("data:").split(',', limit = 2).let { it[0] to it.getOrElse(1) { "" } }
        val body = if (about.endsWith(";base64")) Base64.decode(text, Base64.DEFAULT) else Uri.decode(text).toByteArray()
        return WebResourceResponse(about.substringBefore(';'), "utf-8", 200, "OK", free, ByteArrayInputStream(body))
    }
}
