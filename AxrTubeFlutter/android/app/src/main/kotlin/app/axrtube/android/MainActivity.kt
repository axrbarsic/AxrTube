package app.axrtube.android

import android.content.Intent
import android.content.res.Configuration
import android.os.Bundle
import app.axrtube.android.effects.EffectChannel
import app.axrtube.android.streams.StreamChannel
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var player: PlayerChannel? = null
    private var effects: EffectChannel? = null
    private val links = LinkChannel()
    private val floating = FloatingWindow(this)
    private val files = FileSaver(this)
    private val voice = VoiceChannel(this)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        askForFastestScreen()
        // После поворота или возврата из памяти система присылает прежнюю ссылку ещё раз.
        if (savedInstanceState == null) links.receive(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        links.receive(intent)
    }

    @Deprecated("Другого способа у FlutterActivity нет")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        if (!files.answer(requestCode, resultCode, data)) super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        if (!voice.answered(requestCode, grantResults)) super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        floating.leaving()
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        floating.changed(isInPictureInPictureMode)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val channel = PlayerChannel(this, flutterEngine.renderer).also { player = it }
        val commands = MethodChannel(messenger, "axrtube/player")
        commands.setMethodCallHandler(channel)
        QueuePlayer.turn = { commands.invokeMethod("turn", it) }
        MethodChannel(messenger, "axrtube/streams").setMethodCallHandler(StreamChannel(applicationContext))
        EventChannel(messenger, "axrtube/voice").setStreamHandler(voice)
        EventChannel(messenger, "axrtube/links").setStreamHandler(links)
        EventChannel(messenger, "axrtube/player/state").setStreamHandler(channel)
        EventChannel(messenger, "axrtube/scope").setStreamHandler(ScopeChannel())
        effects = EffectChannel(applicationContext, messenger, flutterEngine.renderer)
        MethodChannel(messenger, "axrtube/device").setMethodCallHandler(DeviceChannel(applicationContext, floating, files))
        EventChannel(messenger, "axrtube/floating").setStreamHandler(floating)
        channel.connect()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        QueuePlayer.turn = null
        effects?.release()
        effects = null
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
