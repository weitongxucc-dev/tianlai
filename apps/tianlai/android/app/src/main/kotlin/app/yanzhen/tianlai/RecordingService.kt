package app.yanzhen.tianlai

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.AudioRecordingConfiguration
import android.media.MediaRecorder
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.StatFs
import android.util.AtomicFile
import android.util.Log
import org.json.JSONObject
import java.io.File
import java.util.concurrent.Executors
import kotlin.math.abs

class RecordingService : Service() {
    companion object {
        private const val TAG = "TianlaiRecording"
        @Volatile private var instance: RecordingService? = null
        @Volatile private var current: Map<String, Any?> = mapOf("state" to "idle")
        fun snapshot(): Map<String, Any?> = current
        fun command(action: String) {
            instance?.let { service ->
                service.requestStop(action)
                if (current["state"] == "paused" && action in listOf("stop", "interrupt")) {
                    service.finishPaused(if (action == "stop") "ready" else "interrupted",
                        if (action == "stop") null else service.interruption)
                }
                if (current["state"] == "stopping" && action in listOf("stop", "interrupt")) {
                    service.retryInputRelease()
                }
            }
        }
    }

    private val worker = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    @Volatile private var requested = ""
    @Volatile private var destroyed = false
    @Volatile private var activeRecorder: AudioRecord? = null
    @Volatile private var pendingInputRelease: AudioRecord? = null
    private lateinit var audioManager: AudioManager
    private lateinit var sessionDirectory: File
    private var sessionId = ""
    private var completedBytes = 0L
    private var nextOrdinal = 0
    private var focusRequest: AudioFocusRequest? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var interruption = "录音被系统或其他应用中断，已保留落盘原音。"
    private var callbackRegistered = false
    private var observedInputIds = emptySet<Int>()

