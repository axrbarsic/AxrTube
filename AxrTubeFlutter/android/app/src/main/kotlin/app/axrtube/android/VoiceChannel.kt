package app.axrtube.android

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.plugin.common.EventChannel

/** Голосовой поиск: слушает, пока экран подписан, и отдаёт текст по мере распознавания. Речь русская. */
class VoiceChannel(private val activity: Activity) : EventChannel.StreamHandler {
    private var sink: EventChannel.EventSink? = null
    private var recognizer: SpeechRecognizer? = null

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
        if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) start()
        else activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), REQUEST)
    }

    override fun onCancel(arguments: Any?) {
        sink = null
        stop()
    }

    /** `true`, если ответ был для нас. */
    fun answered(request: Int, answers: IntArray): Boolean {
        if (request != REQUEST) return false
        // Пока спрашивали, экран могли закрыть.
        if (sink != null) {
            if (answers.firstOrNull() == PackageManager.PERMISSION_GRANTED) start() else say("state" to "denied")
        }
        return true
    }

    private fun start() {
        if (!SpeechRecognizer.isRecognitionAvailable(activity)) return say("state" to "failed")
        stop()
        val request = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_WEB_SEARCH)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE, "ru-RU")
            .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
        // Если телефон умеет распознавать сам, речь его не покидает.
        val isLocal = Build.VERSION.SDK_INT >= 31 && SpeechRecognizer.isOnDeviceRecognitionAvailable(activity)
        if (isLocal) request.putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
        recognizer = SpeechRecognizer.createSpeechRecognizer(activity).also {
            it.setRecognitionListener(Listener(it))
            it.startListening(request)
        }
        say("state" to "listening")
    }

    private fun stop() {
        recognizer?.destroy()
        recognizer = null
    }

    private fun say(vararg news: Pair<String, String>) {
        sink?.success(mapOf(*news))
    }

    private inner class Listener(private val owner: SpeechRecognizer) : RecognitionListener {
        private fun hear(results: Bundle?, vararg more: Pair<String, String>) {
            // Прежний распознаватель может договорить уже после остановки.
            if (recognizer !== owner) return
            val text = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()
            say(*listOfNotNull(text?.let { "text" to it }).toTypedArray(), *more)
        }

        override fun onPartialResults(partialResults: Bundle?) = hear(partialResults)
        override fun onResults(results: Bundle?) = hear(results, "state" to "finished")

        /** Молчание — не поломка: можно нажать на микрофон ещё раз. */
        override fun onError(error: Int) {
            val isSilence = error == SpeechRecognizer.ERROR_NO_MATCH || error == SpeechRecognizer.ERROR_SPEECH_TIMEOUT
            hear(null, "state" to if (isSilence) "finished" else "failed")
        }

        override fun onReadyForSpeech(params: Bundle?) = Unit
        override fun onBeginningOfSpeech() = Unit
        override fun onRmsChanged(rmsdB: Float) = Unit
        override fun onBufferReceived(buffer: ByteArray?) = Unit
        override fun onEndOfSpeech() = Unit
        override fun onEvent(eventType: Int, params: Bundle?) = Unit
    }

    private companion object {
        const val REQUEST = 4108
    }
}
