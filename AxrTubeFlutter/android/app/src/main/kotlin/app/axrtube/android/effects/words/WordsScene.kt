package app.axrtube.android.effects.words

import app.axrtube.android.effects.EffectScene

/** Общее для живых стенограмм: слова, палец и перемотка касанием. */
abstract class WordsScene(private val jump: (seconds: Double) -> Unit) : EffectScene {
    protected var speech = Speech.empty
        private set

    override fun tell(news: Map<String, Any?>) {
        (news["phrases"] as? List<*>)?.let {
            speech = Speech.read(it)
            renewed()
        }
        (news["corner"] as? DoubleArray)?.let { corner(it[0].toFloat(), it[1].toFloat()) }
        (news["touch"] as? DoubleArray)?.let { touch(it[0].toFloat(), it[1].toFloat()) }
        if (news["release"] == true) release()
        (news["tap"] as? DoubleArray)?.let { place -> momentAt(place[0].toFloat(), place[1].toFloat())?.let(jump) }
    }

    /** Пришла другая стенограмма. */
    protected abstract fun renewed()

    /** Место кнопок в правом верхнем углу. */
    protected open fun corner(width: Float, height: Float) = Unit
    protected abstract fun touch(x: Float, y: Float)
    protected abstract fun release()

    /** Куда перемотать по касанию этого места, в секундах. */
    protected abstract fun momentAt(x: Float, y: Float): Double?
}
