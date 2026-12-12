package app.yanzhen.tianlai

import android.app.Activity
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

/** Device-only dictation and stock offline reading voices. No recording leaves this bridge. */
internal class LocalSpeechBridge(private val activity: Activity) {
    private var reader: TextToSpeech? = null
    private var recognizer: SpeechRecognizer? = null
    private var dictation: MethodChannel.Result? = null
    private var reading: MethodChannel.Result? = null

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "stop" -> { close(); result.success(null) }
            "stopReading" -> { stopReading(); result.success(null) }
            "dictate" -> dictate(result)
            "read", "readToEnd" -> {
                val text = call.arguments as? String ?: ""
                close()
                reading = result
                reader = TextToSpeech(activity.applicationContext) { status -> activity.runOnUiThread {
                    if (reading !== result) return@runOnUiThread
                    val engine = reader
                    val voice = engine?.voices?.filter { !it.isNetworkConnectionRequired && it.locale.language == Locale.CHINESE.language }?.sortedBy { it.name }?.firstOrNull()
                    if (status != TextToSpeech.SUCCESS || engine == null || voice == null ||
                        engine.setVoice(voice) != TextToSpeech.SUCCESS) {
                        reading = null
                        result.error("unavailable", "本机没有可用的离线中文朗读音色", null)
                        close()
                        return@runOnUiThread
                    }
                    if (call.method == "readToEnd") {
                        engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                            override fun onStart(id: String?) {}
                            override fun onDone(id: String?) = finish(true)
                            @Deprecated("Android TTS callback")
                            override fun onError(id: String?) = finish(false)
                            private fun finish(ok: Boolean) {
                                activity.runOnUiThread {
                                    if (reading === result) {
                                        reading = null
                                        if (ok) result.success(null)
                                        else result.error("tts", "本机朗读失败", null)
                                        close()
                                    }
                                }
                            }
                        })
                    }
                    if (engine.speak(text, TextToSpeech.QUEUE_FLUSH, null, "assistant") == TextToSpeech.ERROR) {
                        reading = null
                        result.error("tts", "本机朗读未开始", null)
                        close()
                    } else if (call.method == "read") {
                        reading = null
                        result.success(null)
                    }
                } }
            }
            else -> result.notImplemented()
        }
    }

    private fun dictate(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 31 || !SpeechRecognizer.isOnDeviceRecognitionAvailable(activity)) {
            result.error("unavailable", "此设备尚无离线语音输入，请使用键盘", null); return
        }
        close()
        val device = SpeechRecognizer.createOnDeviceSpeechRecognizer(activity)
        recognizer = device
        dictation = result
        device.setRecognitionListener(object : RecognitionListener {
            override fun onReadyForSpeech(params: Bundle?) {}
            override fun onBeginningOfSpeech() {}
            override fun onRmsChanged(rmsdB: Float) {}
            override fun onBufferReceived(buffer: ByteArray?) {}
            override fun onEndOfSpeech() {}
            override fun onPartialResults(partialResults: Bundle?) {}
            override fun onEvent(eventType: Int, params: Bundle?) {}
            override fun onResults(results: Bundle?) {
                if (dictation !== result) return
                dictation = null
                result.success(results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull())
                device.destroy(); recognizer = null
            }
            override fun onError(error: Int) {
                if (dictation !== result) return
                dictation = null
                result.error("dictation", "离线语音识别未完成（$error）", null)
                device.destroy(); recognizer = null
            }
        })
        device.startListening(Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, "zh-CN")
        })
    }

    fun close() {
        dictation?.success(null); dictation = null
        recognizer?.destroy(); recognizer = null
        stopReading()
    }

    private fun stopReading() {
        reading?.success(null); reading = null
        reader?.stop(); reader?.shutdown(); reader = null
    }
}
