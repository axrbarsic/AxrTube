package app.axrtube.android.web

/** Движок блокировки рекламы Brave (adblock-rust). Машинный код собирает `Tools/shield_engine.sh`. */
object ShieldEngine {
    /** На телевизоре браузера нет, и движка там тоже нет. */
    val isHere = runCatching { System.loadLibrary("axr_shield") }.isSuccess

    @JvmStatic external fun build(folder: String): Boolean
    @JvmStatic external fun open(folder: String): Long
    @JvmStatic external fun check(shield: Long, url: String, page: String, kind: String): String?
    @JvmStatic external fun page(shield: Long, url: String): String
    @JvmStatic external fun names(shield: Long, about: String): String
}
