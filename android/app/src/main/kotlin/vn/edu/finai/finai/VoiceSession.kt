package vn.edu.finai.finai

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import android.speech.*
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

class VoiceSession(private val activity: Activity) {
    private var recognizer: SpeechRecognizer? = null
    private var speaker: TextToSpeech? = null
    private var pending: MethodChannel.Result? = null
    private var channel: MethodChannel? = null
    private var generation = 0

    fun bind(bus: MethodChannel) {
        channel = bus
        bus.setMethodCallHandler { call, result ->
            stop()
            pending = result
            try {
                when (call.method) {
                    "listen" -> {
                        if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED)
                            listen()
                        else activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 4319)
                    }
                    "speak" -> speak(call.arguments as String)
                    else -> stop()
                }
            } catch (_: Exception) { finish(error = "unavailable") }
        }
    }

    fun permission(code: Int, grants: IntArray) {
        if (code != 4319 || pending == null) return
        if (grants.firstOrNull() != PackageManager.PERMISSION_GRANTED) finish(error = "denied")
        else listen()
    }

    fun stop() = finish()

    private fun finish(text: String? = null, error: String? = null, detail: String? = null) {
        generation++
        val result = pending
        pending = null
        recognizer?.cancel()
        recognizer?.destroy()
        recognizer = null
        speaker?.stop()
        speaker?.shutdown()
        speaker = null
        if (error == null) result?.success(text) else result?.error(error, detail, null)
    }

    private fun listen() {
        if (!SpeechRecognizer.isRecognitionAvailable(activity)) return finish(error = "speech")
        val token = generation
        try {
            val mic = SpeechRecognizer.createSpeechRecognizer(activity)
            recognizer = mic
            mic.setRecognitionListener(object : RecognitionListener {
                fun first(data: Bundle?) = data?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull().orEmpty()
                override fun onPartialResults(data: Bundle?) {
                    if (token == generation) channel?.invokeMethod("partial", first(data))
                }
                override fun onResults(data: Bundle?) {
                    if (token == generation) finish(first(data))
                }
                override fun onError(code: Int) {
                    if (token != generation) return
                    when (code) {
                        SpeechRecognizer.ERROR_SPEECH_TIMEOUT, SpeechRecognizer.ERROR_NO_MATCH -> finish("")
                        SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> finish(error = "denied")
                        SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> finish(error = "network")
                        // Lỗi tạm khi mở lại micro liên tục: máy bận, client, quá nhiều lượt, mất kết nối.
                        SpeechRecognizer.ERROR_RECOGNIZER_BUSY, SpeechRecognizer.ERROR_CLIENT, 10, 11 ->
                            finish(error = "retry", detail = code.toString())
                        12, 13 -> finish(error = "language", detail = code.toString())
                        else -> finish(error = "speech", detail = code.toString())
                    }
                }
                override fun onReadyForSpeech(params: Bundle?) {}
                override fun onBeginningOfSpeech() {}
                override fun onRmsChanged(value: Float) {}
                override fun onBufferReceived(buffer: ByteArray?) {}
                override fun onEndOfSpeech() {}
                override fun onEvent(type: Int, data: Bundle?) {}
            })
            mic.startListening(Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                .putExtra(RecognizerIntent.EXTRA_LANGUAGE, "vi-VN")
                .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true))
        } catch (_: Exception) { finish(error = "speech") }
    }

    private fun speak(text: String) {
        val token = generation
        speaker = TextToSpeech(activity) { status ->
            activity.window.decorView.post {
                if (token != generation) return@post
                val engine = speaker ?: return@post
                if (status != TextToSpeech.SUCCESS || engine.setLanguage(Locale("vi", "VN")) < 0)
                    return@post finish(error = "tts")
                engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                    override fun onStart(id: String?) {}
                    override fun onDone(id: String?) = complete(null)
                    override fun onError(id: String?) = complete("tts")
                    fun complete(error: String?) {
                        activity.runOnUiThread { if (token == generation) finish(error = error) }
                    }
                })
                if (engine.speak(text, TextToSpeech.QUEUE_FLUSH, null, token.toString()) == TextToSpeech.ERROR)
                    finish(error = "tts")
            }
        }
    }
}
