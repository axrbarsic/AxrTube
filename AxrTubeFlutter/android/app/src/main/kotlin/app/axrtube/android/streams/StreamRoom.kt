package app.axrtube.android.streams

/** Сколько места можно занять кэшем. Числа те же, что в версии для iPhone. */
object StreamRoom {
    private const val MB = 1024L * 1024
    const val DEFAULT_LIMIT = 4096 * MB

    /** Столько на телефоне всегда остаётся свободным. */
    private const val RESERVE = 3072 * MB

    /** Играющему ролику немного места есть и тогда: иначе одни и те же куски качались бы заново. */
    private const val PLAYING_ALLOWANCE = 256 * MB

    /** Ниже этого остатка не пишем ничего: телефону он нужнее. */
    private const val PLAYING_RESERVE = 512 * MB

    fun limit(free: Long, current: Long, ceiling: Long): Long {
        val allowed = current + free - RESERVE
        val playing = minOf(PLAYING_ALLOWANCE, current + free - PLAYING_RESERVE)
        return maxOf(allowed, playing).coerceIn(0, ceiling)
    }
}
