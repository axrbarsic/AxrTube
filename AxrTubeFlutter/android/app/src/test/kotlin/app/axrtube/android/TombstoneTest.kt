package app.axrtube.android

import java.io.ByteArrayOutputStream
import org.junit.Assert.assertEquals
import org.junit.Test

class TombstoneTest {
    private fun message(vararg fields: Pair<Int, Any>) = ByteArrayOutputStream().apply {
        fun varint(value: Long) {
            var left = value
            while (left > 127) {
                write((left and 127 or 128).toInt())
                left = left ushr 7
            }
            write(left.toInt())
        }
        for ((field, value) in fields) {
            val body = (value as? String)?.toByteArray() ?: value as? ByteArray
            varint((field shl 3 or if (body == null) 0 else 2).toLong())
            if (body == null) varint((value as Int).toLong()) else varint(body.size.toLong()).also { write(body) }
        }
    }.toByteArray()

    @Test fun namesSignalAndCallsOfFallenThread() {
        fun thread(id: Int, name: String, vararg calls: ByteArray) =
            message(1 to id, 2 to message(1 to id, 2 to name, *calls.map { 4 to it }.toTypedArray()))
        val bytes = message(
            5 to 300, 6 to 4321,
            10 to message(1 to 11, 2 to "SIGSEGV", 4 to "SEGV_MAPERR"),
            16 to thread(1, "main", message(4 to "чужой")),
            16 to thread(
                4321, "axrtube-effect",
                message(1 to 4096, 4 to "eglSwapBuffers", 5 to 40, 6 to "/system/lib64/libEGL.so"),
                message(1 to 4096, 6 to "/vendor/lib64/libGLES.so"),
            ),
        )
        assertEquals(
            "SIGSEGV, SEGV_MAPERR, поток axrtube-effect\nlibEGL.so eglSwapBuffers+40\nlibGLES.so 0x1000+0",
            Tombstone.read(bytes),
        )
    }
}
