package app.axrtube.android.film

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Фильмы с телефона на телевизор: выбор файла, прямая сеть и раздача. */
class FilmChannel(private val activity: Activity, messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {
    private val picker = FilmPicker(activity)
    private val group = TvGroup(activity.applicationContext)
    private var asking: (() -> Unit)? = null

    init {
        MethodChannel(messenger, "axrtube/film").setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pick" -> picker.pick(result)
            "host" -> allowed { group.open { net, reason -> answer(result, net, reason) } }
            "door" -> FilmDoor.open().let { result.success(mapOf("port" to it.port, "key" to it.key)) }
            "unhost" -> {
                FilmDoor.shut()
                group.close()
                result.success(null)
            }
            "lend" -> if (Build.VERSION.SDK_INT < 33) {
                result.error("film", "Для фильмов на телевизоре нужен Android 13 или новее", null)
            } else {
                allowed { lend(call, result) }
            }
            "unlend" -> {
                if (Build.VERSION.SDK_INT >= 33) FilmShare.stopIfAny()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    @androidx.annotation.RequiresApi(33)
    private fun lend(call: MethodCall, result: MethodChannel.Result) {
        if (activity.checkSelfPermission(NEARBY) != PackageManager.PERMISSION_GRANTED) {
            return result.error("film", "Разрешите приложению устройства поблизости", null)
        }
        val net = FilmShare.Net(call.argument("name")!!, call.argument("secret")!!, call.argument("frequency") ?: 0)
        val film = android.net.Uri.parse(call.argument("uri"))
        FilmShare.of(activity).start(film, call.argument<String>("title").orEmpty(), net) { place, reason ->
            answer(result, place, reason)
        }
    }

    private fun answer(result: MethodChannel.Result, good: Map<String, Any>?, reason: String?) =
        if (good != null) result.success(good) else result.error("film", reason, null)

    /** Разрешение из той же группы, что и у Bluetooth: обычно система даёт его молча. */
    private fun allowed(work: () -> Unit) {
        if (Build.VERSION.SDK_INT < 33 || activity.checkSelfPermission(NEARBY) == PackageManager.PERMISSION_GRANTED) return work()
        asking = work
        activity.requestPermissions(arrayOf(NEARBY), REQUEST)
    }

    fun answered(request: Int): Boolean {
        if (request != REQUEST) return false
        asking?.invoke()
        asking = null
        return true
    }

    fun answer(request: Int, code: Int, data: Intent?) = picker.answer(request, code, data)

    fun close() {
        FilmDoor.shut()
        group.close()
    }

    private companion object {
        const val REQUEST = 48
        const val NEARBY = Manifest.permission.NEARBY_WIFI_DEVICES
    }
}
