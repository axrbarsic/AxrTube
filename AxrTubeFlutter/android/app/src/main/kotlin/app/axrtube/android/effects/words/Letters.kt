package app.axrtube.android.effects.words

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
import android.os.Build
import java.nio.ByteBuffer

/** Слово на картинке: размер букв, левый край и базовая линия в точках картинки. */
class Printed(val text: String, val size: Float, val x: Float, val base: Float, val isBold: Boolean = false)

/** Непрозрачность букв, строки сверху вниз. У кода за ней идёт номер краски: два байта на точку. */
class Ink(val pixels: ByteBuffer, val width: Int, val height: Int, val row: Int = width, val channels: Int = 1) {
    fun at(x: Int, y: Int) = pixels.get(y * row + x).toInt() and 0xFF
}

/** Измеряет и печатает слова. За этим интерфейсом раскладка проверяется без телефона. */
interface Letters {
    fun width(text: String, size: Float): Float
    fun print(words: List<Printed>, width: Int, height: Int): Ink
}

/**
 * Системный шрифт Android. На iPhone здесь скруглённый San Francisco, на Android его нет.
 * @param isEven все знаки одной ширины, как в редакторе кода.
 */
class SystemLetters(weight: Int, isEven: Boolean = false) : Letters {
    private val family = if (isEven) Typeface.MONOSPACE else Typeface.DEFAULT
    private val usual = if (Build.VERSION.SDK_INT >= 28) Typeface.create(family, weight, false) else Typeface.create(family, if (weight < 600) Typeface.NORMAL else Typeface.BOLD)
    private val bold = Typeface.create(family, Typeface.BOLD)

    // Набор идёт то в потоке видеочипа, то в стороне, а кисть у каждого потока своя.
    private val paint = ThreadLocal.withInitial {
        Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG or Paint.LINEAR_TEXT_FLAG)
    }

    override fun width(text: String, size: Float) = brush(size).measureText(text)

    override fun print(words: List<Printed>, width: Int, height: Int): Ink {
        val page = Bitmap.createBitmap(width, height, Bitmap.Config.ALPHA_8)
        val canvas = Canvas(page)
        words.forEach { canvas.drawText(it.text, it.x, it.base, brush(it.size, it.isBold)) }
        val pixels = ByteBuffer.allocateDirect(page.byteCount)
        page.copyPixelsToBuffer(pixels)
        pixels.rewind()
        return Ink(pixels, width, height, page.rowBytes).also { page.recycle() }
    }

    private fun brush(size: Float, isBold: Boolean = false): Paint = paint.get()!!.also {
        it.textSize = size
        it.typeface = if (isBold) bold else usual
    }
}
