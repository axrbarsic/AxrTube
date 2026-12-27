package app.axrtube.android.film

import java.net.InetAddress
import java.net.Socket
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Test

class FilmDoorTest {
    @After fun shut() = FilmDoor.shut()

    private fun call(door: FilmDoor, key: String) =
        Socket(InetAddress.getLoopbackAddress(), door.port).apply { getOutputStream().write(FilmTalk.ask(key, 0)) }

    @Test fun onlyTheComputerWithTheKeyGetsThrough() {
        val door = FilmDoor.open()
        val stranger = call(door, "чужой")
        assertEquals(-1, stranger.getInputStream().read())

        val own = call(door, door.key)
        val line = door.line()
        line.getOutputStream().write(7)
        assertEquals(7, own.getInputStream().read())
    }

    @Test fun everyFilmHasItsOwnKey() {
        val first = FilmDoor.open()
        val old = call(first, first.key)
        val second = FilmDoor.open()
        assertNotEquals(first.key, second.key)
        assertNull(FilmDoor.of(first.key))
        assertSame(second, FilmDoor.of(second.key))
        old.close()
    }
}
