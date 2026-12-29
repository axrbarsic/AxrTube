package app.axrtube.android.torrent

/**
 * Какой дорогой торрентам можно в сеть. Пока не известно, есть ли VPN, считаем, что его нет: лишняя секунда ожидания
 * лучше раздачи, которую увидел провайдер.
 */
data class TorrentRoad(
    val isOnWifi: Boolean = true,
    val mayRoam: Boolean = false,
    val needsVpn: Boolean = true,
    /** Адреса телефона внутри туннеля VPN. */
    val tunnel: List<String> = emptyList(),
) {
    /** Чего ждём; `null` — качать можно. */
    val wait: String? = when {
        needsVpn && tunnel.isEmpty() -> "Жду VPN"
        !isOnWifi && !mayRoam -> "Жду Wi-Fi"
        else -> null
    }

    val reason: String? = when (wait) {
        null -> null
        "Жду VPN" -> "VPN выключен, поэтому торренты стоят: иначе их увидел бы провайдер. Включите VPN и попробуйте снова"
        else -> "Торренты качаются только по Wi-Fi. Мобильный интернет разрешает переключатель в «Фильмах и торрентах»"
    }

    /** Где библиотека ждёт ответов. С VPN это только адреса туннеля: пропал он, и отвечать некуда. */
    val listen: String = when {
        wait != null -> "$SELF:0"
        needsVpn -> tunnel.joinToString(",") { if (':' in it) "[$it]:0" else "$it:0" }
        else -> "0.0.0.0:0,[::]:0"
    }

    /** С какого адреса она звонит сама. Адреса она берёт по кругу, поэтому он один. */
    val from: String = when {
        wait != null -> SELF
        needsVpn -> tunnel.firstOrNull { ':' !in it } ?: tunnel.first()
        else -> ""
    }

    private companion object {
        const val SELF = "127.0.0.1"
    }
}
