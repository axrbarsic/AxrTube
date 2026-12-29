package app.axrtube.android.parcel

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class TalkTest {
    @Test
    fun `папка с подпапками доходит целиком`() = Rig().use { rig ->
        val photo = Rig.noise(3_000_000)
        val text = "строка текста ".repeat(40_000).toByteArray()
        rig.write("Отпуск/день 1/море.jpg", photo)
        rig.write("Отпуск/заметки.txt", text)
        rig.write("Отпуск/пусто.dat", ByteArray(0))
        rig.write("Отпуск/.DS_Store", ByteArray(1))
        File(rig.from, "Отпуск/пустая").mkdirs()
        repeat(300) { rig.write("Отпуск/мелочь/$it.txt", "файл $it".toByteArray()) }
        val (sent, got) = rig.pass(File(rig.from, "Отпуск"))
        assertNull(sent)
        assertEquals(listOf("Отпуск"), got.getOrThrow().map { it.name })
        assertArrayEquals(photo, rig.read("Отпуск/день 1/море.jpg"))
        assertArrayEquals(text, rig.read("Отпуск/заметки.txt"))
        assertEquals(0, rig.read("Отпуск/пусто.dat")!!.size)
        assertEquals("файл 299", String(rig.read("Отпуск/мелочь/299.txt")!!))
        assertNull(rig.read("Отпуск/.DS_Store"))
        assertTrue(File(rig.places.target, "Отпуск/пустая").isDirectory)
        assertEquals("лишнего не осталось", 0, rig.places.yard.list()!!.size + rig.places.notes.list()!!.size)
    }

    @Test
    fun `после обрыва продолжает с того же места`() = Rig().use { rig ->
        val all = (0 until 6).associate { "Дом/$it/файл.bin" to Rig.noise(10_000_000) }
        all.forEach(rig::write)
        val chosen = File(rig.from, "Дом")
        var had = 0L
        for (cut in listOf(12_000_000L, 30_000_000L, 45_000_000L)) {
            val (sent, got) = rig.pass(chosen, cutAt = cut)
            assertTrue(sent!!.isLost && got.isFailure)
            assertNull("наполовину готовую папку человек не видит", rig.read("Дом/0/файл.bin"))
            assertTrue("ничего не потеряно", rig.progress.first() >= had)
            had = rig.progress.last()
            rig.progress.clear()
        }
        val (sent, _) = rig.pass(chosen)
        assertNull(sent)
        assertTrue("докачали только остаток", rig.progress.first() > 40_000_000)
        all.forEach { (path, data) -> assertArrayEquals(data, rig.read(path)) }
    }

    @Test
    fun `изменённый файл идёт заново, а испорченное начало не склеивается`() = Rig().use { rig ->
        val place = rig.write("видео.bin", Rig.noise(20_000_000))
        rig.pass(place, cutAt = 8_000_000)
        val part = File(rig.places.yard, "${rig.id}/parts").listFiles()!!.single()
        part.writeBytes(ByteArray(part.length().toInt()))
        assertNull(rig.pass(place).first)
        assertArrayEquals(place.readBytes(), rig.read("видео.bin"))
        rig.progress.clear()
        val second = Rig()
        val other = second.write("видео.bin", Rig.noise(20_000_000))
        second.pass(other, cutAt = 8_000_000)
        val fresh = Rig.noise(21_000_000)
        other.writeBytes(fresh)
        second.progress.clear()
        assertNull(second.pass(other).first)
        assertEquals(0L, second.progress.first())
        assertArrayEquals(fresh, second.read("видео.bin"))
        second.close()
    }

    @Test
    fun `чужого не слышно, а отказ и нехватка места понятны`() = Rig().use { rig ->
        val place = rig.write("а.txt", Rig.noise(1000))
        assertTrue(rig.pass(place, other = "чужой").second.isFailure)
        rig.welcome = null
        assertEquals("На другом устройстве отказались принять", rig.pass(place).first!!.text)
        rig.welcome = "pass"
        rig.room = 1000
        assertEquals("Не хватает места на принимающем устройстве", rig.pass(place).first!!.text)
        assertNull(rig.read("а.txt"))
    }

    @Test
    fun `занятое имя не затирается, запретные знаки и похожие имена не теряют файлов`() = Rig().use { rig ->
        rig.places.target.mkdirs()
        File(rig.places.target, "Отчёт.pdf").writeText("старый")
        assertNull(rig.pass(rig.write("Отчёт.pdf", "новый".toByteArray())).first)
        assertEquals("старый", String(rig.read("Отчёт.pdf")!!))
        assertEquals("новый", String(rig.read("Отчёт 2.pdf")!!))

        val cargo = Cargo(rig.id, "П", listOf(Item("П/а:б.txt", 1, 1), Item("П/а?б.txt", 1, 1), Item("П/А_Б.txt", 1, 1)), listOf("П"))
        val inbox = Inbox(cargo, rig.places.notes, rig.places.yard, rig.places.target)
        cargo.items.indices.forEach {
            inbox.begin(it, 0)
            inbox.add(byteArrayOf(it.toByte()))
            inbox.end(sha256().digest(byteArrayOf(it.toByte())).hex())
        }
        assertTrue(inbox.needs().isEmpty())
        val names = inbox.deliver().single().list()!!
        assertEquals(3, names.map { it.lowercase() }.toSet().size)
        assertTrue(names.none { ':' in it || '?' in it })
    }

    @Test
    fun `буква с Mac приходит целой`() = assertEquals("й.txt", Names.clean("и\u0306.txt"))

    @Test
    fun `опасные имена не проходят`() {
        for (path in listOf("../a", "a/../b", "/a", "a//b", "a/.", "", "a\u0000")) assertFalse(path, Cargo.isSafe(path))
        assertTrue(Cargo.isSafe("Отпуск/день 1/море.jpg"))
    }

    @Test
    fun `сжимается только полезное`() {
        val text = "слово ".repeat(5000).toByteArray()
        val small = Packing(Item("a.txt", text.size.toLong(), 0)).pack(text, text.size)
        assertNotNull(small)
        assertArrayEquals(text, Packing.unpack(small!!))
        assertNull(Packing(Item("a.jpg", text.size.toLong(), 0)).pack(text, text.size))
        val noise = Rig.noise(50_000)
        assertNull(Packing(Item("a.bin", 50_000, 0)).pack(noise, noise.size))
        assertNull(Packing.unpack(small.copyOf(small.size / 2)))
    }
}
