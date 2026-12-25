package app.axrtube.android.effects.code

import app.axrtube.android.effects.words.BlockLetters
import app.axrtube.android.effects.words.SheetStyle
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.util.zip.Inflater
import java.util.zip.InflaterInputStream

class CodeTest {
    private companion object {
        /** Тот же архив, что попадёт в приложение: его собирает сборка. */
        val packed = File(System.getProperty("axr.code"))
        val shelf = CodeShelf({ packed.inputStream() }, File.createTempFile("read", null).also { it.delete() })
        val library by lazy {
            CodeLibrary(InflaterInputStream(packed.inputStream(), Inflater(true)).use { it.readBytes().decodeToString() })
        }
    }

    private fun inks(line: String, tongue: CodeTongue = CodeTongue.SWIFT) =
        CodeLexer.words(line, tongue).flatMap { it.runs }.map { "${it.ink.name.lowercase()}:${it.text}" }

    @Test fun colorsSwift() {
        assertEquals(
            listOf("keyword:let", "plain:a", "sign:=", "type:Image", "bracket:(", "string:\"x", "string:\\\"", "string:y\"", "bracket:)", "comment://", "comment:конец"),
            inks("let a = Image(\"x \\\" y\") // конец"),
        )
        assertEquals(
            listOf("plain:view", "sign:.", "member:layer", "sign:.", "call:run", "bracket:(", "label:for", "sign::", "number:0x1F", "sign:,", "constant:nil", "bracket:)"),
            inks("  view.layer.run(for: 0x1F, nil)"),
        )
        assertEquals(listOf("attribute:@State", "flow:case", "sign:.", "case:default"), inks("@State case .default"))
        assertEquals(listOf("flow:default", "sign::", "flow:return"), inks("default: return"))
        assertEquals(listOf("keyword:func", "call:sort", "sign:<", "type:T", "sign:>", "bracket:()"), inks("func sort<T>()"))
        assertEquals(listOf(4, 2), CodeLexer.words("    a  b").map { it.gap })
        assertEquals(listOf("string:float", "string:x;"), inks("float x;", CodeTongue.TEXT))
    }

    @Test fun colorsCodeInsideStrings() {
        assertEquals(
            listOf("string:\"до", "bracket:\\(", "plain:list", "sign:.", "member:count", "bracket:)", "string:после\""),
            inks("\"до \\(list.count) после\""),
        )
        assertEquals(listOf("string:\"\\(нет\""), inks("\"\\(нет\""))
    }

    @Test fun colorsShaders() {
        assertEquals(
            listOf("keyword:fragment", "type:float4", "call:dot", "bracket:(", "type:Dot", "plain:in", "bracket:)"),
            inks("fragment float4 dot(Dot in)", CodeTongue.SHADER),
        )
        val piece = CodePiece("A.swift", listOf("let a = \"\"\"", "float2 to = at * 2.0;", "\"\"\""), setOf(1))
        assertEquals(listOf(CodeTongue.SWIFT, CodeTongue.SHADER, CodeTongue.SWIFT), piece.lines.indices.map(piece::tongue))
        assertEquals(CodeTongue.TEXT, CodePiece("A.swift", listOf("a", "просто текст"), setOf(1)).tongue(1))
        val shaders = library.pieces.filter { it.isShader }
        assertTrue("${shaders.size}", shaders.size > 20)
    }

    /** Раскраска ничего не теряет ни в одной строке настоящего кода. */
    @Test fun keepsEveryLetter() {
        val lines = library.pieces.flatMap { it.lines }
        assertTrue("${lines.size}", lines.size > 20_000)
        for (line in lines) {
            for (tongue in CodeTongue.entries) {
                val words = CodeLexer.words(line, tongue)
                assertEquals(line.filterNot { it.isWhitespace() }, words.joinToString("") { word -> word.runs.joinToString("") { it.text } })
                assertTrue(words.all { it.length <= CodeLexer.WIDEST })
            }
        }
    }

    @Test fun nothingRepeatsUntilAllIsReadEvenAfterRestart() {
        val files = (0 until 40).joinToString("\n") { file -> "\u0001F$file.swift\n" + (0 until 8).joinToString("\n") { "let v$it = $file" } }
        val small = CodeLibrary(files)
        assertEquals(40, small.pieces.size)
        var saved = ByteArray(0)
        val heads = List(4) {
            // Каждый запуск берёт десять кусков: по девять строк, девяносто строк впереди.
            val tape = CodeTape(small, saved) { saved = it }
            tape.slice(0 until tape.place.count).filter { it.first().runs.first().ink == CodeInk.COMMENT }.map { it[1].runs.first().text }
        }.flatten()
        assertEquals(40, heads.toSet().size)
        assertEquals(40, heads.size)
        assertTrue(CodeTape(small, saved) {}.place.count >= CodeTape.AHEAD)
        assertArrayEquals(saved.sortedArray(), CodeTape.bytes(CodeTape.marks(saved)).sortedArray())
    }

    @Test fun cursorReadsWordByWordWithoutEnd() {
        val tape = CodeTape(library, null) {}
        var last = tape.place
        repeat(120 * 60) {
            tape.advance(1 / 120.0)
            val now = tape.place
            assertTrue(now.line > last.line || now.line == last.line && now.word in last.word..last.word + 1)
            last = now
        }
        // Быстрее строки за полсекунды глаз не успел бы, медленнее полутора было бы скучно.
        assertTrue("${60.0 / last.line}", 60.0 / last.line in 0.4..1.5)
    }

    @Test fun pageHoldsCodeInsideTheScreenAndPaintsIt() {
        val tape = shelf.tape
        for ((style, width) in listOf(SheetStyle.CODE_STRIP to 378f, SheetStyle.CODE_STAGE to 440f)) {
            val lines = 40 - minOf(style.before, 40)..minOf(40 + style.after, tape.place.count - 1)
            val page = CodePage.of(tape.slice(lines), lines, width, 1f, style, BlockLetters)!!
            assertTrue(page.covers(40, tape.place.count))
            assertTrue(page.words.flatten().all { it.x >= 17 && it.right <= width - 16 })
            assertEquals(page.ink.width * page.ink.height * 2, page.ink.pixels.capacity())
            // Под каждой напечатанной точкой лежит краска.
            for (at in 0 until page.ink.width * page.ink.height) {
                if (page.ink.pixels.get(at * 2).toInt() != 0) assertTrue(page.ink.pixels.get(at * 2 + 1).toInt() != 0)
            }
        }
    }
}
