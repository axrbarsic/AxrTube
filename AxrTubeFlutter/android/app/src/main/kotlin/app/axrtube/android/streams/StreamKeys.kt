package app.axrtube.android.streams

/**
 * Имена кусков в кэше. Адреса YouTube подписаны заново при каждом открытии, а ролик, дорожка,
 * её версия и номер куска остаются прежними: по ним и узнаём то, что уже скачано.
 */
object StreamKeys {
    private const val ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
    private val version = Regex("(?:;|%3B)lmt(?:=|%3D)(\\d+)", RegexOption.IGNORE_CASE)

    /** В адресах потока ролик назван теми же восемью байтами, но шестнадцатеричными. */
    fun video(id: String): String {
        val digits = id.map(ALPHABET::indexOf)
        if (id.length != 11 || digits.any { it < 0 }) return id.filter { it.isLetterOrDigit() || it in "-_" }.ifEmpty { "_" }
        val bits = digits.joinToString("") { it.toString(2).padStart(6, '0') }
        return bits.take(64).chunked(4).joinToString("") { it.toInt(2).toString(16) }
    }

    /** `null` для адреса, который не похож на кусок записанного ролика. */
    fun segment(address: String): String? {
        val parts = fields(address, "/videoplayback/") ?: return null
        val number = parts["gosq"] ?: parts["sq"] ?: return null
        return track(parts)?.let { "$it/$number" }
    }

    /** Список кусков или, без дорожки, общий список ролика. */
    fun playlist(address: String): String? {
        val parts = fields(address, "/hls_playlist/") ?: fields(address, "/hls_variant/") ?: return null
        return track(parts) ?: parts["id"]?.let { "${it.substringBefore('.')}/master" }
    }

    /** Звук одним файлом: здесь ролик в адресе каждый раз называется по-новому. */
    fun file(videoId: String, address: String): String {
        val fields = address.substringAfter('?', "").split('&').associate { it.substringBefore('=') to it.substringAfter('=', "") }
        return "${video(videoId)}/${fields["itag"]}/${fields["lmt"]}"
    }

    fun videoOf(key: String) = key.substringBefore('/')

    private fun track(parts: Map<String, String>): String? {
        val id = parts["id"]?.substringBefore('.') ?: return null
        val itag = parts["itag"] ?: return null
        val lmt = (parts["sgovp"] ?: parts["sgoap"])?.let(version::find)?.groupValues?.get(1) ?: "0"
        return "$id/$itag/$lmt"
    }

    /** Поля в пути идут парами: `/id/…/itag/…`. */
    private fun fields(address: String, start: String): Map<String, String>? {
        val at = address.indexOf(start)
        if (at < 0) return null
        return address.substring(at + start.length).substringBefore('?').split('/').chunked(2)
            .filter { it.size == 2 }.associate { (name, value) -> name to value }
    }
}
