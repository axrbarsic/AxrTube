package app.axrtube.android.effects.words

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs

class SeaTest {
    private val strip = SeaPlace(410f, 240f)
    private val stage = SeaPlace(440f, 900f)

    private fun phrase(text: String) = text.split(" ").let { words -> SpokenPhrase(words, DoubleArray(words.size) { it * 0.4 }) }

    /** Любая фраза помещается на экран, и искр хватает каждому слову. */
    @Test fun phraseFitsTheSky() {
        val texts = listOf("Да.", "Вы можете поддержать это видео лайком и подпиской на канал сегодня вечером, друзья", "Достопримечательностигородаисторического")
        for (place in listOf(strip, stage)) for (text in texts) {
            val phrase = phrase(text)
            val made = SeaText.of(phrase, place, BlockLetters)!!
            assertEquals(phrase.words.size * 4, made.centers.size)
            val owners = IntArray(phrase.words.size)
            for (at in made.sparks.indices step 4) {
                val (x, y) = made.sparks[at] to made.sparks[at + 1]
                assertTrue("$x $y", abs(x) <= place.width / 2 + 1 && y <= place.horizon && y > -place.deck)
                owners[made.sparks[at + 3].toInt()]++
            }
            assertTrue(owners.toList().toString(), owners.all { it > 150 })
            // Буквы стоят вокруг середины своего слова.
            assertEquals(made.centers[0], made.sparks.toList().chunked(4).filter { it[3] == 0f }.map { it[0] }.average().toFloat(), 4f)
        }
    }

    @Test fun emptyPhraseIsRefused() = assertNull(SeaText.of(phrase("\u200B"), strip, BlockLetters))

    @Test fun phrasesTakeTurnsAndTheSeaCalms() {
        val sea = SeaState()
        val first = sea.raise()
        val second = sea.raise()
        assertTrue(first != second && sea.flocks[first].fallen == 0f && sea.flocks[second].fallen < 0 && !sea.isSettled)
        sea.say(2)
        repeat(600) { sea.advance(1.0 / 120) }
        assertTrue(abs(sea.flocks[second].word - 2) < 0.01f && sea.flocks[first].fallen > 4 && sea.isSettled)
        sea.touch(0f, 0f)
        assertTrue(!sea.isSettled)
    }

    /** Фраза собрана к первому слову, стоит целой до последнего и распадается прежде, чем придёт следующая. */
    @Test fun phraseStandsUntilItIsRead() {
        val lines = listOf(
            SpokenPhrase("Сегодня я покажу этот телефон внутри.".split(" "), doubleArrayOf(2.0, 2.5, 2.8, 3.2, 3.6, 4.0)),
            SpokenPhrase(listOf("Поехали", "дальше!"), doubleArrayOf(8.0, 8.5)),
        )
        assertEquals(listOf(SeaCue(), SeaCue(0)), listOf(1.0, 1.6).map { SeaCue.at(it, lines) })
        assertEquals(listOf(0, 1, 5), listOf(2.1, 2.6, 4.1).map { SeaCue.at(it, lines).word })
        assertEquals(listOf(null, 1, null), listOf(6.0, 7.6, 30.0).map { SeaCue.at(it, lines).line })
        assertEquals(SeaCue(), SeaCue.at(5.0, emptyList()))
    }

    /** Даже в скороговорке последнее слово успевает прозвучать, а между фразами есть миг распада. */
    @Test fun quickSpeechKeepsTheOrder() {
        val lines = speech(List(60) { "слово$it" }, pace = 5.5).phrases
        for (index in 0 until lines.lastIndex) {
            val fall = SeaCue.fall(index, lines)
            assertTrue(fall > lines[index].starts.last() && fall < SeaCue.rise(index + 1, lines))
            assertTrue(SeaCue.rise(index + 1, lines) <= lines[index + 1].start)
        }
    }
}
