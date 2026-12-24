package app.axrtube.android

import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var player: PlayerChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        askForFastestScreen()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val channel = PlayerChannel(this).also { player = it }
        MethodChannel(messenger, "axrtube/player").setMethodCallHandler(channel)
        EventChannel(messenger, "axrtube/player/state").setStreamHandler(channel)
        EventChannel(messenger, "axrtube/spectrum").setStreamHandler(SpectrumChannel())
        channel.connect()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        player?.disconnect()
        player = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    /** Многие телефоны держат приложения на 60 Гц, пока те прямо не попросят больше. */
    private fun askForFastestScreen() {
        @Suppress("DEPRECATION")
        val screen = windowManager.defaultDisplay
        val now = screen.mode
        val fastest = screen.supportedModes
            .filter { it.physicalWidth == now.physicalWidth && it.physicalHeight == now.physicalHeight }
            .maxByOrNull { it.refreshRate } ?: return
        window.attributes = window.attributes.apply { preferredDisplayModeId = fastest.modeId }
    }
}
