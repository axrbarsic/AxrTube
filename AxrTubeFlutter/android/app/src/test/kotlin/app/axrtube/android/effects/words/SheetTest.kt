package app.axrtube.android.effects.words

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.math.sin

class SheetTest {
    private fun page(line: Int, style: SheetStyle = SheetStyle.STRIP, width: Float = 378f) =
        SheetPage.around(line, script, width, 1f, style, BlockLetters)!!

    /** Полотно с голосом заданной громкости. */
    private inner class Stage(style: SheetStyle = SheetStyle.STRIP, val width: Float = 378f, val height: Float = 230f) {
        val page = page(10, style, width)
        val sheet = SheetState().also { it.jump(page.place(10, 0)!!, height) }
        val rubber = Rubber(style)

        fun play(seconds: Double, rate: Int = 120, swing: (Double) -> Float = { 0f }) = repeat((seconds * rate).toInt()) { frame ->
            sheet.advance(1.0 / rate, swing(frame.toDouble() / rate), height)
            rubber.pull(sheet, width, height)
            sheet.spendKnock()
        }
    }

    @Test fun pageKeepsEveryWordInsideAndFindsLines() {
        val page = page(10)
        assertEquals(5..18, page.lines)
        assertTrue(page.covers(10, 40) && !page.covers(17, 40) && page(0).covers(0, 40) && page(39).covers(39, 40))
        assertTrue(page.words.flatten().all { it.x >= 17 && it.right <= 361 })
        assertEquals(12, page.lineAt(page.place(12, 3)!!.middleY))
        assertNull(page.place(30, 0))
        assertNull(SheetPage.around(99, script, 378f, 1f, SheetStyle.STRIP, BlockLetters))
    }

    @Test fun hugePageIsPrintedCoarserInsteadOfRefused() {
        val page = SheetPage.around(10, script, 440f, 3f, SheetStyle.STAGE, BlockLetters, tallest = 2000)!!
        assertTrue(page.ink.height <= 2000 && page.height > 1000)
    }

    @Test fun breathesWithVoiceAndRestsInSilence() {
        for (stage in listOf(Stage(), Stage(SheetStyle.STAGE, 440f, 956f))) {
            stage.play(6.0)
            assertTrue("${stage.rubber.bend}", stage.rubber.bend < 0.5f)
            stage.play(1.0) { if ((it * 5).toInt() % 2 == 0) 0.4f else -0.3f }
            assertTrue("${stage.rubber.bend}", stage.rubber.bend in 4f..120f)
            stage.play(7.0)
            assertTrue("${stage.rubber.bend}", stage.rubber.bend < 0.5f)
        }
    }

    @Test fun followsFingerAndSpringsBack() {
        val stage = Stage()
        stage.play(5.0)
        stage.sheet.touch(190f, 120f)
        stage.sheet.touch(260f, 160f)
        stage.play(0.5)
        assertTrue(stage.rubber.bend > 60 && !stage.sheet.isSettled)
        stage.sheet.release()
        stage.play(0.2)
        val swinging = stage.rubber.bend
        stage.play(7.0)
        assertTrue(swinging > 5 && stage.rubber.bend < 0.5f && stage.sheet.isSettled)
    }

    /** На 120 кадрах полотно движется так же, как на 60, только плавнее. */
    @Test fun movesTheSameAtAnyRate() {
        val bends = listOf(60, 120).map { rate ->
            val stage = Stage()
            stage.play(2.0, rate) { (0.3 * sin(it * 14)).toFloat() }
            stage.sheet.touch(190f, 120f)
            stage.sheet.touch(250f, 150f)
            stage.play(0.5, rate)
            stage.rubber.bend
        }
        assertEquals(bends[0], bends[1], bends[0] * 0.08f)
    }

    @Test fun pageChangeDoesNotMoveText() {
        val old = page(10).place(15, 2)!!
        val new = page(16).place(15, 2)!!
        val sheet = SheetState().also { it.jump(old, 230f) }
        val before = old.y - sheet.scroll
        sheet.shift(new.y - old.y)
        assertTrue(abs(new.y - sheet.scroll - before) < 0.01f && abs(sheet.plate.y - new.y) < 0.01f)
    }
}
