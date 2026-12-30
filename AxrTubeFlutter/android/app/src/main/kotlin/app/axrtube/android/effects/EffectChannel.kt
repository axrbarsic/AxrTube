package app.axrtube.android.effects

import android.content.Context
import android.hardware.display.DisplayManager
import android.view.Display
import app.axrtube.android.FastScreen
import app.axrtube.android.SoundTap
import app.axrtube.android.effects.code.CodeShelf
import io.flutter.embedding.engine.renderer.FlutterRenderer
import io.flutter.embedding.engine.renderer.FlutterUiDisplayListener
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Команды экрана эффектам: создать, показать, рассказать новости, убрать. */
class EffectChannel(private val context: Context, messenger: BinaryMessenger, private val textures: FlutterRenderer, private val fast: FastScreen, private val under: UnderScreen) :
    MethodChannel.MethodCallHandler, EffectStage.Events {
    private val channel = MethodChannel(messenger, "axrtube/effects").also { it.setMethodCallHandler(this) }
    private val stages = HashMap<Long, EffectStage>()

    /** Номера окон отрицательные: с номерами картинок Flutter они не совпадут. */
    private var windows = 0L
    private val files = context.assets.let { assets ->
        ShaderFiles(isLight = UnderScreen.isTv(context)) { name -> assets.open("effects/$name").bufferedReader().use { it.readText() } }
    }

    private val screen = context.getSystemService(DisplayManager::class.java).getDisplay(Display.DEFAULT_DISPLAY)
    private val code = CodeShelf({ context.assets.open("AxrCode.z") }, File(context.filesDir, "code_read"))

    fun stage(id: Long) = stages[id]

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "create") {
            val kind = EffectKind.named(call.argument("kind")) ?: return result.error("kind", "Нет такого эффекта", null)
            val density = call.argument<Double>("density")?.toFloat() ?: 2f
            val isUnder = call.argument("isUnder") ?: false
            val isDirect = isUnder || call.argument("isDirect") ?: false && WindowScreen.isPossible
            // До первого кадра просить у Flutter поверхность нельзя: движок оборвёт приложение.
            if (!isDirect && !textures.isDisplayingFlutterUi) return whenShown { onMethodCall(call, result) }
            val stage = EffectStage(context, kind, files, code, SoundTap, density, SoundTap::place, { screen.refreshRate }, this) { owner ->
                if (isDirect) WindowScreen(--windows, fast, owner, isUnder) else TextureScreen(textures, owner)
            }
            stages[stage.id] = stage
            if (isUnder) stage.show(context)?.let(under::put)
            return result.success(stage.id)
        }
        val id = call.argument<Number>("id")?.toLong()
        val stage = stages[id] ?: return result.success(null)
        when (call.method) {
            "resize" -> stage.resize(call.number("width"), call.number("height"))
            "show" -> stage.show(
                EffectStage.Wish(
                    isPlaying = call.argument("isPlaying") ?: false,
                    isVisible = call.argument("isVisible") ?: true,
                    isCalm = call.argument("isCalm") ?: false,
                    palette = Palette.named(call.argument("theme")),
                ),
            )
            "tell" -> stage.tell(call.argument<Map<String, Any?>>("news").orEmpty())
            "dispose" -> stages.remove(id)?.release()
            else -> return result.notImplemented()
        }
        result.success(null)
    }

    private fun whenShown(work: () -> Unit) = textures.addIsDisplayingFlutterUiListener(object : FlutterUiDisplayListener {
        override fun onFlutterUiDisplayed() {
            textures.removeIsDisplayingFlutterUiListener(this)
            work()
        }

        override fun onFlutterUiNoLongerDisplayed() = Unit
    })

    override fun failed(stage: EffectStage) = channel.invokeMethod("failed", mapOf("id" to stage.id))

    override fun measured(stage: EffectStage, rate: Int, granted: Int, scale: Float) = channel.invokeMethod(
        "measured",
        mapOf("id" to stage.id, "rate" to rate, "granted" to granted, "scale" to scale.toDouble()),
    )

    override fun deaf(stage: EffectStage) =
        channel.invokeMethod("deaf", mapOf("id" to stage.id, "sound" to SoundTap.summary()))

    override fun jump(stage: EffectStage, seconds: Double) =
        channel.invokeMethod("jump", mapOf("id" to stage.id, "seconds" to seconds))

    fun release() {
        channel.setMethodCallHandler(null)
        stages.values.forEach { it.releaseNow() }
        stages.clear()
    }

    private fun MethodCall.number(name: String) = argument<Number>(name)?.toFloat() ?: 0f
}
