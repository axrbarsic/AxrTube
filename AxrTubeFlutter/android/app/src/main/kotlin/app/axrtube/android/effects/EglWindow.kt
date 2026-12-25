package app.axrtube.android.effects

import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLExt
import android.opengl.EGLSurface
import android.opengl.GLES30
import android.view.Surface

/** Связь видеочипа с поверхностью Flutter. Все вызовы из одного потока. */
class EglWindow {
    private val display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
    private val config: EGLConfig
    private val context: EGLContext

    /** Крошечный холст в памяти: с ним программы готовятся ещё до появления окна. */
    private val spare: EGLSurface
    private var window: EGLSurface? = null

    init {
        val version = IntArray(2)
        if (!EGL14.eglInitialize(display, version, 0, version, 1)) throw GraphicsRefused("EGL не запустился")
        val wish = intArrayOf(
            EGL14.EGL_RED_SIZE, 8, EGL14.EGL_GREEN_SIZE, 8, EGL14.EGL_BLUE_SIZE, 8, EGL14.EGL_ALPHA_SIZE, 8,
            EGL14.EGL_RENDERABLE_TYPE, EGLExt.EGL_OPENGL_ES3_BIT_KHR,
            EGL14.EGL_SURFACE_TYPE, EGL14.EGL_WINDOW_BIT or EGL14.EGL_PBUFFER_BIT, EGL14.EGL_NONE,
        )
        val found = arrayOfNulls<EGLConfig>(1)
        EGL14.eglChooseConfig(display, wish, 0, found, 0, 1, IntArray(1), 0)
        config = found[0] ?: throw GraphicsRefused("нет OpenGL ES 3")
        val three = intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 3, EGL14.EGL_NONE)
        context = EGL14.eglCreateContext(display, config, EGL14.EGL_NO_CONTEXT, three, 0)
        val tiny = intArrayOf(EGL14.EGL_WIDTH, 1, EGL14.EGL_HEIGHT, 1, EGL14.EGL_NONE)
        spare = EGL14.eglCreatePbufferSurface(display, config, tiny, 0)
        if (context == EGL14.EGL_NO_CONTEXT || !stand(spare)) throw GraphicsRefused("контекст: ${EGL14.eglGetError()}")
        val abilities = GLES30.glGetString(GLES30.GL_EXTENSIONS).orEmpty()
        if ("GL_EXT_color_buffer_float" !in abilities) throw GraphicsRefused("видеочип не рисует дробные числа")
    }

    val isOpen get() = window != null

    fun open(surface: Surface) {
        close()
        val made = EGL14.eglCreateWindowSurface(display, config, surface, intArrayOf(EGL14.EGL_NONE), 0)
        if (made == null || made == EGL14.EGL_NO_SURFACE) throw GraphicsRefused("окно: ${EGL14.eglGetError()}")
        window = made
        if (!stand(made)) throw GraphicsRefused("окно не принято: ${EGL14.eglGetError()}")
    }

    fun close() {
        val old = window ?: return
        window = null
        stand(spare)
        EGL14.eglDestroySurface(display, old)
    }

    /** Отдаёт готовый кадр. `false`: поверхности уже нет. */
    fun show() = window?.let { EGL14.eglSwapBuffers(display, it) } ?: false

    fun release() {
        close()
        EGL14.eglMakeCurrent(display, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
        EGL14.eglDestroySurface(display, spare)
        // Вместе с контекстом видеочип освобождает программы, картинки и частицы.
        EGL14.eglDestroyContext(display, context)
        EGL14.eglReleaseThread()
    }

    private fun stand(surface: EGLSurface) = EGL14.eglMakeCurrent(display, surface, surface, context)
}
