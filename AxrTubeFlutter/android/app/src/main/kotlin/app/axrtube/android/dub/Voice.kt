package app.axrtube.android.dub

import com.k2fsa.sherpa.onnx.GenerationConfig
import com.k2fsa.sherpa.onnx.OfflineTts
import com.k2fsa.sherpa.onnx.OfflineTtsConfig
import com.k2fsa.sherpa.onnx.OfflineTtsModelConfig
import com.k2fsa.sherpa.onnx.OfflineTtsSupertonicModelConfig
import kotlin.math.abs

/** Голос Supertonic 3 через sherpa-onnx, знает 31 язык: весь на телефоне, сеть не нужна. */
class Voice(folder: String, private val usual: Int) : AutoCloseable {
    private val engine = OfflineTts(
        null,
        OfflineTtsConfig().apply {
            model = OfflineTtsModelConfig().apply {
                supertonic = OfflineTtsSupertonicModelConfig().apply {
                    durationPredictor = "$folder/duration_predictor.int8.onnx"
                    textEncoder = "$folder/text_encoder.int8.onnx"
                    vectorEstimator = "$folder/vector_estimator.int8.onnx"
                    vocoder = "$folder/vocoder.int8.onnx"
                    ttsJson = "$folder/tts.json"
                    unicodeIndexer = "$folder/unicode_indexer.bin"
                    voiceStyle = "$folder/voice.bin"
                }
                // Замер на Pixel 8: больше двух потоков быстрее не делают, только греют.
                numThreads = 2
                provider = "cpu"
            }
            maxNumSentences = 1
        },
    )
    val rate = engine.sampleRate()

    /** Чем больше [steps], тем чище голос и дольше работа. Голосов в модели десять, [speaker] — который из них. */
    fun say(text: String, steps: Int, speed: Float, language: String = "ru", speaker: Int = usual): ShortArray {
        val settings = GenerationConfig().apply {
            sid = speaker
            this.speed = speed
            numSteps = steps
            extra = mapOf("lang" to language)
        }
        return trim(engine.generateWithConfig(text, settings).samples, rate)
    }

    override fun close() = engine.release()

    companion object {
        /** Тишина по краям мешает уложиться в реплику; громкость у всех фраз одна. */
        fun trim(sound: FloatArray, rate: Int): ShortArray {
            val first = sound.indexOfFirst { abs(it) > SILENCE }
            if (first < 0) return ShortArray(0)
            val from = maxOf(0, first - rate / 50)
            val to = minOf(sound.size, sound.indexOfLast { abs(it) > SILENCE } + rate / 20)
            val speech = Loudness.level(sound.copyOfRange(from, to), rate)
            return ShortArray(speech.size) { (speech[it].coerceIn(-1f, 1f) * Short.MAX_VALUE).toInt().toShort() }
        }

        private const val SILENCE = .01f
    }
}
