package app.axrtube.android.effects.code

import java.io.File
import java.io.IOException
import java.io.InputStream
import java.util.concurrent.Executors
import java.util.zip.Inflater
import java.util.zip.InflaterInputStream

/** Где лежит собственный код приложения и что из него уже прочитано. Лента на всё приложение одна. */
class CodeShelf(private val open: () -> InputStream, private val memory: File) {
    /** Распаковать и разрезать весь код — доли секунды, поэтому первый раз звать в стороне от кадров. */
    val tape: CodeTape by lazy {
        val text = InflaterInputStream(open(), Inflater(true)).use { it.readBytes().decodeToString() }
        val library = CodeLibrary(text)
        check(library.pieces.isNotEmpty()) { "кода в приложении нет" }
        CodeTape(library, if (memory.exists()) memory.readBytes() else null, ::keep)
    }

    private fun keep(marks: ByteArray) = writer.execute {
        try {
            memory.writeBytes(marks)
        } catch (_: IOException) {
            // Нет места: после перезапуска кусок может повториться.
        }
    }

    private companion object {
        val writer = Executors.newSingleThreadExecutor { Thread(it, "axrtube-code").apply { isDaemon = true } }
    }
}
