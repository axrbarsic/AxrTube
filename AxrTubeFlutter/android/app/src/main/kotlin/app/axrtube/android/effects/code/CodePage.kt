package app.axrtube.android.effects.code

import app.axrtube.android.effects.words.Box
import app.axrtube.android.effects.words.Ink
import app.axrtube.android.effects.words.Letters
import app.axrtube.android.effects.words.Printed
import app.axrtube.android.effects.words.SheetPage
import app.axrtube.android.effects.words.SheetStyle
import java.nio.ByteBuffer
import kotlin.math.max
import kotlin.math.min

/** Набирает кусок кода для полотна: рядом с непрозрачностью букв лежит номер краски. */
object CodePage {
    private class Spot(val run: CodeRun, val x: Float, val y: Float)

    /** @param code строки с номерами [lines]. */
    fun of(code: List<List<CodeWord>>, lines: IntRange, width: Float, density: Float, style: SheetStyle, letters: Letters, tallest: Int = 8192): SheetPage? {
        // Все знаки одной ширины: место слова считается без измерений.
        val letter = letters.width("0", style.fontSize)
        val room = ((width - SheetPage.MARGIN * 2) / letter).toInt()
        if (room <= 12 || density <= 0 || code.isEmpty()) return null
        val spots = mutableListOf<Spot>()
        var top = 0f
        val placed = code.map { words ->
            // Глубокий отступ съел бы половину узкого экрана.
            val indent = min(words.first().gap / 2, 10)
            var at = indent
            words.mapIndexed { index, word ->
                if (index > 0) at += min(word.gap, 1)
                if (at > indent && at + word.length > room) {
                    at = indent + 2
                    top += style.rowHeight
                }
                var x = SheetPage.MARGIN + at * letter
                val box = Box(x, top, word.length * letter, style.rowHeight)
                for (run in word.runs) {
                    spots += Spot(run, x, top)
                    x += run.text.length * letter
                }
                at += word.length
                box
            }.also { top += style.rowHeight + style.lineGap }
        }
        val scale = min(density, tallest / top)
        val printed = spots.map {
            Printed(it.run.text, style.fontSize * scale, it.x * scale, (it.y + style.rowHeight * 0.72f) * scale, it.run.ink == CodeInk.KEYWORD)
        }
        val ink = letters.print(printed, max((width * scale).toInt(), 1), max((top * scale).toInt(), 1))
        return SheetPage(style, lines, width, top, placed, paint(ink, spots, letter * scale, style.rowHeight * scale, scale))
    }

    /** Кладёт за каждой точкой букв номер её краски. */
    private fun paint(ink: Ink, spots: List<Spot>, letter: Float, row: Float, scale: Float): Ink {
        val both = ByteArray(ink.width * ink.height * 2)
        val line = ByteArray(ink.row)
        for (y in 0 until ink.height) {
            ink.pixels.position(y * ink.row)
            ink.pixels.get(line, 0, min(ink.row, ink.pixels.remaining()))
            for (x in 0 until ink.width) both[(y * ink.width + x) * 2] = line[x]
        }
        ink.pixels.rewind()
        for (spot in spots) {
            val left = (spot.x * scale).toInt().coerceIn(0, ink.width)
            val right = (spot.x * scale + spot.run.text.length * letter).toInt().coerceIn(left, ink.width)
            val color = ((spot.run.ink.ordinal + 1) * 255 / 8).toByte()
            for (y in (spot.y * scale).toInt() until min((spot.y * scale + row).toInt(), ink.height)) {
                for (x in left until right) both[(y * ink.width + x) * 2 + 1] = color
            }
        }
        val pixels = ByteBuffer.allocateDirect(both.size).put(both)
        pixels.rewind()
        return Ink(pixels, ink.width, ink.height, channels = 2)
    }
}
