package app.axrtube.android.effects

import app.axrtube.android.effects.words.SeaScene
import app.axrtube.android.effects.words.SheetScene
import app.axrtube.android.effects.words.SheetStyle
import app.axrtube.android.effects.words.WallScene

/** Какие эффекты умеет рисовать видеочип. Имена те же, что в настройках. */
enum class EffectKind(
    val id: String,
    /** Туман размыт по природе, тройная чёткость нужна гребням и мелким частицам. */
    val sharpest: Float,
    val scene: (SceneTools) -> EffectScene,
) {
    FOG("fog", 2f, { FogScene(it.files) }),
    RIDGES("ridges", 3f, { WavesScene(it.files) }),
    SWARM("swarm", 3f, { SwarmScene(it.files, isPulse = false) }),
    PULSE("pulse", 3f, { SwarmScene(it.files, isPulse = true) }),

    // Стенограммы. Полотно одно, но полоса под плеером и весь экран набраны по-разному.
    SHEET("sheet", 3f, { SheetScene(it, SheetStyle.STRIP) }),
    SHEET_STAGE("sheetStage", 3f, { SheetScene(it, SheetStyle.STAGE) }),
    /** То же полотно, но прозрачное, а под ним полёт над хребтами. */
    FLIGHT("flight", 3f, { SheetScene(it, SheetStyle.FLIGHT_STRIP) }),
    FLIGHT_STAGE("flightStage", 3f, { SheetScene(it, SheetStyle.FLIGHT_STAGE) }),
    CODE("code", 3f, { SheetScene(it, SheetStyle.CODE_STRIP) }),
    CODE_STAGE("codeStage", 3f, { SheetScene(it, SheetStyle.CODE_STAGE) }),
    SEA("sea", 3f, { SeaScene(it) }),
    WALL("wall", 3f, { WallScene(it) });

    companion object {
        fun named(id: String?) = entries.firstOrNull { it.id == id }
    }
}
