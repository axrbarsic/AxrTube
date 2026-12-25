package app.axrtube.android.effects.words

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.math.sin

class WallTest {
    private val strip = WallPlan.Area(408f, 240f, 74f, 38f)
    private val stage = WallPlan.Area(440f, 860f, 94f, 48f)
    private val text = "Сегодня разберём, почему новая модель справляется с длинными задачами лучше прежних. Раньше она теряла нить " +
        "рассуждения уже на десятом шаге, а теперь держит план в голове и сама себя проверяет. Это не магия. Просто её учили " +
        "не угадывать ответ, а искать его. И вот что интересно: чем сложнее вопрос, тем заметнее разница между поколениями. " +
        "Посмотрим на примере достопримечательностей, которые мы просили описать."

    private fun plan(area: WallPlan.Area = strip, pace: Double = 2.6) =
        WallPlan(speech(List(12) { text.split(" ") }.flatten(), pace), area, WallInk.measure(BlockLetters))

    /** Ни одно слово не потеряно, а на каждом экране текст занимает всё место до краёв. */
    @Test fun fillsEveryPageToTheEdges() {
        for (area in listOf(strip, stage)) {
            val plan = plan(area)
            assertEquals(plan.words.indices.toList(), plan.pages.flatMap { it.words })
            for (page in plan.pages) {
                assertEquals(page.words.toList(), page.rows.flatMap { it.words })
                val stretch = area.height / page.rows.map { it.fontSize }.sum()
                if (page !== plan.pages.last()) assertTrue("$stretch", stretch > 0.8 && stretch < 1.3)
                assertTrue(page.rows.all { it.fontSize > area.fontSize * 0.45 && it.fontSize < area.fontSize * 2.3 })
            }
        }
    }

    @Test fun quickSpeechIsSmaller() {
        fun size(pace: Double) = plan(pace = pace).pages.dropLast(1).flatMap { it.rows }.map { it.fontSize }.average()
        assertTrue(size(4.5) < size(1.4) * 0.85)
    }

    @Test fun strangeTranscriptsDoNotBreakIt() {
        for (words in listOf(emptyList(), listOf("Да."), listOf("ы".repeat(90)), listOf("\u200B"))) {
            val plan = WallPlan(speech(words), strip, WallInk.measure(BlockLetters))
            assertTrue(plan.words.size == words.size && plan.pageAt(0.0) == 0)
            for (page in plan.pages) assertNotNull(WallInk.of(page, plan, 3f, BlockLetters))
        }
        assertTrue(plan(WallPlan.Area(0f, 0f)).pages.isNotEmpty())
    }

    /** Слова растут от голоса и пальца, но строка остаётся во всю ширину, а экран во всю высоту. */
    @Test fun breathingNeverLeavesGaps() {
        val plan = plan()
        val wall = WallState()
        wall.touch(200f, 100f)
        repeat(600) { frame ->
            val time = frame / 120.0
            wall.say(plan.wordAt(time), 0)
            wall.advance(1.0 / 120, (sin(time * 20) * 0.5).toFloat())
            val cells = wall.cells(0, plan)
            for (row in plan.pages[0].rows) {
                assertEquals(WallPlan.Area.SIDE, cells[row.words.first].place.x, 0.01f)
                assertEquals(WallPlan.Area.SIDE + row.width, cells[row.words.last].place.right, 0.01f)
            }
            assertEquals(strip.fullHeight - WallPlan.Area.EDGE, cells.last().place.bottom, 0.01f)
        }
    }

    /** От кадра к кадру ничего не прыгает, в том числе при смене экрана. Новый экран не налезает на прежний. */
    @Test fun pagesChangeSmoothly() {
        val plan = plan()
        for ((from, to) in listOf(1 to 2, 2 to 1)) {
            val wall = WallState(from)
            wall.say(plan.pages[from].words.last, from)
            repeat(120) { wall.advance(1.0 / 120, 0f) }
            wall.say(plan.pages[to].words.first, to)
            var last: List<Box>? = null
            var farthest = 0f
            repeat(120) {
                wall.advance(1.0 / 120, 0f)
                val cells = wall.cells(to, plan).map { it.place }
                last?.let { old -> farthest = maxOf(farthest, old.zip(cells) { a, b -> abs(a.y - b.y) }.max()) }
                if (wall.leaving != null) {
                    val old = wall.cells(from, plan).map { it.place }
                    val (upper, lower) = if (to > from) old to cells else cells to old
                    assertTrue(upper.maxOf { it.bottom } <= lower.minOf { it.y } + 9)
                }
                last = cells
            }
            assertTrue("$farthest", farthest < 12 && wall.leaving == null)
        }
    }

    @Test fun settlesInSilence() {
        val plan = plan()
        val wall = WallState()
        for (word in 0 until 5) {
            wall.say(word, 0)
            wall.advance(0.03, 0.4f)
        }
        assertTrue(!wall.isSettled)
        repeat(360) { wall.advance(1.0 / 120, 0f) }
        assertTrue(wall.isSettled && wall.cells(0, plan)[4].spoken > 0.99f)
    }

    /** Экран сменяется в срок: слово, которое звучит, всегда на виду. */
    @Test fun spokenWordIsAlwaysOnThePage() {
        val plan = plan()
        for (step in 0 until 4000) {
            val time = step * 0.03
            val word = plan.wordAt(time) ?: continue
            val page = plan.pages[plan.pageAt(time)]
            assertTrue(word in page.words || page.words.first == word + 1)
        }
    }

    @Test fun wordsDoNotOverlapOnThePicture() {
        val plan = plan(stage)
        val places = WallInk.of(plan.pages[0], plan, 3f, BlockLetters)!!.places.toList().chunked(4)
        for ((index, a) in places.withIndex()) for (b in places.drop(index + 1)) {
            assertTrue(a[0] + a[2] <= b[0] || b[0] + b[2] <= a[0] || a[1] + a[3] <= b[1] || b[1] + b[3] <= a[1])
        }
    }
}
