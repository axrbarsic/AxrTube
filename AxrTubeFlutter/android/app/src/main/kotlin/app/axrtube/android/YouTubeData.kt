package app.axrtube.android

import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.datasource.ResolvingDataSource

/** Запросы к YouTube за звуком и картинкой. */
@OptIn(UnstableApi::class)
object YouTubeData {
    const val AGENT = "agent"
    const val MIME = "mime"

    /** Адрес подписан для конкретного клиента, чужой User-Agent YouTube отклоняет. */
    @Volatile var agent = ""

    fun factory(): DataSource.Factory =
        ResolvingDataSource.Factory(DefaultHttpDataSource.Factory()) { it.withAdditionalHeaders(headers(it.position, it.length)) }

    /**
     * Целый файл без `Range` YouTube отдаёт в сто раз медленнее. Для остальных кусков
     * плеер добавляет этот заголовок сам.
     */
    fun headers(position: Long, length: Long): Map<String, String> = buildMap {
        put("User-Agent", agent)
        if (position == 0L && length == C.LENGTH_UNSET.toLong()) put("Range", "bytes=0-")
    }
}
