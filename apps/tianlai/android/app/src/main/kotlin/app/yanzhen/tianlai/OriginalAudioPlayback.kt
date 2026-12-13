package app.yanzhen.tianlai

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodChannel
import java.io.File

internal class OriginalAudioPlayback(private val context: Context) {
    companion object {
        private var shared: OriginalAudioPlayback? = null
        fun get(context: Context): OriginalAudioPlayback = shared
            ?: OriginalAudioPlayback(context.applicationContext).also { shared = it }
    }
    private val audioManager = context.getSystemService(AudioManager::class.java)
    private var player: MediaPlayer? = null
    private var owner = ""
    private var paths = emptyList<File>()
    private var index = 0
    private var state = "closed"
    private var message: String? = null
    private var prepared = false
    private var wantPlay = false
    private var loadResult: MethodChannel.Result? = null
    private val handler = Handler(Looper.getMainLooper())
    private var loadTimeout: Runnable? = null
    private var focusRequest: AudioFocusRequest? = null
    private var legacyFocus = false
    private val focusListener = AudioManager.OnAudioFocusChangeListener { change ->
        if (change < 0) {
            try { pause(); message = "原音已因音频焦点变化暂停" }
            catch (failure: Exception) { fail("原音暂停未确认：${failure.message}") }
        }
    }

    fun handle(action: String, id: String, requestedPaths: List<String>?,
               startIndex: Int?, startMs: Int?, result: MethodChannel.Result) {
        try {
            if (action == "load") {
                check(loadResult == null) { "上一段原音尚在准备" }
                // 真实原音在 recordings；合成试听在 voice。两处之外一律不接受。
                val allowed = listOf("recordings", "voice").map {
                    File(context.filesDir, it).canonicalPath + File.separator
                }
                val files = requestedPaths?.map { File(it).canonicalFile } ?: error("缺少原音片段")
                check(files.isNotEmpty() && files.all { file ->
                    allowed.any { file.path.startsWith(it) } && file.isFile
                }) { "原音文件无效或缺失" }
                check(startIndex == null || (startIndex in files.indices && startMs != null && startMs >= 0)) {
                    "原音定位超出范围"
                }
                if (startIndex == null && owner == id && paths == files && prepared && state in listOf("ready", "paused")) {
                    result.success(snapshot())
                    return
                }
                check(player == null || (state in listOf("ready", "paused", "completed") && !wantPlay && player?.isPlaying != true)) {
                    "上一段原音尚未确认停止"
                }
                releaseCurrent()
                owner = id
                paths = files
                index = startIndex ?: 0
                wantPlay = false
                message = null
                loadResult = result
                val pending = result
                loadTimeout = Runnable {
                    if (loadResult === pending) fail("原音准备超时")
                }.also { handler.postDelayed(it, 15_000L) }
                prepareCurrent(startMs ?: 0)
                return
            }
            if (id != owner) {
                check(action in listOf("status", "pause", "dispose")) { "原音会话已改变" }
                result.success(mapOf("id" to id, "state" to "absent", "playing" to false))
                return
            }
            when (action) {
                "play" -> {
                    check(prepared && state in listOf("ready", "paused")) { "原音尚未准备完成" }
                    requestFocus()
                    player!!.start()
                    wantPlay = true
                    state = "playing"
                }
                "pause" -> pause()
                "dispose" -> close()
                "status" -> Unit
                else -> error("未知原音操作")
            }
            result.success(snapshot())
        } catch (failure: Exception) {
            if (id == owner && action in listOf("play", "pause", "dispose")) {
                fail("原音操作未确认：${failure.message}")
            }
            result.error("original_audio", failure.message, null)
        }
    }

