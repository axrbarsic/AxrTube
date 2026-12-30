package app.axrtube.android.effects

import app.axrtube.android.effects.words.Ink
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.max
import android.opengl.GLES30 as GL

/** Картинка в памяти видеочипа: в неё рисуют, из неё читают, или в ней лежит ряд чисел. */
class Target(private val format: Format, val width: Int, val height: Int, hasMips: Boolean = false) {
    enum class Format(val inner: Int, val part: Int, val parts: Int, val isExact: Boolean) {
        LIGHT(GL.GL_R16F, GL.GL_RED, 1, false),
        FLOW(GL.GL_RG16F, GL.GL_RG, 2, false),
        COLOR(GL.GL_RGBA16F, GL.GL_RGBA, 4, false),
        PICTURE(GL.GL_RGBA8, GL.GL_RGBA, 4, false),
        INK(GL.GL_R8, GL.GL_RED, 1, false),
        CODE(GL.GL_RG8, GL.GL_RG, 2, false),
        NUMBERS(GL.GL_R32F, GL.GL_RED, 1, true),
        PAIRS(GL.GL_RG32F, GL.GL_RG, 2, true),
        PLACES(GL.GL_RGBA32F, GL.GL_RGBA, 4, true),
    }

    val id = IntArray(1).also { GL.glGenTextures(1, it, 0) }[0]
    private var frame = 0
    private val upload by lazy { ByteBuffer.allocateDirect(width * height * format.parts * 4).order(ByteOrder.nativeOrder()).asFloatBuffer() }

    init {
        GL.glBindTexture(GL.GL_TEXTURE_2D, id)
        val levels = if (hasMips) 32 - Integer.numberOfLeadingZeros(max(width, height)) else 1
        GL.glTexStorage2D(GL.GL_TEXTURE_2D, levels, format.inner, width, height)
        val near = if (format.isExact) GL.GL_NEAREST else GL.GL_LINEAR
        GL.glTexParameteri(GL.GL_TEXTURE_2D, GL.GL_TEXTURE_MIN_FILTER, if (hasMips) GL.GL_LINEAR_MIPMAP_LINEAR else near)
        GL.glTexParameteri(GL.GL_TEXTURE_2D, GL.GL_TEXTURE_MAG_FILTER, near)
        GL.glTexParameteri(GL.GL_TEXTURE_2D, GL.GL_TEXTURE_WRAP_S, GL.GL_CLAMP_TO_EDGE)
        GL.glTexParameteri(GL.GL_TEXTURE_2D, GL.GL_TEXTURE_WRAP_T, GL.GL_CLAMP_TO_EDGE)
        if (!format.isExact) {
            // В новой памяти мусор: без очистки дым начался бы со случайных пятен.
            draw()
            GL.glClearColor(0f, 0f, 0f, 0f)
            GL.glClear(GL.GL_COLOR_BUFFER_BIT)
        }
    }

    /** Кладёт ряд чисел. */
    fun fill(values: FloatArray) {
        upload.clear()
        upload.put(values, 0, width * height * format.parts).flip()
        GL.glBindTexture(GL.GL_TEXTURE_2D, id)
        GL.glTexSubImage2D(GL.GL_TEXTURE_2D, 0, 0, 0, width, height, format.part, GL.GL_FLOAT, upload)
    }

    /** Кладёт напечатанный текст. */
    private fun print(ink: Ink) {
        GL.glBindTexture(GL.GL_TEXTURE_2D, id)
        GL.glPixelStorei(GL.GL_UNPACK_ALIGNMENT, 1)
        GL.glPixelStorei(GL.GL_UNPACK_ROW_LENGTH, ink.row)
        GL.glTexSubImage2D(GL.GL_TEXTURE_2D, 0, 0, 0, width, height, format.part, GL.GL_UNSIGNED_BYTE, ink.pixels)
        GL.glPixelStorei(GL.GL_UNPACK_ROW_LENGTH, 0)
        GL.glPixelStorei(GL.GL_UNPACK_ALIGNMENT, 4)
    }

    /** Дальше рисуем сюда. */
    fun draw() {
        if (frame == 0) {
            frame = newFrame()
            GL.glBindFramebuffer(GL.GL_FRAMEBUFFER, frame)
            GL.glFramebufferTexture2D(GL.GL_FRAMEBUFFER, GL.GL_COLOR_ATTACHMENT0, GL.GL_TEXTURE_2D, id, 0)
            checkFrame(format.name)
        }
        GL.glBindFramebuffer(GL.GL_FRAMEBUFFER, frame)
        GL.glViewport(0, 0, width, height)
    }

    /** Готовит уменьшенные копии: из них берётся сияние. */
    fun shrink() {
        GL.glBindTexture(GL.GL_TEXTURE_2D, id)
        GL.glGenerateMipmap(GL.GL_TEXTURE_2D)
    }

    fun release() {
        GL.glDeleteTextures(1, intArrayOf(id), 0)
        if (frame != 0) GL.glDeleteFramebuffers(1, intArrayOf(frame), 0)
    }

    companion object {
        fun of(ink: Ink) = Target(if (ink.channels == 2) Format.CODE else Format.INK, ink.width, ink.height).also { it.print(ink) }

        fun newFrame() = IntArray(1).also { GL.glGenFramebuffers(1, it, 0) }[0]

        fun checkFrame(name: String) {
            val status = GL.glCheckFramebufferStatus(GL.GL_FRAMEBUFFER)
            if (status != GL.GL_FRAMEBUFFER_COMPLETE) throw GraphicsRefused("холст $name: $status")
        }
    }
}

/** Две копии: из одной читают, в другую пишут, затем меняются местами. */
class TargetPair(format: Target.Format, width: Int, height: Int, hasMips: Boolean = false) {
    var now = Target(format, width, height, hasMips)
        private set
    var next = Target(format, width, height, hasMips)
        private set

    fun swap() {
        now = next.also { next = now }
    }

    fun release() {
        now.release()
        next.release()
    }
}

/** Рисует один треугольник на весь холст. */
fun drawWhole() = GL.glDrawArrays(GL.GL_TRIANGLES, 0, 3)

/** Заливает холст фоном темы, а без темы пустотой. */
fun clearTo(palette: Palette?) {
    val color = palette?.colors
    if (color == null) GL.glClearColor(0f, 0f, 0f, 0f) else GL.glClearColor(color[0], color[1], color[2], 1f)
    GL.glClear(GL.GL_COLOR_BUFFER_BIT)
}

/** Сам экран: туда идёт готовый кадр. */
fun drawToScreen(width: Int, height: Int) {
    GL.glBindFramebuffer(GL.GL_FRAMEBUFFER, 0)
    GL.glViewport(0, 0, width, height)
}
