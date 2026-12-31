package app.axrtube.android.tale

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import kotlin.math.exp

/** Рисует всё, кроме света: лента текста едет вверх, курсор переходит со слова на слово. Кадры идут по порядку. */
class FilmBrush(words: List<FilmWord>) {
    val picture: Bitmap = Bitmap.createBitmap(FilmLook.SIDE, FilmLook.SIDE, Bitmap.Config.ARGB_8888)
    private val canvas = Canvas(picture)
    private val texts = words.map { it.text }
    private val letters = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        typeface = Typeface.create("sans-serif", Typeface.BOLD)
        textSize = FilmLook.FONT
    }
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG)
    private val line = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = 1.9f
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
        color = GREEN
        alpha = 217
    }
    private val layout = FilmLayout(words, letters::measureText)
    private val whole = FilmLook.SIDE.toFloat()

    /** Строки у краёв растворяются. */
    private val fades = listOf(RectF(0f, 0f, whole, FilmLook.FADE) to true, RectF(0f, whole - FilmLook.FADE, whole, whole) to false)
        .map { (place, isTop) ->
            val (from, to) = if (isTop) place.top to place.bottom else place.bottom to place.top
            place to Paint().apply {
                shader = LinearGradient(
                    0f, from, 0f, to, intArrayOf(Color.BLACK, Color.BLACK, 0), floatArrayOf(0f, .15f, 1f), Shader.TileMode.CLAMP,
                )
                xfermode = PorterDuffXfermode(PorterDuff.Mode.DST_OUT)
            }
        }
    private var scroll = Float.NaN
    private var row = -1
    private val cursor = RectF()

    /** Сдвигает ленту и курсор на один кадр. */
    fun move(time: Int) {
        val place = layout.places[maxOf(layout.wordAt(time), 0)]
        val goal = place.rect.centerY() - FilmLook.EYE
        scroll = if (scroll.isNaN()) goal else scroll + (goal - scroll) * share(5f)
        follow(place)
    }

    fun draw(time: Int, part: Float) {
        picture.eraseColor(Color.TRANSPARENT)
        val now = layout.wordAt(time)
        if (now >= 0) {
            fill.color = GREEN
            val box = RectF(cursor).apply { offset(0f, -scroll); inset(-FilmLook.HALO, 6f) }
            canvas.drawRoundRect(box, 20f, 20f, fill)
        }
        layout.places.forEachIndexed { index, word ->
            if (word.rect.bottom < scroll - 20 || word.rect.top > scroll + whole + 20) return@forEachIndexed
            letters.color = if (index == now) INK else if (index < now) SAID else AHEAD
            canvas.drawText(texts[index], word.rect.left, word.rect.top - scroll + FilmLook.LINE * .73f, letters)
        }
        fades.forEach { (place, paint) -> canvas.drawRect(place, paint) }
        fill.color = TRACK
        canvas.drawRect(0f, whole - 8, whole, whole, fill)
        fill.color = GREEN
        canvas.drawRect(0f, whole - 8, whole * part, whole, fill)
        sign()
    }

    private fun share(speed: Float) = 1 - exp(-speed / FilmLook.FPS)

    /** По строке курсор скользит, а на новую строку переходит сразу: иначе он летел бы поперёк текста. */
    private fun follow(place: FilmLayout.Place) {
        val to = place.rect
        if (row != place.line) cursor.set(to) else {
            cursor.left += (to.left - cursor.left) * share(24f)
            cursor.right += (to.right - cursor.right) * share(24f)
        }
        row = place.line
    }

    /** Знак AXR в углу: экран с усиками. Лист 32 на 27, как в `axr_mark.dart`. */
    private fun sign() {
        val zoom = 2.4f
        canvas.save()
        canvas.translate(whole - 32 * zoom - 34, 30f)
        canvas.scale(zoom, zoom)
        canvas.drawPath(SIGN, line)
        canvas.drawRoundRect(1.2f, 8f, 30.8f, 25.8f, 4.6f, 4.6f, line)
        canvas.restore()
    }

    private companion object {
        val GREEN = Color.rgb(79, 255, 148)
        val INK = Color.rgb(3, 26, 13)
        val SAID = Color.argb(240, 255, 255, 255)
        val AHEAD = Color.argb(102, 255, 255, 255)
        val TRACK = Color.argb(41, 255, 255, 255)
        val SIGN = Path().apply {
            for (stroke in listOf(
                floatArrayOf(16f, 8f, 9.6f, 1.9f), floatArrayOf(16f, 8f, 22.4f, 1.9f),
                floatArrayOf(4.9f, 21.4f, 7.8f, 12.4f, 10.7f, 21.4f), floatArrayOf(6f, 18.6f, 9.6f, 18.6f),
                floatArrayOf(13.5f, 12.4f, 18.7f, 21.4f), floatArrayOf(18.7f, 12.4f, 13.5f, 21.4f),
                floatArrayOf(21.6f, 21.4f, 21.6f, 12.4f, 24.6f, 12.4f, 26.6f, 13.6f, 26.6f, 16.3f, 24.6f, 17.5f, 21.6f, 17.5f),
                floatArrayOf(24.2f, 17.5f, 27f, 21.4f),
            )) {
                moveTo(stroke[0], stroke[1])
                for (place in 2 until stroke.size step 2) lineTo(stroke[place], stroke[place + 1])
            }
        }
    }
}
