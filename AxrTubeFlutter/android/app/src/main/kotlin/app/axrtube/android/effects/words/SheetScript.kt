package app.axrtube.android.effects.words

import app.axrtube.android.effects.EffectFrame
import app.axrtube.android.effects.code.CodePage
import app.axrtube.android.effects.code.CodeShelf
import app.axrtube.android.effects.code.CodeTape
import kotlin.math.max
import kotlin.math.min

/** Что бежит по полотну: стенограмма ролика или код приложения. Живёт в потоке видеочипа. */
interface SheetScript {
    /** Место чтения; [word] пусто, пока ничего не сказано. */
    class Place(val line: Int, val word: Int?, val count: Int)

    /** Текст ещё готовится. */
    val isLoading: Boolean get() = false

    fun follow(frame: EffectFrame): Place?

    /** Готовит набор куска вокруг строки; сам набор вызовут в стороне от кадров. */
    fun typesetter(line: Int, width: Float, density: Float, style: SheetStyle, tallest: Int): () -> SheetPage?

    /** Куда перемотать ролик по касанию этой строки. */
    fun startOf(line: Int): Double?
}

/** Стенограмма: место чтения следует за голосом. */
class SpeechScript(private val speech: () -> Speech) : SheetScript {
    private val letters = SystemLetters(600)

    override fun follow(frame: EffectFrame): SheetScript.Place? {
        val phrases = speech().phrases
        if (phrases.isEmpty()) return null
        val line = speech().lineAt(frame.moment)
        return SheetScript.Place(line ?: 0, line?.let { phrases[it].wordAt(frame.moment) }, phrases.size)
    }

    override fun typesetter(line: Int, width: Float, density: Float, style: SheetStyle, tallest: Int): () -> SheetPage? {
        val speech = speech()
        return { SheetPage.around(line, speech, width, density, style, letters, tallest) }
    }

    override fun startOf(line: Int) = speech().phrases.getOrNull(line)?.start
}

/** Собственный код приложения: курсор читает его сам, пока играет ролик. Перематывать по нему нечего. */
class CodeScript(shelf: CodeShelf) : SheetScript {
    private val letters = SystemLetters(500, isEven = true)
    private val opening = Aside<CodeTape>().also { it.start { shelf.tape } }
    private var tape: CodeTape? = null

    override val isLoading get() = tape == null

    override fun follow(frame: EffectFrame): SheetScript.Place? {
        opening.take { tape = it }
        val tape = tape ?: return null
        if (frame.isPlaying) tape.advance(frame.state.step)
        return tape.place.let { SheetScript.Place(it.line, it.word, it.count) }
    }

    override fun typesetter(line: Int, width: Float, density: Float, style: SheetStyle, tallest: Int): () -> SheetPage? {
        val tape = tape ?: return { null }
        val lines = max(0, line - style.before)..min(tape.place.count - 1, line + style.after)
        val code = tape.slice(lines)
        return { CodePage.of(code, lines, width, density, style, letters, tallest) }
    }

    override fun startOf(line: Int): Double? = null
}
