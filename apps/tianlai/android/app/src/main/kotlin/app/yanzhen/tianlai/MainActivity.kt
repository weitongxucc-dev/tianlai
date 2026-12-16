package app.yanzhen.tianlai

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.Bundle
import android.os.Looper
import android.util.Log
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : AudioServiceActivity() {
    companion object { private const val TAG = "TianlaiRecording" }
    private val originalAudio by lazy { OriginalAudioPlayback.get(applicationContext) }
    private val attachmentBridge by lazy { AttachmentBridge(this) }
    private val shareBridge by lazy { ShareIntentBridge(this, attachmentBridge) }
    private val backupBridge by lazy { BackupBridge(this) }
    private val aiConfigBridge by lazy { AiConfigBridge(this) }
    private val supabaseSessionBridge by lazy { SupabaseSessionBridge(this) }
    private val healthBridge by lazy { HealthBridge(this) }
    private val localSpeech by lazy { LocalSpeechBridge(this) }
    private var semanticMemory: SemanticMemoryBridge? = null
    private val phoneSources by lazy { PhoneSources(this) }
    private val albumShareBridge = AlbumShareBridge()
    private var permissionResult: MethodChannel.Result? = null
    private var reviewPermission: MethodChannel.Result? = null
    private lateinit var reviews: MethodChannel
    private var taskPermission = false
    private val handler = Handler(Looper.getMainLooper())
    private var testFocusRequest: AudioFocusRequest? = null
    private val testFocusListener = AudioManager.OnAudioFocusChangeListener { }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        semanticMemory?.close()
        semanticMemory = SemanticMemoryBridge(
            applicationContext.assets,
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.yanzhen.tianlai/semantic_memory")
        )
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.yanzhen.tianlai/phone_sources")
            .setMethodCallHandler(phoneSources::handle)
        reviews = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.yanzhen.tianlai/review")
        reviews.setMethodCallHandler { call, result ->
                when (call.method) {
                    "enable", "allowTask" -> {
                        if (Build.VERSION.SDK_INT >= 33 &&
                            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                            if (reviewPermission != null) {
                                result.error("busy", "正在请求通知权限", null)
                            } else {
                                reviewPermission = result
                                taskPermission = call.method == "allowTask"
                                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 603)
                            }
                        } else result.success(ReviewReminder.enable(this, call.method == "allowTask"))
                    }
                    "disable" -> result.success(ReviewReminder.disable(this))
                    "status" -> result.success(ReviewReminder.status(this))
                    "taskAccess" -> result.success(ReviewReminder.allowed(this))
                    "settings" -> try {
                        startActivity(ReviewReminder.settings(this))
                        result.success(null)
                    } catch (_: android.content.ActivityNotFoundException) {
                        result.error("unavailable", "请在系统设置中检查天籁通知", null)
                    }
                    "posted" -> if (packageName == "app.yanzhen.tianlai.uitest") {
                        result.success(getSystemService(android.app.NotificationManager::class.java)
                            .activeNotifications.count { it.notification.channelId == "review_reminders" })
                    } else result.notImplemented()
                    "testOpenReminder" -> if (packageName == "app.yanzhen.tianlai.uitest") {
                        val posted = getSystemService(android.app.NotificationManager::class.java)
                            .activeNotifications.singleOrNull {
                                it.notification.channelId == "review_reminders" &&
                                    it.notification.extras.getString(android.app.Notification.EXTRA_TEXT) == call.arguments
                            }
                        if (posted == null) result.success(false) else {
                            posted.notification.contentIntent.send()
                            result.success(true)
                        }
                    } else result.notImplemented()
                    "foreground" -> result.success(ReviewReminder.foreground(this, intent))
                    "background" -> {
                        ReviewReminder.arm(this, call.arguments as String)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.yanzhen.tianlai/original_audio")
            .setMethodCallHandler { call, result ->
                val id = call.argument<String>("id")
                if (id == null) result.error("original_audio", "缺少原音会话", null)
                else originalAudio.handle(call.method, id, call.argument<List<String>>("paths"),
                    call.argument<Int>("index"), call.argument<Int>("positionMs"), result)
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.yanzhen.tianlai/attachments")
            .setMethodCallHandler { call, result -> attachmentBridge.handle(call, result) }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.yanzhen.tianlai/share")
            .also { shareBridge.attach(it) }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.yanzhen.tianlai/music_sources", io.flutter.plugin.common.StandardMethodCodec.INSTANCE, flutterEngine.dartExecutor.binaryMessenger.makeBackgroundTaskQueue())
            .setMethodCallHandler { call, result ->
                if (call.method != "hrefs") result.notImplemented() else try {
                    val xml = call.arguments as String
                    require(!xml.contains("<!DOCTYPE", ignoreCase = true))
                    val parser = android.util.Xml.newPullParser()
                    parser.setFeature(org.xmlpull.v1.XmlPullParser.FEATURE_PROCESS_NAMESPACES, true)
                    parser.setInput(java.io.StringReader(xml))
                    val links = mutableListOf<String>()
                    while (parser.next() != org.xmlpull.v1.XmlPullParser.END_DOCUMENT) {
                        if (parser.eventType == org.xmlpull.v1.XmlPullParser.START_TAG && parser.namespace == "DAV:" && parser.name == "href") links.add(parser.nextText())
                    }
                    result.success(links)
                } catch (e: Exception) { result.error("invalid_response", "无法读取 WebDAV 文件列表", null) }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.yanzhen.tianlai/local_speech").setMethodCallHandler(localSpeech::handle)
        val healthChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.yanzhen.tianlai/health")
        healthChannel.setMethodCallHandler { call, result -> healthBridge.handle(call, result) }
        healthBridge.attach(healthChannel)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.yanzhen.tianlai/backup")
            .setMethodCallHandler { call, result -> backupBridge.handle(call, result) }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.yanzhen.tianlai/album_share", io.flutter.plugin.common.StandardMethodCodec.INSTANCE, flutterEngine.dartExecutor.binaryMessenger.makeBackgroundTaskQueue())
            .setMethodCallHandler { call, result -> albumShareBridge.handle(call, result) }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.yanzhen.tianlai/ai_config")
            .setMethodCallHandler { call, result -> aiConfigBridge.handle(call, result) }
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "app.yanzhen.tianlai/connector_credentials",
            io.flutter.plugin.common.StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue())
            .setMethodCallHandler(ConnectorCredentialStore(applicationContext)::handle)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.yanzhen.tianlai/supabase_session")
            .setMethodCallHandler { call, result -> supabaseSessionBridge.handle(call, result) }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.yanzhen.tianlai/recording")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "permission" -> result.success(hasMicrophone())
                    "requestPermission" -> {
                        if (hasMicrophone()) result.success(true)
                        else if (permissionResult != null) result.error("busy", "权限请求尚未结束", null)
                        else {
                            permissionResult = result
                            requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 602)
                        }
                    }
                    "status" -> result.success(RecordingService.snapshot())
                    "testAudioFocusLoss" -> {
                        if (applicationContext.packageName != "app.yanzhen.tianlai.uitest") {
                            result.error("unsupported", "仅集成测试包支持音频焦点探针", null)
                        } else if (Build.VERSION.SDK_INT >= 26) {
                            val manager = getSystemService(AudioManager::class.java)
                            testFocusRequest = AudioFocusRequest.Builder(
                                AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE,
                            ).setAudioAttributes(
                                AudioAttributes.Builder()
                                    .setUsage(AudioAttributes.USAGE_MEDIA)
                                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                                    .build(),
                            ).setOnAudioFocusChangeListener(testFocusListener, handler).build()
                            result.success(
                                manager.requestAudioFocus(testFocusRequest!!) ==
                                    AudioManager.AUDIOFOCUS_REQUEST_GRANTED,
                            )
                        } else {
                            result.error("unsupported", "Android 8 以下不支持该探针", null)
                        }
                    }
                    "testAudioFocusRelease" -> {
                        val request = testFocusRequest
                        if (request == null) {
                            result.success(false)
                        } else {
                            getSystemService(AudioManager::class.java)
                                .abandonAudioFocusRequest(request)
                            testFocusRequest = null
                            result.success(true)
                        }
                    }
                    "start", "resume" -> {
                        Log.i(TAG, "channel_start method=${call.method} state=${lifecycle.currentState} hasFocus=${hasWindowFocus()}")
                        if (!hasMicrophone()) result.error("permission", "请先允许麦克风权限", null)
                        else if (!lifecycle.currentState.isAtLeast(androidx.lifecycle.Lifecycle.State.RESUMED)) {
                            result.error("background", "请在应用前台开始录音", null)
                        } else {
                            val sessionId: String
                            val sessionDirectory: File
                            try {
                                sessionId = call.argument<String>("id") ?: error("缺少录音标识")
                                sessionDirectory = File(call.argument<String>("directory") ?: error("缺少目录")).canonicalFile
                                val allowed = File(filesDir, "recordings").canonicalFile
                                require(sessionId.matches(Regex("[a-zA-Z0-9-]+")) &&
                                    sessionDirectory.parentFile == allowed && sessionDirectory.name == sessionId) { "录音目录无效" }
                            } catch (failure: Exception) {
                                result.error("start_rejected", failure.message, null)
                                return@setMethodCallHandler
                            }
                            try {
                                val intent = Intent(this, RecordingService::class.java)
                                    .setAction(call.method).putExtra("id", sessionId)
                                    .putExtra("directory", sessionDirectory.path)
                                if (Build.VERSION.SDK_INT >= 26) startForegroundService(intent) else startService(intent)
                                awaitState(result, sessionId, "recording", 100)
                            } catch (failure: Exception) {
                                result.error("start", failure.message, null)
                            }
                        }
                    }
                    "pause", "stop", "interrupt" -> {
                        val sessionId = call.argument<String>("id")
                        if (sessionId != RecordingService.snapshot()["id"]) {
                            result.error("stale", "录音会话不匹配", null)
                        } else {
                            RecordingService.command(call.method)
                            awaitState(result, sessionId!!, if (call.method == "pause") "paused" else "ended", 100)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun hasMicrophone() = checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // 冷启动：先记下权限说明请求，等 Dart 侧来取。
        healthBridge.onRationaleIntent(intent, deliverNow = false)
        // 冷启动：系统分享意图在 Dart 启动前先进入原生队列。
        shareBridge.onColdStart(intent)
    }

    override fun onStart() {
        super.onStart()
        Log.i(TAG, "activity_start state=${lifecycle.currentState} hasFocus=${hasWindowFocus()}")
    }

    override fun onResume() {
        super.onResume()
        Log.i(TAG, "activity_resume state=${lifecycle.currentState} hasFocus=${hasWindowFocus()}")
    }

    override fun onPause() {
        localSpeech.pauseDictation()
        phoneSources.pause()
        Log.i(TAG, "activity_pause state=${lifecycle.currentState} hasFocus=${hasWindowFocus()}")
        super.onPause()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (::reviews.isInitialized &&
            (intent.getBooleanExtra("openReview", false) || intent.getBooleanExtra("openTask", false))) {
            reviews.invokeMethod("opened", null)
        }
        healthBridge.onRationaleIntent(intent, deliverNow = true)
        // 热启动：应用在前台或后台时继续接收分享。
        shareBridge.onNewIntent(intent)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        semanticMemory?.close()
        semanticMemory = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() {
        testFocusRequest?.let {
            getSystemService(AudioManager::class.java).abandonAudioFocusRequest(it)
            testFocusRequest = null
        }
        localSpeech.close()
        phoneSources.close()
        shareBridge.dispose()
        originalAudio.activityClosed()
        super.onDestroy()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (localSpeech.onActivityResult(requestCode, resultCode, data) ||
            phoneSources.onPicked(requestCode, resultCode, data)) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        if (healthBridge.onActivityResult(requestCode, resultCode, data)) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        if (!attachmentBridge.onActivityResult(requestCode, resultCode, data)) {
            backupBridge.onActivityResult(requestCode, resultCode, data)
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun awaitState(result: MethodChannel.Result, id: String, expected: String, remaining: Int) {
        val value = RecordingService.snapshot()
        val state = value["state"]
        val terminal = state in listOf("ready", "interrupted", "failed")
        if (value["id"] == id && (state == expected || (expected == "ended" && terminal))) result.success(value)
        else if (value["id"] == id && terminal) result.error("recording", value["message"]?.toString() ?: "录音已中断", value)
        else if (remaining == 0) {
            RecordingService.command("interrupt")
            result.error("timeout", "录音服务未确认状态，已请求中断；请检查原音草稿", null)
        } else handler.postDelayed({ awaitState(result, id, expected, remaining - 1) }, 100)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (phoneSources.onPermission(requestCode)) return
        if (requestCode == 603) {
            reviewPermission?.success(ReviewReminder.enable(this, taskPermission))
            reviewPermission = null
            return
        }
        if (healthBridge.onRequestPermissionsResult(requestCode, permissions, grantResults)) return
        if (attachmentBridge.onRequestPermissionsResult(requestCode, grantResults)) return
        if (requestCode == 602) {
            permissionResult?.success(hasMicrophone())
            permissionResult = null
        }
    }
}
