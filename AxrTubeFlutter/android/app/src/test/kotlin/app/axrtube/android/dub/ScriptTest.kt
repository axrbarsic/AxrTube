package app.axrtube.android.dub

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ScriptTest {
    private val text = "Двадцать букв фразы."
    private fun script(count: Int = 40, step: Long = 4000) = Script(List(count) { Phrase(it * step, (it + 1) * step, text) })

    /** Готовит всё, что просят на этом месте; [length] — длина каждой фразы. */
    private fun fill(script: Script, position: Long, length: Int = 1300, spent: Long = 500): Int {
        var count = 0
        while (true) {
            val task = script.task(position) ?: return count
            script.keep(task, ShortArray(length), 1000, spent)
            count++
        }
    }

    @Test fun `готовит на полторы минуты вперёд и не больше`() {
        val script = script()
        assertEquals(23, fill(script, 0))
        assertTrue(script.supply(0) >= Script.AHEAD)
    }

    @Test fun `каждая фраза звучит один раз и в своё время`() {
        val script = script()
        fill(script, 0)
        assertEquals(0L, script.due(10)?.at)
        assertNull(script.due(40))
        assertTrue(script.isNear(3800))
        assertEquals(4000L, script.due(4010)?.at)
        assertNull(script.due(4040))
    }

    @Test fun `длинная фраза ускоряется, но не до скороговорки`() {
        val script = script(step = 1000)
        val task = script.task(0)!!
        assertTrue(task.speed > 1.3f && task.speed <= Script.FASTEST.toFloat())
        assertEquals("первые фразы нужны быстро", Script.FEW, task.steps)
    }

    @Test fun `следующая фраза не ложится на предыдущую`() {
        val script = script(step = 1000)
        repeat(2) { script.keep(script.task(0)!!, ShortArray(1500), 1000, 300) }
        assertEquals(0L, script.due(0)?.at)
        assertEquals(1580L, script.due(1600)?.at)
    }

    @Test fun `опоздали с началом - всё следующее сдвигается`() {
        val script = script(count = 3, step = 2000)
        repeat(3) { script.keep(script.task(0)!!, ShortArray(1900), 1000, 300) }
        val turn = script.turn
        assertEquals(1500L, script.due(1500)?.at)
        assertTrue(script.turn > turn)
        assertEquals(listOf(0L, 1500L, 3400L, 1L, 3480L, 5380L, 2L, 5460L, 7360L), script.plan())
        script.jump(2000)
        assertEquals("прежнее опоздание забыто", listOf(1L, 2000L, 3900L, 2L, 4000L, 5900L), script.plan())
    }

    @Test fun `отстал безнадёжно - фраза пропускается`() {
        val script = script(count = 12, step = 1000)
        assertTrue(fill(script, 0, length = 3000) < 12)
        assertTrue(script.plan().chunked(3).all { (index, at) -> at - index * 1000 <= 7000 })
    }

    @Test fun `после перемотки старое не договаривает`() {
        val script = script()
        fill(script, 0)
        script.jump(41_000)
        assertNull(script.due(41_000))
        assertEquals(44_000L, script.due(44_010)?.at)
        script.jump(0)
        assertEquals("назад тоже можно", 0L, script.due(0)?.at)
    }

    @Test fun `медленный телефон пропускает безнадёжное`() {
        val script = script()
        script.keep(script.task(0)!!, ShortArray(1000), 1000, 4000)
        assertTrue(script.ratio < 1)
        val next = script.task(3900)!!
        assertTrue("берётся за ту, к которой успеет", next.index >= 2)
    }

    @Test fun `когда запас есть, голос чище`() {
        val script = script()
        fill(script, 0)
        script.clean(60_000)
        assertEquals(Script.MANY, script.task(60_000)!!.steps)
        assertNotNull(script.due(60_000))
    }

    @Test fun `тишина по краям срезана, громкость ровная`() {
        val sound = FloatArray(1000) { if (it in 400..600) .3f else 0f }
        val trimmed = Voice.trim(sound, 1000)
        assertEquals(270, trimmed.size)
        assertEquals(.9 * Short.MAX_VALUE, trimmed.max().toDouble(), 2.0)
        assertEquals(0, Voice.trim(FloatArray(10), 1000).size)
    }

    @Test fun `ждёт перевода фразы, пустую пропускает`() {
        val script = Script(List(3) { Phrase(it * 4000L, (it + 1) * 4000L, null) })
        assertNull(script.task(0))
        script.tell(0, "")
        script.tell(1, text)
        script.tell(9, text)
        val task = script.task(0)!!
        assertEquals(1, task.index)
        script.keep(task, ShortArray(1300), 1000, 500)
        assertNull(script.task(0))
        assertNull(script.due(10))
        assertEquals(4000L, script.due(4010)?.at)
        // Дальше в ролике услышали ещё одну фразу.
        script.more(listOf(Phrase(12_000, 16_000, null)))
        script.tell(2, "")
        script.tell(3, text)
        assertEquals(3, script.task(5000)!!.index)
    }
}
