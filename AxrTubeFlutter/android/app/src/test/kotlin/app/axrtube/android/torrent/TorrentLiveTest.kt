package app.axrtube.android.torrent

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeNotNull
import org.junit.Test
import java.io.File
import java.nio.file.Files

/**
 * Живая проба на компьютере: свободный фильм из настоящей раздачи. Сама по себе не запускается, ей нужны
 * `TORRENT_LIB` — библиотека libtorrent4j для компьютера — и `TORRENT` — ссылка magnet.
 */
class TorrentLiveTest {
    @Test fun `фильм читается с начала, с конца и после перезапуска`() {
        val library = System.getenv("TORRENT_LIB")
        val magnet = System.getenv("TORRENT")
        assumeNotNull(library, magnet)
        System.setProperty("libtorrent4j.jni.path", library!!)
        val home = Files.createTempDirectory("torrent").toFile()
        val memory = File(home, "memory")
        val room = File(home, "films")
        try {
            var engine = TorrentEngine(memory, room)
            val from = System.nanoTime()
            fun tell(what: String) = println("[live] $what: ${(System.nanoTime() - from) / 1_000_000} мс, ${engine.news().map { "${it.peers} чел., ${it.speed.toInt() shr 10} КБ/с" }}")
            val news = engine.add(magnet!!.toByteArray())
            tell("раздача открылась")
            val index = news.files.indices.maxBy { news.files[it].second }
            engine.choose(news.id, setOf(index))
            tell("выбран файл")
            engine.resume(news.id)
            val start = ByteArray(1 shl 20)
            val tail = ByteArray(1 shl 16)
            fun fill(film: TorrentFilm, at: Long, into: ByteArray) {
                var done = 0
                while (done < into.size) done += film.read(at + done, into, done, into.size - done)
            }
            val address = "torrent:${news.id}/$index"
            TorrentFilm.open(engine, address).use { film ->
                assertEquals(news.files[index].second, film.length)
                fill(film, 0, start)
                tell("первый мегабайт")
                fill(film, film.length - tail.size, tail)
                tell("самый конец")
                fill(film, film.length / 2, ByteArray(1 shl 20))
                tell("середина после перемотки")
                assertEquals(-1, film.read(film.length, tail, 0, 1))
            }
            assertEquals("ftyp", String(start, 4, 4, Charsets.US_ASCII))
            val seen = engine.news().single()
            assertTrue(seen.isLive || seen.done[index] == film(seen, index))
            // Качается только выбранное: у остальных файлов разве что общий с фильмом кусок.
            assertEquals(1, seen.done.count { it > 4 shl 20 })
            engine.pause(news.id)
            Thread.sleep(1500)
            engine.stop()

            engine = TorrentEngine(memory, room)
            val again = engine.news().single()
            assertEquals(news.name, again.name)
            assertEquals(false, again.isLive)
            Thread.sleep(1500)
            val copy = ByteArray(start.size)
            TorrentFilm.open(engine, address).use { fill(it, 0, copy) }
            tell("после перезапуска")
            assertArrayEquals(start, copy)
            engine.remove(news.id, withFiles = true)
            assertEquals(0, engine.news().size)
            Thread.sleep(1500)
            assertEquals(emptyList<String>(), room.walk().filter(File::isFile).map(File::getName).toList())
            engine.stop()
        } finally {
            home.deleteRecursively()
        }
    }

    private fun film(news: TorrentNews, index: Int) = news.files[index].second
}
