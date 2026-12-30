package app.axrtube.android.web

import android.graphics.Bitmap
import android.net.http.SslError
import android.webkit.RenderProcessGoneDetail
import android.webkit.SslErrorHandler
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient

/** Переходы по страницам. Ссылка на раздачу дальше экрана не уходит, чужие приложения сайт не открывает. */
class WebPages(
    private val say: (String, Any?) -> Unit,
    private val isOurs: (String) -> Boolean,
    private val shield: ShieldPage,
) : WebViewClient() {
    override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
        val url = request.url.toString()
        if (isOurs(url)) return true
        // Страница уводит на рекламу сама, без нажатия.
        if (request.isForMainFrame && !request.hasGesture() && !request.isRedirect && WebShield.isTrap(url, view.url)) {
            say("popup", null)
            return true
        }
        return !isPage(url)
    }

    override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest) = shield.answer(request)

    override fun onPageStarted(view: WebView, url: String, favicon: Bitmap?) {
        shield.started(url)
        say("started", null)
        tell(view)
    }

    override fun doUpdateVisitedHistory(view: WebView, url: String, isReload: Boolean) = tell(view)

    override fun onPageFinished(view: WebView, url: String) {
        tell(view)
        say("finished", null)
        // Только что могли войти: запоминаем сразу.
        WebWindows.saveSignIns()
    }

    private fun tell(view: WebView) = say(
        "page",
        mapOf(
            "url" to view.url, "title" to view.title, "back" to view.canGoBack(), "forward" to view.canGoForward(),
        ),
    )

    override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
        if (request.isForMainFrame) say("trouble", reason(error.errorCode, error.description.toString()))
    }

    override fun onReceivedSslError(view: WebView, handler: SslErrorHandler, error: SslError) {
        handler.cancel()
        if (error.url == view.url || view.url == null) say("trouble", "У сайта неверный сертификат, входить туда опасно")
    }

    /** Страница съела всю память. Без этого ответа система закрыла бы всё приложение. */
    override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
        say("gone", null)
        return true
    }

    companion object {
        fun isPage(url: String) = listOf("http:", "https:", "about:", "data:", "blob:", "javascript:").any { url.startsWith(it, true) }

        fun reason(code: Int, words: String) = when (code) {
            WebViewClient.ERROR_HOST_LOOKUP -> "Такого сайта нет, или пропал интернет"
            WebViewClient.ERROR_CONNECT, WebViewClient.ERROR_IO -> "Сайт не отвечает. Его могли закрыть здесь"
            WebViewClient.ERROR_TIMEOUT -> "Сайт слишком долго молчит"
            WebViewClient.ERROR_FAILED_SSL_HANDSHAKE -> "Защищённое соединение с сайтом не получилось"
            WebViewClient.ERROR_TOO_MANY_REQUESTS -> "Слишком много запросов, подождите минуту"
            else -> "Страница не открылась: $words"
        }
    }
}
