package app.axrtube.android.effects

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import kotlin.math.abs
import kotlin.random.Random

class SwarmTest {
    private fun run(temper: SwarmTemper, seconds: Int, calm: Boolean = false, hit: (Int) -> Float = { 0f }): List<Shape> {
        val director = SwarmDirector(temper, calm, Random(4))
        val shapes = mutableListOf(director.act.main.shape)
        var act = director.act
        repeat(seconds * 120) {
            director.advance(1.0 / 120, 0.6f, 0f, hit(it))
            if (director.act !== act) shapes += director.act.main.shape
            act = director.act
            val long = director.pose.run { x * x + y * y + z * z + w * w }
            assertEquals(1.0, long, 1e-6)
            assertTrue(director.distance in 3.0..5.2)
        }
        return shapes
    }

    @Test fun flowChangesShapesWithoutQuickRepeats() {
        val shapes = run(SwarmTemper.flow, 120)
        assertTrue(shapes.size in 14..30)
        shapes.windowed(7).forEach { assertEquals(7, it.toSet().size) }
        assertTrue(shapes.all { it in Shape.flowing })
    }

    @Test fun pulseChangesSeveralTimesASecond() {
        val shapes = run(SwarmTemper.pulse, 30, hit = { if (it % 36 == 0) 0.8f else 0f })
        assertTrue(shapes.size > 75)
    }

    @Test fun calmDoesNotTumble() {
        val director = SwarmDirector(SwarmTemper.flow, isCalm = true, luck = Random(2))
        repeat(120 * 40) {
            director.advance(1.0 / 120, 0.6f, 0f, 0.9f)
            assertEquals(0f, director.spin[3], 0f)
        }
    }

    @Test fun reshapedFigureStaysInPlace() {
        val figure = SwarmFigure.random(listOf(Shape.KNOT), Random(1))
        val fresh = figure.reshaped(Random(9))
        assertEquals(listOf(figure.shape, figure.size, figure.seed, figure.pace, figure.gap), listOf(fresh.shape, fresh.size, fresh.seed, fresh.pace, fresh.gap))
        assertTrue(fresh.a != figure.a && abs(fresh.pace) in 0.5f..1.5f)
    }

    @Test fun everyShaderFileOpensWithItsParts() {
        val folder = File("src/main/assets/effects")
        val files = ShaderFiles { File(folder, it).readText() }
        val names = folder.list()!!.filter { it.endsWith(".vert") || it.endsWith(".frag") }
        assertTrue(names.size >= 32)
        for (name in names) {
            val source = files.source(name)
            assertTrue(name, source.startsWith("#version 300 es\n") && "#include" !in source && "void main()" in source)
        }
        // Программы просят файлы по именам: опечатка всплыла бы только на телефоне.
        val asked = File("src/main/kotlin/app/axrtube/android/effects").walk().filter { it.isFile }.toList()
            .flatMap { Regex("\"(\\w+\\.(?:vert|frag))\"").findAll(it.readText()).map { found -> found.groupValues[1] } }.toSet()
        assertEquals(asked, names.toSet())
    }

    /** Числа передаются по именам, а неизвестное имя молча пропускается: сверяем их заранее. */
    @Test fun everyNumberSentHasItsPlace() {
        val shaders = File("src/main/assets/effects").listFiles()!!.joinToString("\n") { it.readText() }
        val sent = File("src/main/kotlin/app/axrtube/android/effects").walk().filter { it.isFile }.toList()
            .flatMap { Regex("\"(\\w+)\\.(\\w+)\" to").findAll(it.readText()).map { found -> found.groupValues[1] to found.groupValues[2] } }.toSet()
        assertTrue(sent.size > 30)
        for ((owner, field) in sent) {
            val kinds = Regex("uniform (\\w+) $owner;").findAll(shaders).map { it.groupValues[1] }.toList()
            val bodies = kinds.map { shaders.substringAfter("struct $it {").substringBefore("};") }
            assertTrue("$owner.$field", bodies.any { Regex("[ ,]$field(\\[\\d])?[,;]").containsMatchIn(it) })
        }
    }
}
