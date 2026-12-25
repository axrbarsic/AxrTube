package app.axrtube.android.effects

import android.opengl.GLES30 as GL

/** Видеочип отказался: вместо эффекта покажут запасной вид. */
class GraphicsRefused(message: String) : Exception(message)

/** Программа видеочипа. Числа задаются по именам, неиспользуемые имена пропускаются. */
class Program(files: ShaderFiles, vertex: String, fragment: String, outputs: List<String> = emptyList()) {
    private class Place(val at: Int, val type: Int)

    private val id = GL.glCreateProgram()
    private val places = HashMap<String, Place>()
    private var noise = 0

    init {
        val shaders = listOf(compile(files, vertex, GL.GL_VERTEX_SHADER), compile(files, fragment, GL.GL_FRAGMENT_SHADER))
        shaders.forEach { GL.glAttachShader(id, it) }
        if (outputs.isNotEmpty()) GL.glTransformFeedbackVaryings(id, outputs.toTypedArray(), GL.GL_INTERLEAVED_ATTRIBS)
        GL.glLinkProgram(id)
        shaders.forEach { GL.glDeleteShader(it) }
        val answer = IntArray(1)
        GL.glGetProgramiv(id, GL.GL_LINK_STATUS, answer, 0)
        if (answer[0] == 0) throw GraphicsRefused("$vertex + $fragment: ${GL.glGetProgramInfoLog(id)}")
        findPlaces()
        if (NoiseGrid.NAME in places) noise = NoiseGrid.upload()
    }

    private fun compile(files: ShaderFiles, name: String, type: Int): Int {
        val shader = GL.glCreateShader(type)
        GL.glShaderSource(shader, files.source(name))
        GL.glCompileShader(shader)
        val answer = IntArray(1)
        GL.glGetShaderiv(shader, GL.GL_COMPILE_STATUS, answer, 0)
        if (answer[0] == 0) throw GraphicsRefused("$name: ${GL.glGetShaderInfoLog(shader)}")
        return shader
    }

    private fun findPlaces() {
        val count = IntArray(1)
        val size = IntArray(1)
        val type = IntArray(1)
        GL.glGetProgramiv(id, GL.GL_ACTIVE_UNIFORMS, count, 0)
        for (index in 0 until count[0]) {
            val name = GL.glGetActiveUniform(id, index, size, 0, type, 0)
            places[name.removeSuffix("[0]")] = Place(GL.glGetUniformLocation(id, name), type[0])
        }
    }

    /** Делает программу текущей и раздаёт ей картинки по порядку. */
    fun use(vararg textures: Pair<String, Target>) {
        GL.glUseProgram(id)
        if (noise != 0) {
            GL.glActiveTexture(GL.GL_TEXTURE0 + NoiseGrid.UNIT)
            GL.glBindTexture(GL.GL_TEXTURE_2D, noise)
            this[NoiseGrid.NAME] = NoiseGrid.UNIT
        }
        textures.forEachIndexed { unit, (name, texture) ->
            GL.glActiveTexture(GL.GL_TEXTURE0 + unit)
            GL.glBindTexture(GL.GL_TEXTURE_2D, texture.id)
            places[name]?.let { GL.glUniform1i(it.at, unit) }
        }
    }

    operator fun set(name: String, value: Int) {
        places[name]?.let { GL.glUniform1i(it.at, value) }
    }

    operator fun set(name: String, value: Float) {
        places[name]?.let { GL.glUniform1f(it.at, value) }
    }

    operator fun set(name: String, values: FloatArray) {
        val place = places[name] ?: return
        when (place.type) {
            GL.GL_FLOAT -> GL.glUniform1fv(place.at, values.size, values, 0)
            GL.GL_FLOAT_VEC2 -> GL.glUniform2fv(place.at, values.size / 2, values, 0)
            GL.GL_FLOAT_VEC3 -> GL.glUniform3fv(place.at, values.size / 3, values, 0)
            GL.GL_FLOAT_VEC4 -> GL.glUniform4fv(place.at, values.size / 4, values, 0)
        }
    }

    fun set(values: Map<String, Any>) = values.forEach { (name, value) ->
        when (value) {
            is Int -> this[name] = value
            is Float -> this[name] = value
            is FloatArray -> this[name] = value
        }
    }
}
