package app.axrtube.android.torrent

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeNotNull
import org.junit.Test
import java.io.File
import java.io.IOException
import java.net.DatagramSocket
import java.net.InetAddress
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
            var engine = TorrentEngine(memory, room).apply { setRules(mayRoam = false, needsVpn = false) }
            val from = System.nanoTime()
            fun tell(what: String) = println("[live] $what: ${(System.nanoTime() - from) / 1_000_000} мс, ${engine.news().map { "${it.peers} чел., ${it.speed.toInt() shr 10} КБ/с" }}")
            val news = engine.add(magnet!!.toByteArray())
            tell("раздача открылась")
            val index = news.files.indices.maxBy { news.files[it].size }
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
                assertEquals(news.files[index].size, film.length)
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

            engine = TorrentEngine(memory, room).apply { setRules(mayRoam = false, needsVpn = false) }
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

    /** Домашний адрес компьютера играет туннель VPN: включили, выключили, сменили на мёртвый. */
    @Test fun `без VPN у движка нет ни одного соединения`() {
        val library = System.getenv("TORRENT_LIB")
        val magnet = System.getenv("TORRENT")
        assumeNotNull(library, magnet)
        System.setProperty("libtorrent4j.jni.path", library!!)
        val mine = DatagramSocket().use {
            it.connect(InetAddress.getByName("1.1.1.1"), 9)
            it.localAddress.hostAddress!!
        }
        val home = Files.createTempDirectory("torrent").toFile()
        val engine = TorrentEngine(File(home, "memory"), File(home, "films"))
        val me = ProcessBuilder("sh", "-c", "echo \$PPID").start().inputStream.bufferedReader().readText().trim()
        fun outside() = ProcessBuilder("lsof", "-nP", "-a", "-p", me, "-i").start()
            .inputStream.bufferedReader().readLines().drop(1).filter { "127.0.0.1" !in it && "[::1]" !in it && "CLOSED" !in it }
        fun busiest(seconds: Int) = (1..seconds).maxOf {
            Thread.sleep(1000)
            outside().size
        }
        try {
            assertThrows(IOException::class.java) { engine.add(magnet!!.toByteArray()) }
            engine.setNet(true, listOf(mine))
            val news = engine.add(magnet!!.toByteArray())
            engine.choose(news.id, setOf(news.files.indices.maxBy { news.files[it].size }))
            engine.resume(news.id)
            busiest(12)
            val got = engine.news().single().done.sum()
            println("[live] через туннель пришло ${got shr 10} КБ")
            assertTrue(got > 0)
            engine.setNet(true, emptyList())
            Thread.sleep(1000)
            assertEquals(emptyList<String>(), outside())
            assertEquals(0, busiest(8))
            assertEquals("Жду VPN", engine.news().single().problem)
            engine.setNet(true, listOf(mine))
            busiest(12)
            assertTrue(engine.news().single().done.sum().also { println("[live] туннель вернулся: ${it shr 10} КБ") } > got)
            engine.setNet(true, listOf("10.99.0.2"))
            assertEquals(0, busiest(8))
        } finally {
            engine.stop()
            home.deleteRecursively()
        }
    }

    private fun film(news: TorrentNews, index: Int) = news.files[index].size
}
