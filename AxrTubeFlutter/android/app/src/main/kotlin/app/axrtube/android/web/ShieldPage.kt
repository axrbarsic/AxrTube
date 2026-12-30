package app.axrtube.android.web

import android.annotation.SuppressLint
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import androidx.webkit.ScriptHandler
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import org.json.JSONObject

/** Защита одного окна: запросы страницы, спрятанные блоки и заплатки для плееров, вставленные раньше кода самой страницы. */
@SuppressLint("RequiresFeature")
class ShieldPage(private val web: WebView) {
    @Volatile private var page: String? = null
    private val isAble = WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT) &&
        WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER)
    private val patched = ConcurrentHashMap.newKeySet<String>()
    private val patches = mutableListOf<ScriptHandler>()
    private val main = Handler(Looper.getMainLooper())

    fun settle(guard: String) {
        if (!isAble || guard.isEmpty() || !ShieldEngine.isHere) return
        val everywhere = setOf("*")
        WebViewCompat.addWebMessageListener(web, ROAD, everywhere) { _, message, _, _, reply ->
            val about = runCatching { JSONObject(message.data ?: "") }.getOrNull() ?: return@addWebMessageListener
            val back = answer(about) ?: "null"
            reply.postMessage("""{"id":${about.optInt("id")},"back":$back}""")
        }
        WebViewCompat.addDocumentStartJavaScript(web, guard, everywhere)
    }

    private fun answer(about: JSONObject): String? = when {
        !WebShield.guards(page) -> null
        about.optString("what") == "page" -> WebShield.page(about.optString("url"))
        about.optString("what") == "names" -> WebShield.names(about.toString())
        else -> null
    }

    fun started(url: String?) {
        page = url
    }

    /** Зовёт система из своего потока. */
    fun answer(request: WebResourceRequest): WebResourceResponse? {
        val url = request.url.toString()
        if (request.isForMainFrame) page = url
        val isPage = request.isForMainFrame || request.requestHeaders["Accept"].orEmpty().startsWith("text/html")
        val blocked = WebShield.answer(request, page)
        if (blocked == null && isPage) patch(url)
        return blocked
    }

    /** Заплатка должна встать раньше, чем страница начнётся: ждём, пока окно её примет. */
    private fun patch(url: String) {
        if (!isAble || !WebShield.guards(page)) return
        val place = Uri.parse(url)
        val site = "${place.scheme}://${place.authority}"
        if (place.scheme?.startsWith("http") != true || place.host == null || !patched.add(site)) return
        val script = JSONObject(WebShield.page(url)).optString("script")
        if (script.isEmpty()) return
        val done = CountDownLatch(1)
        main.post {
            runCatching { patches += WebViewCompat.addDocumentStartJavaScript(web, wrap(script), setOf(site)) }
            done.countDown()
        }
        done.await(1, TimeUnit.SECONDS)
    }

    /** Человек включил или выключил защиту: заплатки ставим заново, уже по-новому. */
    fun forget() {
        patches.forEach { it.remove() }
        patches.clear()
        patched.clear()
    }

    companion object {
        private const val ROAD = "axrShield"

        /** Сбой одной заплатки страницу ломать не должен. */
        fun wrap(script: String) = "(() => { try {\n$script\n} catch (_) {} })();"
    }
}
