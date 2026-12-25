package app.axrtube.android.effects

/** Какие эффекты умеет рисовать видеочип. Имена те же, что в настройках. */
enum class EffectKind(
    val id: String,
    /** Туман размыт по природе, тройная чёткость нужна гребням и мелким частицам. */
    val sharpest: Float,
    val scene: (files: ShaderFiles, density: Float) -> EffectScene,
) {
    FOG("fog", 2f, { files, _ -> FogScene(files) }),
    RIDGES("ridges", 3f, { files, _ -> WavesScene(files) }),
    SWARM("swarm", 3f, { files, _ -> SwarmScene(files, isPulse = false) }),
    PULSE("pulse", 3f, { files, _ -> SwarmScene(files, isPulse = true) });

    companion object {
        fun named(id: String?) = entries.firstOrNull { it.id == id }
    }
}
