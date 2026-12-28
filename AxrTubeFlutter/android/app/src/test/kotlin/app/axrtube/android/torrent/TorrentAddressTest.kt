package app.axrtube.android.torrent

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class TorrentAddressTest {
    private val id = "08ada5a7a6183aae1e09d831df6748d566095a10"

    @Test fun `адрес называет раздачу и файл`() = assertEquals(id to 8, TorrentFilm.parts("torrent:$id/8"))

    @Test fun `чужие адреса не подходят`() {
        assertNull(TorrentFilm.parts("torrent:$id"))
        assertNull(TorrentFilm.parts("torrent:$id/-1"))
        assertNull(TorrentFilm.parts("torrent:../../файл/1"))
    }
}
