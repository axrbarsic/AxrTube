package app.axrtube.android

import android.content.Intent
import android.content.res.Configuration
import android.os.Bundle
import android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON as KEEP_SCREEN_ON
import androidx.lifecycle.Lifecycle
import app.axrtube.android.air.AirChannel
import app.axrtube.android.dub.DubChannel
import app.axrtube.android.dub.EarChannel
import app.axrtube.android.effects.EffectChannel
import app.axrtube.android.effects.EffectWindows
import app.axrtube.android.effects.UnderScreen
import app.axrtube.android.film.FilmChannel
import app.axrtube.android.parcel.ParcelChannel
import app.axrtube.android.streams.StreamChannel
import app.axrtube.android.tale.TaleChannel
import app.axrtube.android.talk.CrowdChannel
import app.axrtube.android.talk.TalkChannel
import app.axrtube.android.torrent.TorrentChannel
import app.axrtube.android.web.WebWindows
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.FlutterActivityLaunchConfigs.BackgroundMode
import io.flutter.embedding.android.FlutterSurfaceView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var player: PlayerChannel? = null
    private var effects: EffectChannel? = null
    private var beacon: BeaconChannel? = null
    private var air: AirChannel? = null
    private var films: FilmChannel? = null
    private var torrents: TorrentChannel? = null
    private var parcels: ParcelChannel? = null
    private var dub: DubChannel? = null
    private var ears: EarChannel? = null
    private var tale: TaleChannel? = null
    private var crowd: CrowdChannel? = null
    private var talk: TalkChannel? = null
    private var isGuest = false
    private val fastScreen = FastScreen(this)
    private val links = LinkChannel()
    private val floating = FloatingWindow(this)
    private val files = FileSaver(this)
    private val voice = VoiceChannel(this)

    override fun onCreate(savedInstanceState: Bundle?) {
        screens++
        super.onCreate(savedInstanceState)
        isGuest = !isTaskRoot
        if (isGuest) Farewell.guests++
        // После поворота или возврата из памяти система присылает прежнюю ссылку ещё раз.
        if (savedInstanceState == null) receive(intent)
    }

    /** На телевизоре эффекты лежат под экраном Flutter и видны сквозь него. */
    override fun getBackgroundMode(): BackgroundMode = if (UnderScreen.isTv(this)) BackgroundMode.transparent else super.getBackgroundMode()

    override fun onStart() {
        super.onStart()
        Farewell.visible++
    }

    override fun onStop() {
        Farewell.visible--
        WebWindows.saveSignIns()
        super.onStop()
    }

    override fun onResume() {
        super.onResume()
        // Каждый раз заново: пока нас не было, человек мог сменить разрешение или режим экрана.
        fastScreen.ask(window)
    }

    override fun onFlutterSurfaceViewCreated(flutterSurfaceView: FlutterSurfaceView) {
        super.onFlutterSurfaceViewCreated(flutterSurfaceView)
        fastScreen.follow(flutterSurfaceView.holder)
    }

    /**
     * Последний экран закрыт насовсем, а не пересоздан системой: звук останавливаем и отсюда.
     * Служба узнаёт о закрытии не всегда, а без экрана выключить её было бы нечем.
     */
    override fun onDestroy() {
        screens--
        if (isGuest) Farewell.guests--
        super.onDestroy()
        Farewell.note(this, "экран закрыт, ${if (isFinishing) "насовсем" else "система может вернуть его"}, осталось экранов: $screens")
        if (isFinishing && screens == 0) PlaybackService.shutDown()
    }

    /** Кнопка «назад» на первой странице сворачивает, а не закрывает: иначе звук остался бы без хозяина. */
    override fun popSystemNavigator(): Boolean = moveTaskToBack(true)

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        receive(intent)
    }

    private fun receive(intent: Intent?) {
        if (parcels?.receive(intent) != true) links.receive(intent)
    }

    @Deprecated("Другого способа у FlutterActivity нет")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (films?.answer(requestCode, resultCode, data) == true || parcels?.answer(requestCode, resultCode, data) == true) return
        @Suppress("DEPRECATION")
        if (!files.answer(requestCode, resultCode, data)) super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        if (air?.answered(requestCode) == true || films?.answered(requestCode) == true) return
        if (talk?.answered(requestCode, grantResults) == true) return
        if (!voice.answered(requestCode, grantResults)) super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        floating.leaving()
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        floating.changed(isInPictureInPictureMode)
        // Окошко закрыли крестиком: на экран приложение уже не вернётся, значит, и звук не нужен.
        if (!isInPictureInPictureMode && !lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)) player?.pause()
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
        EventChannel(messenger, "axrtube/beacon").setStreamHandler(BeaconChannel(applicationContext).also { beacon = it })
        air = AirChannel(this, messenger)
        films = FilmChannel(this, messenger)
        torrents = TorrentChannel(applicationContext, messenger)
        parcels = ParcelChannel(this, messenger)
        dub = DubChannel(this, messenger)
        ears = EarChannel(messenger)
        tale = TaleChannel(this, messenger)
        crowd = CrowdChannel(messenger)
        talk = TalkChannel(this, messenger)
        EventChannel(messenger, "axrtube/links").setStreamHandler(links)
        EventChannel(messenger, "axrtube/player/state").setStreamHandler(channel)
        EventChannel(messenger, "axrtube/scope").setStreamHandler(ScopeChannel())
        val effects = EffectChannel(applicationContext, messenger, flutterEngine.renderer, fastScreen, UnderScreen(this)).also { effects = it }
        val windows = flutterEngine.platformViewsController.registry
        windows.registerViewFactory("axrtube/effect", EffectWindows(effects::stage))
        windows.registerViewFactory("axrtube/web", WebWindows(this, messenger))
        MethodChannel(messenger, "axrtube/device").setMethodCallHandler(
            DeviceChannel(applicationContext, floating, files) { isNeeded ->
                if (isNeeded) window.addFlags(KEEP_SCREEN_ON) else window.clearFlags(KEEP_SCREEN_ON)
            },
        )
        EventChannel(messenger, "axrtube/floating").setStreamHandler(floating)
        channel.connect()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        QueuePlayer.turn = null
        beacon?.onCancel(null)
        beacon = null
        air?.close()
        air = null
        films?.close()
        films = null
        torrents?.close()
        torrents = null
        parcels?.close()
        parcels = null
        dub?.close()
        dub = null
        ears?.close()
        ears = null
        tale?.close()
        tale = null
        crowd?.close()
        crowd = null
        talk?.close()
        talk = null
        effects?.release()
        effects = null
        player?.disconnect()
        player = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private companion object {
        /** Сколько экранов живо: из «Поделиться» открывается ещё один. */
        var screens = 0
    }
}
