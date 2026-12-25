package app.axrtube.android

import android.content.Context
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.datasource.ResolvingDataSource

/** Запросы к YouTube за звуком и картинкой. */
@OptIn(UnstableApi::class)
object YouTubeData {
    const val AGENT = "agent"
    const val MIME = "mime"

    /** Отдельный файл со звуком. */
    const val SOUND = "sound"

    /** Записанный ролик из сети: его можно класть в кэш просмотра. */
    const val KEEP = "keep"

    /** Адрес устарел или сети нет: играем то, что уже лежит в кэше. */
    const val OFFLINE = "offline"

    /** Адрес подписан для конкретного клиента, чужой User-Agent YouTube отклоняет. */
    @Volatile var agent = ""

    /** Скачанные файлы читаются с диска, остальное из сети. */
    fun factory(context: Context, agent: () -> String = { this.agent }): DataSource.Factory = DefaultDataSource.Factory(
        context,
        ResolvingDataSource.Factory(DefaultHttpDataSource.Factory().setTransferListener(Traffic)) { it.withAdditionalHeaders(headers(agent(), it.position, it.length)) },
    )

    /**
     * Целый файл без `Range` YouTube отдаёт в сто раз медленнее. Для остальных кусков
     * плеер добавляет этот заголовок сам.
     */
    fun headers(agent: String, position: Long, length: Long): Map<String, String> = buildMap {
        put("User-Agent", agent)
        if (position == 0L && length == C.LENGTH_UNSET.toLong()) put("Range", "bytes=0-")
    }
}
