package app.axrtube.android.torrent

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class TorrentRoadTest {
    @Test fun `пока про VPN ничего не известно, дорога закрыта`() {
        val road = TorrentRoad()
        assertEquals("Жду VPN", road.wait)
        assertEquals("127.0.0.1:0", road.listen)
        assertEquals("127.0.0.1", road.from)
    }

    @Test fun `с VPN торренты знают только адреса туннеля`() {
        val road = TorrentRoad(tunnel = listOf("fd00::2", "10.2.0.2"))
        assertNull(road.wait)
        assertEquals("[fd00::2]:0,10.2.0.2:0", road.listen)
        assertEquals("10.2.0.2", road.from)
    }

    @Test fun `VPN пропал посреди закачки`() {
        val road = TorrentRoad(tunnel = listOf("10.2.0.2")).copy(tunnel = emptyList())
        assertEquals("Жду VPN", road.wait)
        assertEquals("127.0.0.1:0", road.listen)
    }

    @Test fun `VPN не отменяет запрета на мобильный интернет`() {
        val road = TorrentRoad(isOnWifi = false, tunnel = listOf("10.2.0.2"))
        assertEquals("Жду Wi-Fi", road.wait)
        assertEquals("127.0.0.1", road.from)
        assertNull(road.copy(mayRoam = true).wait)
    }

    @Test fun `человек разрешил без VPN`() {
        val road = TorrentRoad(needsVpn = false)
        assertNull(road.wait)
        assertEquals("0.0.0.0:0,[::]:0", road.listen)
        assertEquals("", road.from)
    }
}
