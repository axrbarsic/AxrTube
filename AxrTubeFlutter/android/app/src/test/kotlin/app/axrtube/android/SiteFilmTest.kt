package app.axrtube.android

import app.axrtube.android.film.SiteFilm
import app.axrtube.android.web.WebFilms
import org.junit.Assert.assertEquals
import org.junit.Test

class SiteFilmTest {
    private val headers = mapOf("Referer" to "https://a.org/", "Cookie" to "who=me")

    @Test fun `вход слышит только сам сайт`() {
        assertEquals(headers, SiteFilm.wordsFor("a.org", "a.org", headers))
        assertEquals(mapOf("Referer" to "https://a.org/"), SiteFilm.wordsFor("cdn.org", "a.org", headers))
    }

    @Test fun `рассказ страницы читается, лишнее отбрасывается`() {
        val said = WebFilms.read("""{"what":"full","at":4.5,"live":false,"page":null,"more":{"a":1}}""")
        assertEquals("full", said["what"])
        assertEquals(4.5, (said["at"] as Number).toDouble(), 0.0)
        assertEquals(false, said["live"])
        assertEquals(listOf(null, null), listOf(said["page"], said["more"]))
    }
}
