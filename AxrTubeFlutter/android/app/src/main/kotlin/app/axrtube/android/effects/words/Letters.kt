package app.axrtube.android.effects.words

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
import android.os.Build
import java.nio.ByteBuffer

/** Слово на картинке: размер букв, левый край и базовая линия в точках картинки. */
class Printed(val text: String, val size: Float, val x: Float, val base: Float)

/** Непрозрачность букв, один байт на точку, строки сверху вниз. */
class Ink(val pixels: ByteBuffer, val width: Int, val height: Int, val row: Int = width) {
    fun at(x: Int, y: Int) = pixels.get(y * row + x).toInt() and 0xFF
}

/** Измеряет и печатает слова. За этим интерфейсом раскладка проверяется без телефона. */
interface Letters {
    fun width(text: String, size: Float): Float
    fun print(words: List<Printed>, width: Int, height: Int): Ink
}

/** Системный шрифт Android. На iPhone здесь скруглённый San Francisco, на Android его нет. */
class SystemLetters(private val weight: Int) : Letters {
    // Набор идёт то в потоке видеочипа, то в стороне, а кисть у каждого потока своя.
    private val paint = ThreadLocal.withInitial {
        Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG or Paint.LINEAR_TEXT_FLAG).apply {
            typeface = if (Build.VERSION.SDK_INT >= 28) Typeface.create(Typeface.DEFAULT, weight, false) else Typeface.DEFAULT_BOLD
        }
    }

    override fun width(text: String, size: Float) = brush(size).measureText(text)

    override fun print(words: List<Printed>, width: Int, height: Int): Ink {
        val page = Bitmap.createBitmap(width, height, Bitmap.Config.ALPHA_8)
        val canvas = Canvas(page)
        words.forEach { canvas.drawText(it.text, it.x, it.base, brush(it.size)) }
        val pixels = ByteBuffer.allocateDirect(page.byteCount)
        page.copyPixelsToBuffer(pixels)
        pixels.rewind()
        return Ink(pixels, width, height, page.rowBytes).also { page.recycle() }
    }

    private fun brush(size: Float): Paint = paint.get()!!.also { it.textSize = size }
}
