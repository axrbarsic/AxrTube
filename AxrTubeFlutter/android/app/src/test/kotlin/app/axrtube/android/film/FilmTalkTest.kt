package app.axrtube.android.film

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class FilmTalkTest {
    private fun hear(text: ByteArray, key: String = "ключ".hashCode().toString()) = FilmTalk.read(text.inputStream(), key)

    @Test fun placeBeyondFourGigabytesSurvives() {
        val far = 61_234_567_890
        assertEquals(far, hear(FilmTalk.ask("abc", far), "abc"))
    }

    @Test fun strangersGetNothing() {
        assertNull(hear(FilmTalk.ask("чужой", 0), "abc"))
        assertNull(hear(FilmTalk.ask("abc", -5), "abc"))
        assertNull(hear("GET / HTTP/1.1\n".toByteArray(), "abc"))
        assertNull(hear(ByteArray(5000) { 65 }, "abc"))
        assertNull(hear(ByteArray(0), "abc"))
    }

    @Test fun silenceMeansRefusal() {
        assertEquals(FilmTalk.REFUSED, FilmTalk.length(ByteArray(3).inputStream()))
    }
}
