package app.axrtube.android.tale

import android.graphics.Bitmap
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLExt
import android.opengl.GLES20 as GL
import android.opengl.GLUtils
import android.view.Surface
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** Окно кодировщика: кладёт на свет картинку с текстом и подписывает кадр его временем. Все вызовы из одного потока. */
class FilmCanvas(surface: Surface) : AutoCloseable {
    private val display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
    private val config: EGLConfig
    private val program: Int
    private var isFilled = false

    init {
        val version = IntArray(2)
        check(EGL14.eglInitialize(display, version, 0, version, 1)) { "EGL не запустился" }
        val found = arrayOfNulls<EGLConfig>(1)
        val wish = intArrayOf(
            EGL14.EGL_RED_SIZE, 8, EGL14.EGL_GREEN_SIZE, 8, EGL14.EGL_BLUE_SIZE, 8, EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
            RECORDABLE, 1, EGL14.EGL_NONE,
        )
        EGL14.eglChooseConfig(display, wish, 0, found, 0, 1, IntArray(1), 0)
        config = checkNotNull(found[0]) { "видеочип не пишет видео" }
    }

    private val context = EGL14.eglCreateContext(
        display, config, EGL14.EGL_NO_CONTEXT, intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE), 0,
    )
    private val window = EGL14.eglCreateWindowSurface(display, config, surface, intArrayOf(EGL14.EGL_NONE), 0)

    init {
        check(EGL14.eglMakeCurrent(display, window, window, context)) { "окно видео не открылось" }
        program = GL.glCreateProgram()
        for ((type, text) in listOf(GL.GL_VERTEX_SHADER to PLACE, GL.GL_FRAGMENT_SHADER to LIGHT)) {
            val shader = GL.glCreateShader(type)
            GL.glShaderSource(shader, text)
            GL.glCompileShader(shader)
            GL.glAttachShader(program, shader)
        }
        GL.glLinkProgram(program)
        val answer = IntArray(1)
        GL.glGetProgramiv(program, GL.GL_LINK_STATUS, answer, 0)
        check(answer[0] != 0) { "программа видео: ${GL.glGetProgramInfoLog(program)}" }
        GL.glUseProgram(program)
        val corners = ByteBuffer.allocateDirect(32).order(ByteOrder.nativeOrder()).asFloatBuffer()
        corners.put(floatArrayOf(-1f, -1f, 1f, -1f, -1f, 1f, 1f, 1f)).position(0)
        val spot = GL.glGetAttribLocation(program, "spot")
        GL.glEnableVertexAttribArray(spot)
        GL.glVertexAttribPointer(spot, 2, GL.GL_FLOAT, false, 0, corners)
        val name = IntArray(1)
        GL.glGenTextures(1, name, 0)
        GL.glBindTexture(GL.GL_TEXTURE_2D, name[0])
        for (what in listOf(GL.GL_TEXTURE_MIN_FILTER, GL.GL_TEXTURE_MAG_FILTER)) GL.glTexParameteri(GL.GL_TEXTURE_2D, what, GL.GL_LINEAR)
        for (what in listOf(GL.GL_TEXTURE_WRAP_S, GL.GL_TEXTURE_WRAP_T)) GL.glTexParameteri(GL.GL_TEXTURE_2D, what, GL.GL_CLAMP_TO_EDGE)
        GL.glViewport(0, 0, FilmLook.SIDE, FilmLook.SIDE)
    }

    /** [light] — насколько ярок свет за текстом, [time] — наносекунды. */
    fun show(picture: Bitmap, light: Float, time: Long) {
        if (isFilled) GLUtils.texSubImage2D(GL.GL_TEXTURE_2D, 0, 0, 0, picture) else GLUtils.texImage2D(GL.GL_TEXTURE_2D, 0, picture, 0)
        isFilled = true
        GL.glUniform1f(GL.glGetUniformLocation(program, "light"), light)
        GL.glDrawArrays(GL.GL_TRIANGLE_STRIP, 0, 4)
        EGLExt.eglPresentationTimeANDROID(display, window, time)
        check(EGL14.eglSwapBuffers(display, window)) { "кадр не ушёл: ${EGL14.eglGetError()}" }
    }

    override fun close() {
        EGL14.eglMakeCurrent(display, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
        EGL14.eglDestroySurface(display, window)
        EGL14.eglDestroyContext(display, context)
        EGL14.eglReleaseThread()
    }

    private companion object {
        /** `EGL_RECORDABLE_ANDROID`: в SDK 24 имени ещё нет. */
        const val RECORDABLE = 0x3142
        const val PLACE = "attribute vec2 spot; varying vec2 at; void main() { at = vec2(spot.x, -spot.y) * .5 + .5; gl_Position = vec4(spot, 0., 1.); }"
        val LIGHT = """
            precision highp float;
            varying vec2 at;
            uniform sampler2D text;
            uniform float light;
            void main() {
                vec3 night = vec3(.02, .05, .04);
                float far = distance(at, vec2(.5, ${FilmLook.EYE / FilmLook.SIDE})) / .62;
                float edge = min(at.y, 1. - at.y) * ${FilmLook.SIDE / FilmLook.FADE};
                float glow = clamp(1. - far, 0., 1.) * light * clamp((edge - .15) / .85, 0., 1.);
                vec4 word = texture2D(text, at);
                gl_FragColor = vec4(mix(night, vec3(.10, .62, .36), glow) * (1. - word.a) + word.rgb, 1.);
            }
        """.trimIndent()
    }
}