    private fun prepareCurrent(offsetMs: Int = 0) {
        state = "loading"
        prepared = false
        val next = MediaPlayer()
        player = next
        try {
            next.setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
            next.setDataSource(paths[index].path)
            next.setOnPreparedListener {
                if (player !== it || state != "loading") return@setOnPreparedListener
                try {
                    if (offsetMs > 0) {
                        check(offsetMs < it.duration) { "原音时间超出片段" }
                        it.setOnSeekCompleteListener { ready ->
                            if (player === ready && state == "loading") {
                                ready.setOnSeekCompleteListener(null)
                                finishPreparing(ready)
                            }
                        }
                        it.seekTo(offsetMs)
                    } else finishPreparing(it)
                } catch (failure: Exception) { fail(failure.message ?: "原音启动失败") }
            }
            next.setOnCompletionListener {
                if (player !== it) return@setOnCompletionListener
                try {
                    if (index + 1 < paths.size && wantPlay) {
                        releaseCurrent()
                        index++
                        prepareCurrent()
                    } else { state = "completed"; wantPlay = false; abandonFocus() }
                } catch (failure: Exception) { fail(failure.message ?: "原音片段切换失败") }
            }
            next.setOnErrorListener { failed, what, extra ->
                if (player === failed) fail("原音播放错误（$what/$extra）")
                true
            }
            next.prepareAsync()
        } catch (failure: Exception) {
            fail(failure.message ?: "原音准备失败")
        }
    }

    private fun finishPreparing(current: MediaPlayer) {
        try {
            prepared = true
            state = "ready"
            if (wantPlay) { current.start(); state = "playing" }
            val receipt = snapshot()
            val pending = loadResult
            loadResult = null
            cancelLoadTimeout()
            pending?.success(receipt)
        } catch (failure: Exception) { fail(failure.message ?: "原音定位失败") }
    }

    private fun fail(reason: String) {
        state = "error"
        message = reason
        val pending = loadResult
        loadResult = null
        cancelLoadTimeout()
        pending?.error("original_audio", reason, null)
    }

    private fun cancelLoadTimeout() {
        loadTimeout?.let { handler.removeCallbacks(it) }
        loadTimeout = null
    }

    private fun requestFocus() {
        if (focusRequest != null || legacyFocus) return
        if (Build.VERSION.SDK_INT < 26) {
            @Suppress("DEPRECATION")
            val granted = audioManager.requestAudioFocus(focusListener, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
            check(granted == AudioManager.AUDIOFOCUS_REQUEST_GRANTED) { "无法取得原音音频焦点" }
            legacyFocus = true
            return
        }
        val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
            .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
            .setOnAudioFocusChangeListener(focusListener, Handler(Looper.getMainLooper())).build()
        check(audioManager.requestAudioFocus(request) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED) { "无法取得原音音频焦点" }
        focusRequest = request
    }

    private fun abandonFocus() {
        if (Build.VERSION.SDK_INT >= 26) focusRequest?.let { audioManager.abandonAudioFocusRequest(it) }
        if (legacyFocus) {
            @Suppress("DEPRECATION")
            audioManager.abandonAudioFocus(focusListener)
            legacyFocus = false
        }
        focusRequest = null
    }

    private fun pause() {
        wantPlay = false
        if (state == "error" || state == "loading") { close(); return }
        if (prepared && (state == "playing" || player?.isPlaying == true)) player!!.pause()
        check(!prepared || player?.isPlaying != true) { "底层仍在播放原音" }
        if (state != "completed" && state != "closed") state = "paused"
        abandonFocus()
    }

    private fun releaseCurrent() {
        player?.release()
        player = null
        prepared = false
    }

    fun close() {
        wantPlay = false
        releaseCurrent()
        abandonFocus()
        state = "closed"
        val pending = loadResult
        loadResult = null
        cancelLoadTimeout()
        pending?.error("original_audio", "原音准备已取消并释放", null)
    }

    fun activityClosed() {
        try { close() }
        catch (failure: Exception) { fail("原音释放未确认：${failure.message}") }
    }

    private fun snapshot(): Map<String, Any?> = mapOf(
        "id" to owner, "state" to state,
        "playing" to (if (state == "error") true else if (prepared) player?.isPlaying == true else wantPlay),
        "index" to index, "positionMs" to (if (prepared && state != "error") player?.currentPosition ?: 0 else 0),
        "message" to message)
}
