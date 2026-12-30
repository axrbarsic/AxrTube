package app.axrtube.android.web

import android.annotation.SuppressLint
import android.app.Activity
import android.graphics.Color
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.Paint
import android.os.Build
import android.os.Bundle
import android.view.ContextThemeWrapper
import android.view.View
import android.webkit.CookieManager
import android.webkit.WebSettings
import android.webkit.WebView
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.platform.PlatformView

/** Одно окно браузера: страница и просьбы экрана. */
@SuppressLint("SetJavaScriptEnabled")
class WebWindow(activity: Activity, private val channel: MethodChannel, about: Map<*, *>) :
    PlatformView, MethodChannel.MethodCallHandler {
    private val isDark = about["style"] == "dark" || about["style"] == "matrix"

    /** Тёмный вид сайту подсказывает тема окна, в котором он открыт. */
    private val web = WebView(
        ContextThemeWrapper(
            activity,
            if (isDark) android.R.style.Theme_DeviceDefault_NoActionBar else android.R.style.Theme_DeviceDefault_Light_NoActionBar,
        ),
    )
    private val torrents = WebTorrent(web, ::say)
    private val films = WebFilms(web, ::say)
    private val full = WebFull(activity, ::say)
    private val shield = ShieldPage(web)
    private var isClosed = false
    private var isGone = false

    init {
        WebWindows.isUsed = true
        web.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            // Старые сайты без телефонного вида помещаются целиком, дальше их увеличивают пальцами.
            useWideViewPort = true
            loadWithOverviewMode = true
            builtInZoomControls = true
            displayZoomControls = false
            mixedContentMode = WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE
            // Чужие окна не открываются сами: решает [WebDoors].
            setSupportMultipleWindows(true)
            javaScriptCanOpenWindowsAutomatically = false
            allowFileAccess = false
            allowContentAccess = false
            setGeolocationEnabled(false)
            if (Build.VERSION.SDK_INT >= 33) isAlgorithmicDarkeningAllowed = isDark
        }
        // Вход на части сайтов идёт через соседний адрес: без этого он бы не запоминался.
        CookieManager.getInstance().setAcceptThirdPartyCookies(web, true)
        web.importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_YES
        web.setBackgroundColor(if (isDark) DARK else Color.WHITE)
        if (about["style"] == "matrix") web.setLayerType(View.LAYER_TYPE_HARDWARE, Paint().apply { colorFilter = green })
        web.webViewClient = WebPages(::say, torrents::isOurs, shield)
        web.webChromeClient = WebDoors(::say, torrents::isOurs, full)
        web.setDownloadListener { url, agent, disposition, type, _ -> torrents.fetch(url, agent, disposition, type) }
        WebShield.settle(about["shield"])
        // Защита первой: заплатки и наблюдатель должны встать раньше страницы.
        shield.settle(about["guard"] as? String ?: "")
        films.settle(about["watcher"] as? String ?: "")
        channel.setMethodCallHandler(this)
        val kept = WebWindows.kept
        if (about["resumes"] != true || kept == null || web.restoreState(kept) == null) web.loadUrl(about["url"] as String)
    }

    override fun getView(): View = web

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "go" -> web.loadUrl(call.arguments as String)
            "back" -> web.goBack()
            "forward" -> web.goForward()
            "reload" -> web.reload()
            "stop" -> web.stopLoading()
            "shield" -> {
                WebShield.settle(call.arguments)
                shield.forget()
                web.reload()
            }
            "ask" -> films.tell("tell")
            "pass" -> films.pass(call.arguments as String)
            // Видео ушло на телевизор: здесь оно закрывает полный экран и замолкает.
            "calm" -> {
                full.hide()
                films.tell("calm")
            }
            "shrink" -> full.hide()
            "keep" -> keep()
            // Пока страницу не видно, она не играет и не считает.
            "rest" -> if (call.arguments == true) web.onPause() else web.onResume()
            else -> return result.notImplemented()
        }
        result.success(null)
    }

    private fun keep() {
        WebWindows.kept = Bundle().also(web::saveState)
        WebWindows.saveSignIns()
    }

    private fun say(what: String, about: Any?) {
        if (what == "gone") isGone = true
        if (!isClosed) channel.invokeMethod(what, about)
    }

    override fun dispose() {
        if (isClosed) return
        if (!isGone) keep()
        full.hide()
        isClosed = true
        channel.setMethodCallHandler(null)
        torrents.close()
        web.stopLoading()
        web.destroy()
    }

    private companion object {
        val DARK = Color.rgb(15, 15, 15)

        /**
         * «Матрица»: яркость остаётся, а цвет один, зелёный. Белое становится цветом текста этой темы (#96F5AE).
         * Тёмно-серый фон, который даёт сайтам система, опускается до почти чёрного фона приложения, а тёмные тона зеленее.
         */
        val green = ColorMatrixColorFilter(
            ColorMatrix(floatArrayOf(*tint(0.66f, 0.07f), *tint(1.02f, 0.06f), *tint(0.73f, 0.05f), 0f, 0f, 0f, 1f, 0f)),
        )

        fun tint(share: Float, less: Float) = floatArrayOf(0.30f * share, 0.59f * share, 0.11f * share, 0f, -255f * less)
    }
}
