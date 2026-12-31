package app.axrtube.android.dub

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class OpusPackTest {
    @Test fun `посылка делится на куски, оборванная не ломает разбор`() {
        val data = "AXRO".toByteArray() + byteArrayOf(0, 3, 7, 8, 9, 0, 1, 5)
        assertTrue(OpusPack.isOurs(data))
        assertEquals(listOf(6..8, 11..11), OpusPack.parts(data))
        assertEquals(listOf(6..8), OpusPack.parts(data.copyOf(data.size - 1)))
        assertFalse(OpusPack.isOurs(byteArrayOf(-1, -15, 0, 0, 0, 0)))
    }
}
