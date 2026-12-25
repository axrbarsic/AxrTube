package app.axrtube.android.effects

import android.opengl.GLES30 as GL

/** Частицы в памяти видеочипа: место со светом и скорость. Прежние места остаются до следующего кадра. */
class Motes(private val count: Int) {
    private var now = 0
    private var before = 0

    init {
        val ids = IntArray(2).also { GL.glGenBuffers(2, it, 0) }
        for (id in ids) {
            GL.glBindBuffer(GL.GL_ARRAY_BUFFER, id)
            GL.glBufferData(GL.GL_ARRAY_BUFFER, count * STRIDE, null, GL.GL_DYNAMIC_COPY)
        }
        GL.glBindBuffer(GL.GL_ARRAY_BUFFER, 0)
        now = ids[0]
        before = ids[1]
    }

    /** Двигает все частицы текущей программой, на экран ничего не попадает. */
    fun move() {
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
        for (slot in 0..1) {
            GL.glVertexAttribDivisor(slot, 0)
            GL.glDisableVertexAttribArray(slot)
        }
    }

    companion object {
        private const val STRIDE = 32
        val outputs = listOf("at_now", "speed_now")
    }
}
