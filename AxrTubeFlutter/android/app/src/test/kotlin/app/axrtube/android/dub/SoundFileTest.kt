package app.axrtube.android.dub

import org.junit.Assert.assertArrayEquals
import org.junit.Test

class SoundFileTest {
    @Test fun `все каналы сводятся в один`() {
        val stereo = shortArrayOf(16384, -16384, 32767, 32767, 0, 16384)
        val mono = SoundFile.mix(stereo.size, 2, 32768f) { stereo[it].toFloat() }
        assertArrayEquals(floatArrayOf(0f, 1f, .25f), mono, .001f)
    }
}
