package app.axrtube.android.effects

import java.nio.ByteBuffer
import kotlin.random.Random
import android.opengl.GLES30 as GL

/**
 * Случайные числа для клубов дыма, посчитанные заранее. В каждой точке лежат сразу четыре
 * угла клетки: видеочип берёт их одним чтением, и у соседних клеток общие углы всегда совпадают.
 * Когда числа считал сам видеочип, он округлял их по-разному, и дым разрезало прямыми линиями.
 */
object NoiseGrid {
    /** Та же ширина записана в `tools.glsl`. */
    const val SIDE = 256
    const val NAME = "noise_grid"

    /** Последнее из мест, которые обещает любой видеочип: остальные картинки занимают первые. */
    const val UNIT = 15

    val cells: ByteArray by lazy {
        val random = Random(20261225)
        val corners = ByteArray(SIDE * SIDE) { random.nextInt(256).toByte() }
        fun corner(x: Int, y: Int) = corners[(y % SIDE) * SIDE + x % SIDE]
        ByteArray(corners.size * 4) { at ->
            val x = at / 4 % SIDE
            val y = at / 4 / SIDE
            corner(x + at % 2, y + at % 4 / 2)
        }
    }

    /** Картинка с числами в текущем контексте; исчезнет вместе с ним. */
    fun upload(): Int {
        val id = IntArray(1).also { GL.glGenTextures(1, it, 0) }[0]
        GL.glActiveTexture(GL.GL_TEXTURE0 + UNIT)
        GL.glBindTexture(GL.GL_TEXTURE_2D, id)
        GL.glTexStorage2D(GL.GL_TEXTURE_2D, 1, GL.GL_RGBA8, SIDE, SIDE)
        GL.glTexParameteri(GL.GL_TEXTURE_2D, GL.GL_TEXTURE_MIN_FILTER, GL.GL_NEAREST)
        GL.glTexParameteri(GL.GL_TEXTURE_2D, GL.GL_TEXTURE_MAG_FILTER, GL.GL_NEAREST)
        val bytes = ByteBuffer.allocateDirect(cells.size).put(cells).apply { flip() }
        GL.glTexSubImage2D(GL.GL_TEXTURE_2D, 0, 0, 0, SIDE, SIDE, GL.GL_RGBA, GL.GL_UNSIGNED_BYTE, bytes)
        GL.glActiveTexture(GL.GL_TEXTURE0)
        return id
    }
}
