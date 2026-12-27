package app.axrtube.android.film

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.annotation.RequiresApi
import java.io.FileInputStream
import java.io.IOException

/** Раздача фильма телевизору. Живёт дольше экрана: приложение можно свернуть, а телефон погасить. */
@RequiresApi(33)
class FilmShare private constructor(private val context: Context) {
    class Net(val name: String, val secret: String, val frequency: Int)

    private val clock = Handler(Looper.getMainLooper())
    private val guest = PhoneGuest(context)
    private var server: FilmServer? = null
    private var net: Net? = null
    private var gone = 0

    /** Входит в сеть телевизора и открывает файл. Телевизору нужны адрес, порт и разовый ключ. */
    fun start(film: Uri, title: String, net: Net, done: (Map<String, Any>?, String?) -> Unit) {
        FilmService.start(context, title)
        guest.join(net.name, net.secret, net.frequency) { place, reason ->
            if (place == null) {
                stop()
                return@join done(null, reason)
            }
            server?.close()
            val opened = runCatching { FilmServer(place.address) { open(film) } }.getOrElse {
                stop()
                return@join done(null, "файл не раздаётся: ${it.message}")
            }
            server = opened
            this.net = net
            gone = 0
            clock.removeCallbacks(watch)
            clock.postDelayed(watch, EVERY)
            done(
                mapOf(
                    "address" to place.address.hostAddress!!, "port" to opened.port, "key" to opened.key,
                    "frequency" to place.frequency,
                ),
                null,
            )
        }
    }

    private fun open(film: Uri): FileInputStream =
        context.contentResolver.openAssetFileDescriptor(film, "r")?.createInputStream() ?: throw IOException("файла нет")

    /** Телефон отошёл и вернулся: входим снова. Телевизор молчит слишком долго — раздача кончается сама. */
    private val watch = object : Runnable {
        override fun run() {
            val net = net ?: return
            val server = server ?: return
            if (server.silence > LONGEST || gone >= TURNS) return stop()
            guest.join(net.name, net.secret, net.frequency) { place, _ ->
                gone = if (place == null) gone + 1 else 0
                if (this@FilmShare.server === server) clock.postDelayed(this, EVERY + gone * EVERY)
            }
        }
    }

    fun stop() {
        clock.removeCallbacks(watch)
        server?.close()
        server = null
        net = null
        guest.close()
        FilmService.stop(context)
    }

    companion object {
        private const val EVERY = 10_000L
        private const val TURNS = 12
        private const val LONGEST = 2 * 60 * 60 * 1000L
        private var known: FilmShare? = null

        /** Звать из главного потока. */
        fun of(context: Context) = known ?: FilmShare(context.applicationContext).also { known = it }

        fun stopIfAny() {
            known?.stop()
        }
    }
}
