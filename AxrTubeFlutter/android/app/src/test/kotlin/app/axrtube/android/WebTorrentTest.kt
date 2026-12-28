package app.axrtube.android

import app.axrtube.android.web.WebPages
import app.axrtube.android.web.WebTorrent
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class WebTorrentTest {
    @Test fun `раздача узнаётся по виду файла или имени`() {
        assertTrue(WebTorrent.mayBeTorrent("https://a.org/dl?t=1", null, "application/x-bittorrent; name=1"))
        assertTrue(WebTorrent.mayBeTorrent("https://a.org/dl?t=1", "attachment; filename=\"film.TORRENT\"", "text/plain"))
        assertTrue(WebTorrent.mayBeTorrent("https://a.org/dl?t=1", null, "application/octet-stream"))
    }

    @Test fun `остальные файлы браузер не берёт`() {
        assertFalse(WebTorrent.mayBeTorrent("https://a.org/app.apk", null, "application/octet-stream"))
        assertFalse(WebTorrent.mayBeTorrent("https://a.org/book.pdf", null, "application/pdf"))
        assertFalse(WebTorrent.mayBeTorrent("blob:https://a.org/1", null, "application/octet-stream"))
    }

    @Test fun `страница вместо файла просит войти`() {
        val file = "d8:announce3:abc4:infod4:name1:aee".toByteArray()
        assertArrayEquals(file, WebTorrent.check(file))
        val page = assertThrows(WebTorrent.NotTorrent::class.java) { WebTorrent.check("\n<!doctype html>".toByteArray()) }
        assertEquals("Вместо файла сайт прислал страницу: возможно, нужно войти", page.message)
        assertThrows(WebTorrent.NotTorrent::class.java) { WebTorrent.check(ByteArray(0)) }
    }

    @Test fun `чужие приложения сайт не открывает`() {
        assertTrue(WebPages.isPage("HTTPS://a.org"))
        assertFalse(WebPages.isPage("intent://a.org#Intent;scheme=market;end"))
        assertFalse(WebPages.isPage("file:///data/data/secret"))
    }
}
