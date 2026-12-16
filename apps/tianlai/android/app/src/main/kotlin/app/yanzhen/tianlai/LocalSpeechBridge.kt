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

/** Offline speech stays local. System dictation is launched only on an explicit tap. */
internal class LocalSpeechBridge(private val activity: Activity) {
    private var reader: TextToSpeech? = null
    private var recognizer: SpeechRecognizer? = null
    private var dictation: MethodChannel.Result? = null
    private var systemResult: MethodChannel.Result? = null
    private companion object { const val SYSTEM_DICTATION = 707 }
    private var reading: MethodChannel.Result? = null

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "stop" -> { close(); result.success(null) }
            "stopReading" -> { stopReading(); result.success(null) }
            "dictationOptions" -> result.success(mapOf(
                "local" to localAvailable(),
                "system" to (speechIntent().resolveActivity(activity.packageManager) != null)
            ))
            "systemDictate" -> systemDictate(result)
            "stopDictation" -> { pauseDictation(); result.success(null) }
            "dictate" -> try {
                dictate(result)
            } catch (failure: RuntimeException) {
                dictation = null
                recognizer?.destroy(); recognizer = null
                result.error("unavailable", "无法开始听写", null)
            }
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

    private fun localAvailable(): Boolean = Build.VERSION.SDK_INT >= 31 &&
        SpeechRecognizer.isOnDeviceRecognitionAvailable(activity)

    private fun speechIntent() = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
        putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
        putExtra(RecognizerIntent.EXTRA_LANGUAGE, "zh-CN")
    }

    // Hand off just the speech request, never the user's draft or conversation.
    private fun systemDictate(result: MethodChannel.Result) {
        if (systemResult != null) {
            result.error("busy", "听写尚未结束", null)
            return
        }
        pauseDictation()
        stopReading()
        systemResult = result
        try {
            activity.startActivityForResult(speechIntent(), SYSTEM_DICTATION)
        } catch (failure: RuntimeException) {
            systemResult = null
            result.error("unavailable", "无法打开系统听写", null)
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != SYSTEM_DICTATION) return false
        val pending = systemResult ?: return true
        systemResult = null
        when (resultCode) {
            Activity.RESULT_OK -> pending.success(
                data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)
                    ?.firstOrNull { it.isNotBlank() }
            )
            Activity.RESULT_CANCELED -> pending.success(null)
            else -> pending.error("dictation", "听写未完成", null)
        }
        return true
    }

    private fun dictate(result: MethodChannel.Result) {
        if (!localAvailable()) {
            result.error("unavailable", "无法开始听写", null); return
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
                result.error("dictation", "这次没听清", null)
                device.destroy(); recognizer = null
            }
        })
        device.startListening(speechIntent())
    }

    fun pauseDictation() {
        dictation?.success(null); dictation = null
        recognizer?.destroy(); recognizer = null
    }

    fun close() {
        pauseDictation()
        systemResult?.success(null); systemResult = null
        stopReading()
    }

    private fun stopReading() {
        reading?.success(null); reading = null
        reader?.stop(); reader?.shutdown(); reader = null
    }
}
