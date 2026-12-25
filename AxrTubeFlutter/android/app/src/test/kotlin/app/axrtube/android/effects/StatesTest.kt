package app.axrtube.android.effects

import app.axrtube.android.Spectrum
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.sin

class StatesTest {
    private fun sound(loud: Float) = Heard(FloatArray(56) { loud }, FloatArray(128) { loud }, FloatArray(24) { loud })

    private fun SoundState.play(seconds: Double, loud: Float, isPlaying: Boolean = true, calm: Boolean = false, each: () -> Unit = {}) =
        repeat((seconds * 120).toInt()) {
            advance(1.0 / 120, sound(loud), isPlaying, calm)
            each()
        }

    @Test fun answersALoudSoundAtOnceAndSettlesOnPause() {
        val state = SoundState()
        state.play(1.0, 0.1f)
        val quiet = state.level
        state.play(0.06, 0.9f)
        assertTrue(state.level > 0.7f && state.hit > 0.5f && state.surge > 0)
        assertEquals(0.1f, quiet, 0.01f)
        state.play(6.0, 0f, isPlaying = false)
        assertTrue(state.isSettled && state.bands.isEmpty() && abs(state.waves[0]) < 0.001f)
    }

    @Test fun leavesPrintsOfTheBeam() {
        val state = SoundState()
        state.play(0.3, 0.8f)
        val old = state.waves[SoundState.WAVE * 5]
        assertTrue(old > 0 && old < state.waves[0])
    }

    @Test fun calmMovesFiveTimesWeaker() {
        val lively = SoundState().also { it.play(0.03, 0.9f) }
        val calm = SoundState().also { it.play(0.03, 0.9f, calm = true) }
        assertEquals(lively.hit * 0.2f, calm.hit, 0.02f)
    }

    @Test fun wavesRememberWhatSoundedBefore() {
        val state = SoundState()
        val waves = WavesState()
        state.play(1.0, 0.9f) { waves.advance(state) }
        val loud = waves.history[0]
        state.play(0.5, 0f) { waves.advance(state) }
        assertTrue(loud > 0.5f && waves.history[0] < loud * 0.2f)
        assertTrue("прежний звук ушёл вдаль", waves.history[WavesState.BANDS * 14] > loud * 0.6f)
    }

    @Test fun cameraNeverHitsTheGround() {
        val flight = CanyonFlight()
        repeat(120 * 60) {
            flight.advance(1.0 / 120, if (it % 900 < 450) 1.0 else 0.0, 0.0)
            assertTrue(flight.y > Canyon.floor(flight.z) + 0.6 && abs(flight.x - Canyon.center(flight.z)) < 1.6)
            assertTrue(abs(flight.roll) <= 0.5)
        }
        assertTrue(flight.z > 120)
    }

    @Test fun turnsGoTheShortWay() {
        val up = doubleArrayOf(0.0, 1.0, 0.0)
        val half = Turn.none.toward(Turn.around(up, PI / 2), 0.5)
        val goal = Turn.around(up, PI / 4)
        assertEquals(goal.y, half.y, 1e-9)
        assertEquals(goal.w, half.w, 1e-9)
        val columns = Turn.around(up, PI / 2).columns()
        assertEquals("ось X уходит назад", -1f, columns[2], 1e-6f)
    }

    @Test fun losesSharpnessOnlyWhenItHelps() {
        fun run(rate: (Float) -> Int): Float {
            val sharpness = Sharpness(3f)
            var now = 0.0
            repeat(120 * 60) {
                now += 1.0 / rate(sharpness.scale)
                sharpness.watch(now, 120)
            }
            return sharpness.scale
        }
        assertEquals(3f, run { 120 }, 0f)
        assertEquals("сразу посильная", 2.25f, run { if (it > 2.3f) 80 else 120 }, 0f)
        assertEquals("помогает понемногу", Sharpness.LOWEST, run { (120 / it).toInt() + 5 }, 0f)
        assertEquals("чёткость ни при чём", 3f, run { 80 }, 0f)
    }

    @Test fun placeMovesWithoutAskingThePlayer() {
        val clock = PlaceClock()
        assertEquals(null, clock.at(0))
        clock.set(Place(5_000, 1.5f), 100)
        assertEquals(5_150L, clock.at(200))
        assertEquals("плеер молчит слишком долго", 6_500L, clock.at(9_000))
        clock.set(Place(7_000, 0f), 9_000)
        assertEquals("пауза", 7_000L, clock.at(9_500))
        clock.set(null, 9_600)
        assertEquals(null, clock.at(9_700))
    }

    @Test fun largeAreaLimitsSharpness() {
        val sharpness = Sharpness(3f)
        sharpness.limit(4f)
        assertEquals(3f, sharpness.scale, 0f)
        sharpness.limit(2f)
        assertEquals(2f, sharpness.scale, 0f)
        sharpness.limit(0.5f)
        assertEquals(Sharpness.LOWEST, sharpness.scale, 0f)
    }

    @Test fun noiseHasNoCuts() {
        val side = NoiseGrid.SIDE
        fun corner(x: Int, y: Int, at: Int) = NoiseGrid.cells[((y % side) * side + x % side) * 4 + at]
        for (y in 0 until side) for (x in 0 until side) {
            assertEquals("правый край клетки и левый край соседней", corner(x, y, 1), corner(x + 1, y, 0))
            assertEquals("нижний край клетки и верхний край соседней", corner(x, y, 2), corner(x, y + 1, 0))
            assertEquals(corner(x, y, 3), corner(x + 1, y + 1, 0))
        }
        assertTrue("числа разные", NoiseGrid.cells.toSet().size > 200)
    }

    @Test fun earHearsBarsWaveAndBands() {
        val source = object : SoundSource {
            override val rate = 48_000
            override fun read(atMs: Long, into: FloatArray): Boolean {
                val end = atMs * 48
                if (end < into.size) return false
                for (i in into.indices) {
                    val at = end - into.size + i
                    into[i] = if (at % 48_000 < 24_000) (0.5 * sin(2 * PI * 200 * at / 48_000)).toFloat() else 0f
                }
                return true
            }
        }
        val ear = SoundEar(source)
        assertTrue(ear.listen(0).bars.isEmpty())
        val heard = ear.listen(5400)
        assertEquals(Triple(56, 128, Spectrum.BANDS), Triple(heard.bars.size, heard.wave.size, heard.bands.size))
        assertTrue(heard.bars.last() > 0.95f && heard.bars.min() == 0f)
        assertTrue(max(heard.wave.max(), -heard.wave.min()) > 0.4f)
        assertTrue("после перемотки назад тоже слышно", ear.listen(3200).bars.last() > 0.95f)
    }
}
