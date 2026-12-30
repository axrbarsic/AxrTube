package app.axrtube.android.web

import android.app.Activity
import android.content.Context
import android.os.Bundle
import android.webkit.CookieManager
import android.webkit.WebStorage
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/** Окна встроенного браузера. Входы на сайты общие для всех окон и лежат в памяти приложения. */
class WebWindows(private val activity: Activity, private val messenger: BinaryMessenger) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE), MethodChannel.MethodCallHandler {
    init {
        MethodChannel(messenger, "axrtube/web").setMethodCallHandler(this)
    }

    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        WebWindow(activity, MethodChannel(messenger, "axrtube/web/$viewId"), args as Map<*, *>)

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "shield") return WebShield.prepare(call.arguments as String, result::success)
        if (call.method != "forget") return result.notImplemented()
        kept = null
        WebStorage.getInstance().deleteAllData()
        CookieManager.getInstance().removeAllCookies { result.success(null) }
    }

    companion object {
        /** Где остановились: страница и путь назад. Живёт, пока живо приложение. */
        var kept: Bundle? = null

        /** Браузер пишет входы на диск с задержкой: перед уходом с экрана просим сразу. */
        fun saveSignIns() {
            if (isUsed) CookieManager.getInstance().flush()
        }

        var isUsed = false
    }
}
