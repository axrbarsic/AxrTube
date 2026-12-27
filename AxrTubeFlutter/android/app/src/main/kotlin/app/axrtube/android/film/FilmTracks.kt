package app.axrtube.android.film

import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.Tracks
import java.util.Locale

/** Озвучки фильма: их бывает несколько на одном языке, поэтому каждая называется своим номером, `#0`. */
object FilmTracks {
    private const val MARK = "film-"

    fun isFilm(player: Player) = player.currentMediaItem?.mediaId?.startsWith(MARK) == true

    private fun voices(tracks: Tracks) = tracks.groups.filter { it.type == C.TRACK_TYPE_AUDIO }

    fun sounds(tracks: Tracks): List<Map<String, Any>> = voices(tracks).mapIndexed { index, group ->
        val about = name(index, group.getTrackFormat(0))
        mapOf(
            "language" to "#$index",
            "name" to if (group.isSupported) about else "$about · ${codec(group.getTrackFormat(0))} здесь не играет",
            "original" to false,
            "selected" to group.isSelected,
        )
    }

    private fun name(index: Int, format: Format): String {
        val language = format.language?.takeIf { it != C.LANGUAGE_UNDETERMINED }?.let { Locale.forLanguageTag(it).getDisplayName(RUSSIAN) }
        val room = when (format.channelCount) {
            Format.NO_VALUE -> null
            1 -> "моно"
            2 -> "стерео"
            else -> "${format.channelCount - 1}.1"
        }
        val parts = listOfNotNull(language?.replaceFirstChar(Char::uppercase), format.label?.takeIf(String::isNotBlank))
        return (parts.ifEmpty { listOf("Дорожка ${index + 1}") } + listOfNotNull(room)).joinToString(" · ")
    }

    private fun codec(format: Format) = when (format.sampleMimeType) {
        MimeTypes.AUDIO_DTS, MimeTypes.AUDIO_DTS_HD, MimeTypes.AUDIO_DTS_EXPRESS, MimeTypes.AUDIO_DTS_X -> "DTS"
        MimeTypes.AUDIO_TRUEHD -> "TrueHD"
        else -> "такой звук"
    }

    /** `false`, если это не номер дорожки, а язык. */
    fun choose(player: Player, voice: String?): Boolean {
        val index = voice?.takeIf { it.startsWith("#") }?.drop(1)?.toIntOrNull() ?: return false
        val group = voices(player.currentTracks).getOrNull(index)?.takeIf { it.isSupported } ?: return true
        player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
            .setOverrideForType(TrackSelectionOverride(group.mediaTrackGroup, 0)).build()
        return true
    }

    private val RUSSIAN = Locale.forLanguageTag("ru")
}
