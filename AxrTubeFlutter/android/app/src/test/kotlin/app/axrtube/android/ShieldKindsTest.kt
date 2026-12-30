package app.axrtube.android

import app.axrtube.android.web.ShieldKinds
import org.junit.Assert.assertEquals
import org.junit.Test

class ShieldKindsTest {
    private fun of(url: String, accept: String? = "*/*", more: Map<String, String> = emptyMap()) = ShieldKinds.of(url, accept, more)

    @Test fun `вид запроса узнаётся по тому, что известно`() {
        assertEquals(listOf("subdocument"), of("https://a.org/ad", "text/html,application/xhtml+xml"))
        assertEquals(listOf("image"), of("https://a.org/pixel?x=1.js", "image/avif,image/webp"))
        assertEquals(listOf("stylesheet"), of("https://a.org/a", "text/css,*/*;q=0.1"))
        assertEquals(listOf("script"), of("https://a.org/ads.js?v=2"))
        assertEquals(listOf("media", "xmlhttprequest"), of("https://a.org/a/vast.m3u8#1"))
        assertEquals(listOf("script", "xmlhttprequest"), of("https://a.org/get"))
        assertEquals(listOf("xmlhttprequest"), of("https://a.org/a.js", more = mapOf("X-Requested-With" to "XMLHttpRequest")))
    }
}
