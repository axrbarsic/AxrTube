package app.axrtube.android.streams

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class StreamsTest {
    private val hex = "750c38c3d5a05dc4"
    private fun piece(expire: Int, number: Int) =
        "https://rr6.googlevideo.com/videoplayback/id/$hex/itag/229/source/youtube/expire/$expire/sig/abc/sgovp/" +
            "clen%3D4310122%3Bdur%3D213.040%3Bitag%3D133%3Blmt%3D1766961065074107/playlist/index.m3u8/govp/slices%3D0-85301/gosq/$number/file/seg.ts"

    private fun list(itag: Int) = "https://manifest.googlevideo.com/api/manifest/hls_playlist/expire/1/id/$hex/itag/$itag/playlist/index.m3u8"

    @Test fun videoIsNamedTheWayStreamAddressesNameIt() {
        assertEquals(hex, StreamKeys.video("dQw4w9WgXcQ"))
        assertEquals("a_b", StreamKeys.video("a/_b"))
    }

    @Test fun freshlySignedAddressOfTheSamePieceHasTheSameName() {
        assertEquals("$hex/229/1766961065074107/7", StreamKeys.segment(piece(1, 7)))
        assertEquals(StreamKeys.segment(piece(1, 7)), StreamKeys.segment(piece(2, 7)))
        assertFalse(StreamKeys.segment(piece(1, 7)) == StreamKeys.segment(piece(1, 8)))
        assertNull(StreamKeys.segment("https://example.com/video.ts"))
        val sound = "https://rr6.googlevideo.com/videoplayback?expire=1&id=o-AG8&itag=249&lmt=17"
        assertEquals("$hex/249/17", StreamKeys.file("dQw4w9WgXcQ", sound))
    }

    @Test fun playlistsAreNamedByTrackAndMasterByVideo() {
        assertEquals("$hex/229/0", StreamKeys.playlist(list(229)))
        assertEquals("$hex/master", StreamKeys.playlist("https://manifest.googlevideo.com/api/manifest/hls_variant/expire/1/id/$hex/source/youtube/file/index.m3u8"))
        assertNull(StreamKeys.playlist(piece(1, 1)))
    }

    @Test fun phoneKeepsThreeFreeGigabytesButPlayingVideoGetsALittle() {
        val gb = 1024L * 1024 * 1024
        assertEquals(4 * gb, StreamRoom.limit(free = 20 * gb, current = 0, ceiling = 4 * gb))
        assertEquals(2 * gb, StreamRoom.limit(free = 4 * gb, current = gb, ceiling = 4 * gb))
        assertEquals(gb / 4, StreamRoom.limit(free = 2 * gb, current = 0, ceiling = 4 * gb))
        assertEquals(0, StreamRoom.limit(free = gb / 4, current = 0, ceiling = 4 * gb))
    }

    @Test fun offlineListKeepsOnlyTheMostCompleteQualityWithItsSound() {
        val text = """
            #EXTM3U
            #EXT-X-MEDIA:URI="${list(233)}",TYPE=AUDIO,GROUP-ID="233"
            #EXT-X-MEDIA:URI="${list(234)}",TYPE=AUDIO,GROUP-ID="234"
            #EXT-X-STREAM-INF:BANDWIDTH=1,AUDIO="234"
            ${list(229)}
            #EXT-X-STREAM-INF:BANDWIDTH=2,AUDIO="234"
            ${list(230)}
            #EXT-X-STREAM-INF:BANDWIDTH=3,AUDIO="234"
            ${list(231)}
        """.trimIndent()
        val bytes = mapOf(list(234) to 5L, list(229) to 10L, list(230) to 90L)
        val kept = MasterText.keptOnly(text) { bytes[it] ?: 0 }
        assertEquals(listOf(list(230)), kept.lines().filter { it.startsWith("https") })
        assertTrue(kept.contains("GROUP-ID=\"234\"") && !kept.contains("GROUP-ID=\"233\""))
        assertEquals(text, MasterText.keptOnly(text) { 0 })
    }

    @Test fun fillStartsWhenPlayerIsFedAndGivesWayWhenItIsNot() {
        assertEquals(FillPlan.Step.WAIT, FillPlan.next(false, 0, 5_000, 600_000))
        assertEquals(FillPlan.Step.START, FillPlan.next(false, 0, 30_000, 600_000))
        assertEquals(FillPlan.Step.WAIT, FillPlan.next(true, 0, 15_000, 600_000))
        assertEquals(FillPlan.Step.STOP, FillPlan.next(true, 0, 5_000, 600_000))
        assertEquals(FillPlan.Step.START, FillPlan.next(false, 598_000, 600_000, 600_000))
        assertEquals(FillPlan.Step.WAIT, FillPlan.next(false, 0, 30_000, -1))
        assertEquals(30_000L, FillPlan.retryMs(9))
    }

    @Test fun neighbouringPiecesBecomeOneStretch() {
        assertEquals(listOf(0.0 to 10.0, 20.0 to 25.0), FillPlan.joined(listOf(20.0 to 25.0, 5.0 to 10.0, 0.0 to 5.0)))
    }
}
