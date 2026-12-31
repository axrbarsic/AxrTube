package app.axrtube.android.web

import android.net.Uri
import android.os.Message
import android.view.View
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient

/**
 * Новые окна. Ссылка, на которую человек нажал сам, открывается здесь же; окно, которое сайт
 * подсунул вместо неё, не открывается: обычно это реклама.
 */
class WebDoors(private val say: (String, Any?) -> Unit, private val isOurs: (String) -> Boolean, private val full: WebFull) :
    WebChromeClient() {
    override fun onShowCustomView(view: View, callback: CustomViewCallback) = full.show(view, callback)

    override fun onHideCustomView() = full.hide()

    override fun onProgressChanged(view: WebView, progress: Int) = say("progress", progress)

    override fun onReceivedTitle(view: WebView, title: String?) = say("title", title)

    override fun onCreateWindow(view: WebView, isDialog: Boolean, isUserGesture: Boolean, result: Message): Boolean {
        if (!isUserGesture) return false
        val touched = view.hitTestResult
        val link = touched.extra.takeIf { touched.type == WebView.HitTestResult.SRC_ANCHOR_TYPE }
        val isPicture = touched.type == WebView.HitTestResult.SRC_IMAGE_ANCHOR_TYPE
        // Адрес узнаёт только само новое окно: заводим невидимое, спрашиваем и сразу закрываем.
        val guest = WebView(view.context)
        guest.webViewClient = object : WebViewClient() {
            private var isAsked = false

            override fun shouldOverrideUrlLoading(guest: WebView, request: WebResourceRequest): Boolean {
                if (isAsked) return true
                isAsked = true
                val url = request.url.toString()
                when {
                    isOurs(url) -> Unit
                    !WebPages.isPage(url) -> Unit
                    !WebShield.isTrap(url, view.url) && (isPicture || mayOpen(url, link, view.url)) -> view.loadUrl(url)
                    else -> say("popup", null)
                }
                guest.post { guest.destroy() }
                return true
            }
        }
        (result.obj as WebView.WebViewTransport).webView = guest
        result.sendToTarget()
        return true
    }

    companion object {
        /** Нажатая ссылка или страница того же сайта. */
        fun mayOpen(url: String, link: String?, page: String?): Boolean =
            url.trimEnd('/') == link?.trimEnd('/') || (page != null && site(url) == site(page))

        private fun site(url: String) = Uri.parse(url).host?.split('.')?.takeLast(2)
    }
}
