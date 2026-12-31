package app.axrtube.android.tale

import org.junit.Assert.assertEquals
import org.junit.Test

class TaleVoiceTest {
    private fun tone(milliseconds: Int, level: Int) = List(milliseconds * 16) { (if (it % 2 == 0) level else -level).toShort() }

    @Test
    fun `паузы внутри фразы находятся, а тишина по краям нет`() {
        val sound = tone(50, 0) + tone(300, 8000) + tone(200, 10) + tone(300, 8000) + tone(50, 0) + tone(100, 8000) + tone(90, 0)
        assertEquals(listOf(350, 550), TaleVoice.gaps(sound.toShortArray(), 16_000))
    }
}
