package app.axrtube.android.web

import android.annotation.SuppressLint
import android.net.Uri
import android.webkit.CookieManager
import android.webkit.WebView
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import org.json.JSONObject

/** Видео на страницах: слушает наблюдателя, который живёт в каждой странице и каждом вложенном плеере. */
@SuppressLint("RequiresFeature")
class WebFilms(private val web: WebView, private val say: (String, Any?) -> Unit) {
    fun settle(watcher: String) {
        val isAble = WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT) &&
            WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER)
        if (!isAble || watcher.isEmpty()) return
        val everywhere = setOf("*")
        WebViewCompat.addWebMessageListener(web, ROAD, everywhere) { _, message, _, _, _ -> message.data?.let(::heard) }
        WebViewCompat.addDocumentStartJavaScript(web, watcher, everywhere)
    }

    private fun heard(text: String) {
        val about = runCatching { read(text) }.getOrNull() ?: return
        // Часть сайтов отдаёт видео только тому, кто вошёл.
        val url = about["url"] as? String
        val cookie = url?.takeIf { it.startsWith("http") && Uri.parse(it).host != null }?.let(CookieManager.getInstance()::getCookie)
        say("film", if (cookie == null) about else about + ("cookie" to cookie))
    }

    /** Просьба всем плеерам страницы, в том числе вложенным. */
    fun tell(word: String) = web.evaluateJavascript("postMessage('axr-$word', '*')", null)

    /** Готовое сообщение, уже в кавычках. */
    fun pass(text: String) = web.evaluateJavascript("postMessage($text, '*')", null)

    companion object {
        private const val ROAD = "axrFilm"

        fun read(text: String): Map<String, Any?> = JSONObject(text).let { about ->
            about.keys().asSequence().associateWith { key -> about.get(key).takeIf { it is String || it is Number || it is Boolean } }
        }
    }
}
