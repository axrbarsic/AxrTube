package app.axrtube.android

import android.app.UiModeManager
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import androidx.core.content.FileProvider
import app.axrtube.android.torrent.TorrentGate
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest

/** То, что знает только система: папка приложения, свободное место, сеть, защищённое хранилище. */
class DeviceChannel(
    private val context: Context,
    private val floating: FloatingWindow,
    private val files: FileSaver,
    private val keepScreenOn: (Boolean) -> Unit,
) : MethodChannel.MethodCallHandler {
    private val secrets = SecretStore(context)

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "folder" -> result.success(context.filesDir.path)
            "isTelevision" -> result.success(isTelevision())
            "keepScreenOn" -> {
                keepScreenOn(call.arguments as Boolean)
                result.success(null)
            }
            "comeForward" -> {
                Forward.come(context)
                result.success(null)
            }
            "programs" -> result.success(context.applicationInfo.nativeLibraryDir)
            "freeSpace" -> result.success(context.filesDir.usableSpace)
            "footprint" -> DiskUse.measure(context) { result.success(it) }
            "isUnmetered" -> result.success(isUnmetered())
            "tunnel" -> result.success(TorrentGate.tunnel(context))
            "readSecret" -> result.success(secrets.read(call.arguments as String))
            "writeSecret" -> result.success(secrets.write(call.argument<String>("name")!!, call.argument("value")))
            "sha256" -> result.success(sha256(call.arguments as String))
            "keepAlive" -> {
                DownloadService.set(context, call.arguments as Boolean)
                result.success(null)
            }
            "allowFloating" -> {
                floating.allow(call.arguments as Double?)
                result.success(null)
            }
            "float" -> result.success(floating.enter())
            "openPage" -> result.success(open(call.arguments as String))
            "install" -> {
                install(File(call.arguments as String))
                result.success(null)
            }
            "exits" -> result.success(LastExit.read(context, (call.arguments as? Number)?.toLong() ?: 0))
            "farewells" -> result.success(Farewell.take(context))
            "shareFiles" -> {
                shareFiles(call.arguments as List<*>)
                result.success(null)
            }
            "save" -> files.save(call, result)
            "share" -> {
                val text = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, call.arguments as String)
                context.startActivity(Intent.createChooser(text, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun shareFiles(paths: List<*>) {
        val links = ArrayList(paths.map { FileProvider.getUriForFile(context, "${context.packageName}.files", File(it as String)) })
        val isFilm = paths.all { (it as String).endsWith(".mp4") }
        val send = Intent(Intent.ACTION_SEND_MULTIPLE).setType(if (isFilm) "video/mp4" else "text/plain")
            .putParcelableArrayListExtra(Intent.EXTRA_STREAM, links)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        if (!isFilm) send.putExtra(Intent.EXTRA_SUBJECT, "AxrTube: журнал Android")
        // Право читать файлы передаётся вместе с этим списком.
        send.clipData = ClipData.newRawUri(null, links.first()).apply { links.drop(1).forEach { addItem(ClipData.Item(it)) } }
        context.startActivity(
            Intent.createChooser(send, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION),
        )
    }

    /** Дальше спрашивает и ставит сама система. */
    private fun install(file: File) {
        val link = FileProvider.getUriForFile(context, "${context.packageName}.files", file)
        context.startActivity(
            Intent(Intent.ACTION_VIEW).setDataAndType(link, "application/vnd.android.package-archive")
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION),
        )
    }

    private fun isUnmetered(): Boolean {
        val network = context.getSystemService(ConnectivityManager::class.java)
        val now = network.getNetworkCapabilities(network.activeNetwork) ?: return false
        return now.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
    }

    private fun isTelevision(): Boolean =
        context.getSystemService(UiModeManager::class.java).currentModeType == Configuration.UI_MODE_TYPE_TELEVISION ||
            context.packageManager.hasSystemFeature("amazon.hardware.fire_tv")

    private fun sha256(text: String): String =
        MessageDigest.getInstance("SHA-256").digest(text.toByteArray()).joinToString("") { "%02x".format(it) }

    private fun open(address: String): Boolean = try {
        context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(address)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        true
    } catch (_: ActivityNotFoundException) {
        false
    }
}