    private val noisy = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) { interrupt("音频设备已断开，录音已中断。") }
    }

    private val devices = object : AudioDeviceCallback() {
        override fun onAudioDevicesRemoved(removedDevices: Array<out AudioDeviceInfo>) {
            if (removedDevices.any { it.isSource && observedInputIds.contains(it.id) }) {
                interrupt("录音输入设备已断开，已保留原音。")
            }
        }
    }

    private val recordingCallback = object : AudioManager.AudioRecordingCallback() {
        override fun onRecordingConfigChanged(configs: MutableList<AudioRecordingConfiguration>) {
            if (Build.VERSION.SDK_INT >= 29 && current["state"] == "recording" &&
                configs.any { it.clientAudioSessionId == inputSession && it.isClientSilenced }) {
                interrupt("麦克风被系统静音或其他应用占用，录音已中断。")
            }
        }
    }
    @Volatile private var inputSession = -1

    override fun onCreate() {
        super.onCreate()
        instance = this
        audioManager = getSystemService(AudioManager::class.java)
        val notifications = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= 26) notifications.createNotificationChannel(
            NotificationChannel("original_recording", "原音录制", NotificationManager.IMPORTANCE_LOW))
        registerReceiver(noisy, IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY))
        audioManager.registerAudioDeviceCallback(devices, mainHandler)
        audioManager.registerAudioRecordingCallback(recordingCallback, mainHandler)
        callbackRegistered = true
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == "notification-stop") {
            requestStop("stop")
            if (current["state"] == "paused") finishPaused("ready", null)
            return START_NOT_STICKY
        }
        val id = intent?.getStringExtra("id") ?: return START_NOT_STICKY
        if (intent.action == "resume") {
            if (sessionId == id && current["state"] == "paused") {
                requested = ""
                if (publish("starting", null)) worker.execute { capture() }
                else {
                    stopForeground(STOP_FOREGROUND_REMOVE)
                    stopSelf()
                }
            }
            return START_NOT_STICKY
        }
        if (current["state"] in listOf("starting", "recording", "paused", "stopping")) return START_NOT_STICKY
        sessionId = id
        sessionDirectory = File(intent.getStringExtra("directory")!!)
        completedBytes = 0
        nextOrdinal = 0
        requested = ""
        try {
            check(sessionDirectory.parentFile?.canonicalFile == File(filesDir, "recordings").canonicalFile &&
                sessionDirectory.name == id) { "录音目录无效" }
            check(sessionDirectory.mkdirs() || sessionDirectory.isDirectory) { "录音目录无法创建" }
            check(sessionDirectory.listFiles()?.none { it.name.endsWith(".wav") } != false) { "不能覆盖已有原音" }
            val notification = notification("正在准备录音")
            if (Build.VERSION.SDK_INT >= 29) startForeground(602, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
            else startForeground(602, notification)
            check(publish("starting", null)) { "录音检查点无法写入" }
            worker.execute { capture() }
        } catch (failure: Exception) {
            publish("failed", failure.message ?: "录音无法启动")
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
        }
        return START_NOT_STICKY
    }

    private fun notification(text: String): Notification {
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val stop = PendingIntent.getService(this, 602,
            Intent(this, RecordingService::class.java).setAction("notification-stop"),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, "original_recording") else Notification.Builder(this)
        return builder.setContentTitle("天籁之声 · 原音录制").setContentText(text)
            .setSmallIcon(android.R.drawable.ic_btn_speak_now).setContentIntent(open)
            .setOngoing(true).addAction(android.R.drawable.ic_media_pause, "结束并保留原音", stop).build()
    }

    private fun interrupt(message: String) {
        interruption = message
        requestStop("interrupt")
        if (current["state"] == "paused") finishPaused("interrupted", message)
    }

    /**
     * AudioRecord.read() may block while the input route is unavailable. Set the
     * requested terminal state and stop the active recorder so the worker can
     * reach its existing WAV finalization and checkpoint path.
     */
    private fun requestStop(action: String) {
        Log.i(TAG, "request_stop action=$action state=${current["state"]} id=${current["id"]}")
        requested = action
        if (action in listOf("pause", "stop", "interrupt")) wakeCapture()
    }

    private fun wakeCapture() {
        try {
            activeRecorder?.stop()
        } catch (_: IllegalStateException) {
            // The capture worker may already have released the recorder.
        }
    }

    private fun focus(): Boolean {
        val listener = AudioManager.OnAudioFocusChangeListener { change ->
            if (change < 0) interrupt("音频焦点被来电或其他应用占用，录音已中断。")
        }
        return if (Build.VERSION.SDK_INT >= 26) {
            focusRequest = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE)
                .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
                .setOnAudioFocusChangeListener(listener, mainHandler).build()
            audioManager.requestAudioFocus(focusRequest!!) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        } else {
            audioManager.requestAudioFocus(listener, AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        }
    }

    private fun capture() {
        var recorder: AudioRecord? = null
        var segment: WavSegment? = null
        var finalState = "interrupted"
        var message: String? = interruption
        try {
            Log.i(TAG, "capture_begin id=$sessionId directory=${sessionDirectory.path}")
            check(focus()) { "无法取得录音音频焦点" }
            check(StatFs(sessionDirectory.path).availableBytes > 8L * 1024 * 1024) { "存储空间不足，请释放空间后再录音" }
            val minimum = AudioRecord.getMinBufferSize(16000, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
            check(minimum > 0) { "设备不支持当前录音采样格式" }
            recorder = AudioRecord(MediaRecorder.AudioSource.MIC, 16000, AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT, maxOf(minimum * 2, 6400))
            check(recorder.state == AudioRecord.STATE_INITIALIZED) { "麦克风无法初始化" }
            activeRecorder = recorder
            inputSession = recorder.audioSessionId
            observedInputIds = audioManager.getDevices(AudioManager.GET_DEVICES_INPUTS).map { it.id }.toSet()
            recorder.startRecording()
            check(recorder.recordingState == AudioRecord.RECORDSTATE_RECORDING) { "麦克风无法开始录音" }
            Log.i(TAG, "capture_started id=$sessionId session=$inputSession inputs=$observedInputIds buffer=${maxOf(minimum * 2, 6400)}")
            wakeLock = getSystemService(PowerManager::class.java)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "tianlai:recording").apply { acquire() }
            segment = WavSegment(sessionDirectory, nextOrdinal++)
            check(publish("recording", null)) { "录音检查点无法写入，已保留原音" }
            mainHandler.post { getSystemService(NotificationManager::class.java)
                .notify(602, notification("正在录音 · 可锁屏，点击返回查看")) }
            val buffer = ByteArray(3200)
            var checkpointBytes = 0L
            while (!destroyed && requested.isEmpty()) {
                val activeSegment = checkNotNull(segment)
                val count = recorder.read(buffer, 0, buffer.size, AudioRecord.READ_NON_BLOCKING)
                if (count == 0) {
                    Thread.sleep(20)
                    continue
                }
                if (count < 0 || count % 2 != 0) {
                    Log.w(TAG, "capture_read_error id=$sessionId count=$count requested=$requested destroyed=$destroyed")
                    error("麦克风读取失败（$count），已保留原音")
                }
                activeSegment.write(buffer, count)
                var peak = 0
                for (offset in 0 until count step 2) {
                    val sample = ((buffer[offset].toInt() and 255) or (buffer[offset + 1].toInt() shl 8)).toShort().toInt()
                    peak = maxOf(peak, abs(sample))
                }
                current = mapOf("id" to sessionId, "state" to "recording",
                    "durationMs" to ((completedBytes + activeSegment.payloadBytes) * 1000 / 32000),
                    "level" to peak.toDouble() / 32768, "message" to null)
                if (activeSegment.payloadBytes - checkpointBytes >= 32000) {
                    activeSegment.checkpoint()
                    checkpointBytes = activeSegment.payloadBytes
                    checkpoint("recording", null)
                    check(StatFs(sessionDirectory.path).availableBytes > 4L * 1024 * 1024) { "存储空间不足，录音已中断并保留原音" }
                    if (Build.VERSION.SDK_INT >= 29 && recorder.activeRecordingConfiguration?.isClientSilenced == true) {
                        error("麦克风被系统静音，录音已中断")
                    }
                }
                if (activeSegment.payloadBytes >= 60L * 32000) {
                    completedBytes += activeSegment.payloadBytes
                    segment = null
                    activeSegment.close()
                    segment = WavSegment(sessionDirectory, nextOrdinal++)
                    checkpointBytes = 0
                }
            }
            finalState = when (requested) { "pause" -> "paused"; "stop" -> "ready"; else -> "interrupted" }
            message = if (finalState == "interrupted") interruption else null
        } catch (failure: Exception) {
            Log.e(TAG, "capture_failed id=$sessionId state=$finalState requested=$requested", failure)
            finalState = if (completedBytes == 0L && (segment?.payloadBytes ?: 0) == 0L) "failed" else "interrupted"
            message = failure.message ?: "录音发生错误，已保留落盘原音"
        } finally {
            try {
                if (recorder?.recordingState == AudioRecord.RECORDSTATE_RECORDING) recorder.stop()
            } catch (failure: IllegalStateException) {
                if (requested !in listOf("pause", "stop", "interrupt")) {
                    finalState = "interrupted"
                    message = "麦克风异常停止，已保留落盘原音：${failure.message}"
                }
            }
            try {
                recorder?.release()
                activeRecorder = null
                inputSession = -1
            } catch (failure: Exception) {
                pendingInputRelease = recorder
                finalState = "stopping"
                message = "麦克风释放未确认：${failure.message}。请确认停止。"
            }
            if (segment != null) {
                completedBytes += segment.payloadBytes
                try { segment.close() } catch (failure: Exception) {
                    finalState = "interrupted"
                    message = "原音收尾失败，可从实际落盘片段恢复：${failure.message}"
                }
            }
            if (wakeLock?.isHeld == true) wakeLock?.release()
            wakeLock = null
            if (Build.VERSION.SDK_INT >= 26) focusRequest?.let { audioManager.abandonAudioFocusRequest(it) }
            focusRequest = null
            Log.i(TAG, "capture_finally id=$sessionId finalState=$finalState message=$message")
            publish(finalState, message)
            if (finalState == "paused") {
                mainHandler.post { getSystemService(NotificationManager::class.java).notify(602, notification("录音已暂停 · 返回应用继续或结束")) }
            } else if (finalState != "stopping") mainHandler.post {
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
            }
        }
    }

    private fun checkpoint(state: String, message: String?) {
        val storage = AtomicFile(File(sessionDirectory, "state.json"))
        val stream = storage.startWrite()
        try {
            stream.write(JSONObject().put("id", sessionId).put("state", state)
                .put("durationMs", completedBytes * 1000 / 32000)
                .put("message", message ?: JSONObject.NULL).toString().toByteArray())
            storage.finishWrite(stream)
        } catch (failure: Exception) {
            storage.failWrite(stream)
            throw failure
        }
    }

    private fun publish(state: String, message: String?): Boolean {
        current = mapOf("id" to sessionId, "state" to state,
            "durationMs" to completedBytes * 1000 / 32000, "level" to 0.0, "message" to message)
        if (::sessionDirectory.isInitialized) {
            try { checkpoint(state, message) } catch (failure: Exception) {
                current = current + mapOf("state" to if (state in listOf("ready", "interrupted", "failed")) "interrupted" else "stopping",
                    "message" to "录音检查点写入失败：${failure.message}")
                return false
            }
        }
        return true
    }

    private fun finishPaused(state: String, message: String?) {
        worker.execute {
            publish(state, message)
            mainHandler.post { stopForeground(STOP_FOREGROUND_REMOVE); stopSelf() }
        }
    }

    private fun retryInputRelease() {
        worker.execute {
            val recorder = pendingInputRelease ?: return@execute
            try {
                recorder.release()
                pendingInputRelease = null
                activeRecorder = null
                inputSession = -1
                publish("interrupted", "麦克风已释放，请检查已保留的原音。")
                mainHandler.post { stopForeground(STOP_FOREGROUND_REMOVE); stopSelf() }
            } catch (failure: Exception) {
                publish("stopping", "麦克风释放仍未确认：${failure.message}")
            }
        }
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        interrupt("应用已退出，录音已中断并保留原音。")
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        destroyed = true
        wakeCapture()
        if (current["state"] == "paused") publish("interrupted", "录音服务已停止，已保留原音。")
        if (callbackRegistered) {
            unregisterReceiver(noisy)
            audioManager.unregisterAudioDeviceCallback(devices)
            audioManager.unregisterAudioRecordingCallback(recordingCallback)
        }
        worker.shutdown()
        instance = null
        super.onDestroy()
    }
}
