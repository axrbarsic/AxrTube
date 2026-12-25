package app.axrtube.android.effects

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import android.opengl.GLES30 as GL

/** Частицы в памяти видеочипа: место со светом и скорость. Прежние места остаются до следующего кадра. */
class Motes(private val count: Int, start: FloatArray? = null) {
    private var now = 0
    private var before = 0

    init {
        val ids = IntArray(2).also { GL.glGenBuffers(2, it, 0) }
        for (id in ids) {
            GL.glBindBuffer(GL.GL_ARRAY_BUFFER, id)
            GL.glBufferData(GL.GL_ARRAY_BUFFER, count * STRIDE, start?.let(::packed), GL.GL_DYNAMIC_COPY)
        }
        GL.glBindBuffer(GL.GL_ARRAY_BUFFER, 0)
        now = ids[0]
        before = ids[1]
    }

    /** Двигает все частицы текущей программой, на экран ничего не попадает. */
    fun move(homes: Homes? = null) {
        homes?.feed(HOME)
        feed(now, slot = 0, offset = 0)
        feed(now, slot = 1, offset = STRIDE / 2)
        GL.glEnable(GL.GL_RASTERIZER_DISCARD)
        GL.glBindBufferBase(GL.GL_TRANSFORM_FEEDBACK_BUFFER, 0, before)
        GL.glBeginTransformFeedback(GL.GL_POINTS)
        GL.glDrawArrays(GL.GL_POINTS, 0, count)
        GL.glEndTransformFeedback()
        GL.glBindBufferBase(GL.GL_TRANSFORM_FEEDBACK_BUFFER, 0, 0)
        GL.glDisable(GL.GL_RASTERIZER_DISCARD)
        now = before.also { before = now }
        rest()
    }

    fun drawDots() {
        feed(now, slot = 0, offset = 0)
        GL.glDrawArrays(GL.GL_POINTS, 0, count)
        rest()
    }

    /** Частицы и их отражения: два прохода, у каждой известна и скорость. */
    fun drawMirrored() {
        feed(now, slot = 0, offset = 0)
        feed(now, slot = 1, offset = STRIDE / 2)
        GL.glDrawArraysInstanced(GL.GL_POINTS, 0, count, 2)
        rest()
    }

    /** Каждая частица — черта от прежнего места к нынешнему. */
    fun drawDashes() {
        feed(now, slot = 0, offset = 0, each = 1)
        feed(before, slot = 1, offset = 0, each = 1)
        GL.glDrawArraysInstanced(GL.GL_TRIANGLE_STRIP, 0, 4, count)
        rest()
    }

    private fun feed(buffer: Int, slot: Int, offset: Int, each: Int = 0) {
        GL.glBindBuffer(GL.GL_ARRAY_BUFFER, buffer)
        GL.glEnableVertexAttribArray(slot)
        GL.glVertexAttribPointer(slot, 4, GL.GL_FLOAT, false, STRIDE, offset)
        GL.glVertexAttribDivisor(slot, each)
        GL.glBindBuffer(GL.GL_ARRAY_BUFFER, 0)
    }

    private fun rest() {
        for (slot in 0..HOME) {
            GL.glVertexAttribDivisor(slot, 0)
            GL.glDisableVertexAttribArray(slot)
        }
    }

    companion object {
        private const val STRIDE = 32
        private const val HOME = 2
        val outputs = listOf("at_now", "speed_now")
    }
}

/** Место каждой частицы в фигуре, которую они складывают. */
class Homes(count: Int) {
    private val id = IntArray(1).also { GL.glGenBuffers(1, it, 0) }[0]
    private val size = count * 16

    fun fill(places: FloatArray) {
        GL.glBindBuffer(GL.GL_ARRAY_BUFFER, id)
        GL.glBufferData(GL.GL_ARRAY_BUFFER, size, packed(places), GL.GL_DYNAMIC_DRAW)
        GL.glBindBuffer(GL.GL_ARRAY_BUFFER, 0)
    }

    fun feed(slot: Int) {
        GL.glBindBuffer(GL.GL_ARRAY_BUFFER, id)
        GL.glEnableVertexAttribArray(slot)
        GL.glVertexAttribPointer(slot, 4, GL.GL_FLOAT, false, 16, 0)
        GL.glBindBuffer(GL.GL_ARRAY_BUFFER, 0)
    }
}

/** Прямоугольники, у каждого своё описание из [parts] четвёрок чисел. */
class Stamps(private val parts: Int) {
    private val id = IntArray(1).also { GL.glGenBuffers(1, it, 0) }[0]

    fun fill(values: FloatArray) {
        GL.glBindBuffer(GL.GL_ARRAY_BUFFER, id)
        GL.glBufferData(GL.GL_ARRAY_BUFFER, values.size * 4, packed(values), GL.GL_STREAM_DRAW)
        GL.glBindBuffer(GL.GL_ARRAY_BUFFER, 0)
    }

    fun draw(count: Int) {
        GL.glBindBuffer(GL.GL_ARRAY_BUFFER, id)
        for (slot in 0 until parts) {
            GL.glEnableVertexAttribArray(slot)
            GL.glVertexAttribPointer(slot, 4, GL.GL_FLOAT, false, parts * 16, slot * 16)
            GL.glVertexAttribDivisor(slot, 1)
        }
        GL.glBindBuffer(GL.GL_ARRAY_BUFFER, 0)
        GL.glDrawArraysInstanced(GL.GL_TRIANGLE_STRIP, 0, 4, count)
        for (slot in 0 until parts) {
            GL.glVertexAttribDivisor(slot, 0)
            GL.glDisableVertexAttribArray(slot)
        }
    }
}

private fun packed(values: FloatArray): FloatBuffer =
    ByteBuffer.allocateDirect(values.size * 4).order(ByteOrder.nativeOrder()).asFloatBuffer().apply { put(values).flip() }
