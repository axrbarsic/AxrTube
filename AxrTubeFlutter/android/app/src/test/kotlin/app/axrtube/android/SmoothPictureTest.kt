package app.axrtube.android

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SmoothPictureTest {
    @Test fun `уменьшаем только то, что чипу не по силам`() {
        assertTrue(SmoothPicture.isTooHard(2160, 50, 12_000))
        assertFalse("редкие потери глазу не видны", SmoothPicture.isTooHard(2160, 50, 300_000))
        assertFalse("после перемотки", SmoothPicture.isTooHard(2160, 6, 1_000))
        assertFalse("меньше уже некуда", SmoothPicture.isTooHard(1080, 50, 12_000))
    }
}
