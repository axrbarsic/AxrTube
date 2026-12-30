package app.axrtube.android

import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.common.Tracks
import java.util.Locale

/** Качество картинки и звуковые дорожки, из которых можно выбирать. */
object MediaTracks {
    /** Высоты кадра от большей к меньшей. В подписи меньшая сторона: у вертикального ролика это ширина. */
    fun pictures(tracks: Tracks): List<Map<String, Int>> = tracks.groups
        .filter { it.type == C.TRACK_TYPE_VIDEO }
        .flatMap { group -> (0 until group.length).filter { group.isTrackSupported(it) }.map(group::getTrackFormat) }
        .filter { it.width > 0 && it.height > 0 }
        .distinctBy { it.height }
        .sortedByDescending { it.height }
        .map { mapOf("height" to it.height, "label" to minOf(it.width, it.height)) }

    fun sounds(tracks: Tracks): List<Map<String, Any>> {
        val groups = tracks.groups.filter { it.type == C.TRACK_TYPE_AUDIO }
        val all = groups.flatMap { group ->
            (0 until group.length).map { group.getTrackFormat(it) to group.isTrackSelected(it) }
        }.filter { it.first.language != null }
        val original = all.map { it.first }.filter { it.selectionFlags and C.SELECTION_FLAG_DEFAULT != 0 }
            .mapNotNull { it.language }.distinct().singleOrNull()
        return all.groupBy { it.first.language!! }.map { (language, same) ->
            mapOf(
                "language" to language,
                "name" to Locale.forLanguageTag(language).displayName,
                "original" to (language == original),
                "selected" to same.any { it.second },
            )
        }
    }

    /** Нужна ли картинка: в боевом режиме её не качаем и не разбираем. */
    fun see(player: Player, isNeeded: Boolean) {
        if (isNeeded != (C.TRACK_TYPE_VIDEO in player.trackSelectionParameters.disabledTrackTypes)) return
        player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
            .setTrackTypeDisabled(C.TRACK_TYPE_VIDEO, !isNeeded).build()
    }

    /** Просят открыть то, что и так играет без ошибок: чужой фильм или тот же поток ролика ([isAsked]). */
    fun isSame(player: Player, item: MediaItem, isAsked: Boolean): Boolean {
        val now = player.currentMediaItem ?: return false
        val isFine = player.playerError == null && player.playbackState in intArrayOf(Player.STATE_READY, Player.STATE_BUFFERING)
        val isKnown = isAsked || item.mediaId.startsWith("film-")
        return isFine && isKnown && now.mediaId == item.mediaId && now.requestMetadata.mediaUri == item.requestMetadata.mediaUri
    }

    /** Больше этого экран не покажет или чип не потянет, что бы ни просили. */
    var ceiling = Int.MAX_VALUE

    /** Предел высоты кадра; `null` — на усмотрение плеера. */
    fun limit(player: Player, height: Int?) {
        player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
            .setMaxVideoSize(Int.MAX_VALUE, minOf(height ?: ceiling, ceiling)).build()
    }

    /** Нет дорожки на этом языке — звучит дорожка по умолчанию, то есть оригинал. */
    fun prefer(player: Player, language: String?) {
        player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
            .setPreferredAudioLanguages(*listOfNotNull(language).toTypedArray()).build()
    }
}
