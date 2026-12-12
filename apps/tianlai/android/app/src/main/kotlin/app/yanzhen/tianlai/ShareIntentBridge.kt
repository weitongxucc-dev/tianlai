package app.yanzhen.tianlai

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Parcelable
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.Executors

/**
 * Android 系统分享收件箱。
 *
 * 纯文字只在内存里等待本人核对。附件先复制到应用私有 media-originals 目录并入队；
 * 队列要等 Dart 侧确认草稿已落盘才移除，因此冷启动、热启动和进程重启都不会漏收。
 * Android 从最近任务恢复时带的 FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY 会跳过，
 * 避免同一个分享意图再次生成草稿。
 */
class ShareIntentBridge(
    private val activity: Activity,
    private val attachments: AttachmentBridge,
) {
    private val executor = Executors.newSingleThreadExecutor()
    private val preferences by lazy {
        activity.getSharedPreferences("tianlai_share_inbox", Context.MODE_PRIVATE)
    }
    private val lock = Any()
    private val textQueue = linkedMapOf<String, Map<String, Any?>>()
    private var channel: MethodChannel? = null
    private var lastFingerprint: String? = null
    private var lastFingerprintAt = 0L
    private var disposed = false

    fun attach(channel: MethodChannel) {
        this.channel = channel
        channel.setMethodCallHandler { call, result -> handle(call, result) }
    }

    fun onColdStart(intent: Intent?) = receive(intent)

    fun onNewIntent(intent: Intent) = receive(intent)

    fun dispose() {
        disposed = true
        synchronized(lock) { textQueue.clear() }
        channel?.setMethodCallHandler(null)
        channel = null
        executor.shutdown()
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "takePending" -> result.success(readQueue())
            "ack" -> {
                val id = call.argument<String>("id")
                if (id.isNullOrEmpty()) result.error("share_ack", "缺少分享标识", null)
                else {
                    remove(id)
                    result.success(true)
                }
            }
            "testTextIntent" -> if (activity.packageName.endsWith(".uitest")) {
                val test = Intent(Intent.ACTION_SEND).setType("text/plain")
                    .putExtra(Intent.EXTRA_TEXT, call.argument<String>("text"))
                if (call.argument<Boolean>("cold") == true) onColdStart(test)
                else activity.startActivity(test.setClass(activity, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP))
                result.success(null)
            } else result.notImplemented()
            else -> result.notImplemented()
        }
    }

    private fun receive(intent: Intent?) {
        if (intent == null) return
        val action = intent.action
        if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) return
        if ((intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0) return

        val text = extractText(intent)
        val streams = extractStreams(intent)
        val fingerprint = buildString {
            append(action)
            append('\u0000').append(intent.type)
            append('\u0000').append(text)
            append('\u0000').append(intent.getStringExtra(Intent.EXTRA_SUBJECT))
            for (uri in streams) append('\u0000').append(uri)
        }
        val digest = MessageDigest.getInstance("SHA-256").digest(fingerprint.toByteArray())
            .joinToString("") { "%02x".format(it) }
        val now = System.currentTimeMillis()
        synchronized(lock) {
            if (digest == lastFingerprint &&
                now - lastFingerprintAt < DUPLICATE_WINDOW_MS
            ) {
                return
            }
            lastFingerprint = digest
            lastFingerprintAt = now
        }

        val batchId = UUID.randomUUID().toString()
        val mimeType = intent.type
        if (streams.isEmpty() || (mimeType == "text/plain" && !text.isNullOrBlank())) {
            val problem = when {
                streams.isNotEmpty() -> "文字分享包含附件，请只选文字，或从手札添加文件。"
                action != Intent.ACTION_SEND || mimeType?.substringBefore(';') != "text/plain" ->
                    "请选择一段纯文字分享，附件请从手札添加。"
                text.isNullOrBlank() -> "分享内容为空，请重新选择。"
                text.toByteArray().size > 65536 -> "文字超过 64 KB，请先在来源应用中选取一段。"
                else -> null
            }
            synchronized(lock) {
                if (textQueue.size >= 4) {
                    textQueue["overflow"] = mapOf("id" to "overflow", "reviewText" to true,
                        "errors" to listOf("待核对的分享过多，请稍后重新分享。"))
                } else {
                    textQueue[batchId] = mapOf(
                        "id" to batchId, "receivedAt" to now, "reviewText" to true,
                        "action" to action, "mimeType" to mimeType,
                        "text" to if (problem == null) text else "",
                        "errors" to listOfNotNull(problem)
                    )
                }
            }
            if (activity.intent === intent) activity.intent = Intent(Intent.ACTION_MAIN)
            notifyDart()
            return
        }
        val subject = intent.getStringExtra(Intent.EXTRA_SUBJECT)
        executor.execute {
            val media = JSONArray()
            val errors = JSONArray()
            for (uri in streams) {
                try {
                    media.put(JSONObject(attachments.copyShared(uri)))
                } catch (failure: Exception) {
                    errors.put(failure.message ?: "分享附件复制失败")
                }
            }
            if (text.isNullOrBlank() && media.length() == 0 && errors.length() == 0) {
                errors.put("这次分享没有可保存的文字或文件")
            }
            val batch = JSONObject()
                .put("id", batchId)
                .put("receivedAt", now)
                .put("action", action)
                .put("mimeType", mimeType)
                .put("text", text)
                .put("subject", subject)
                .put("media", media)
                .put("errors", errors)
            enqueue(batch)
            notifyDart()
        }
    }

    private fun extractText(intent: Intent): String? {
        val direct = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
        if (!direct.isNullOrBlank()) return direct
        val clipped = intent.clipData
            ?.takeIf { it.itemCount > 0 }
            ?.getItemAt(0)
            ?.text
            ?.toString()
        if (!clipped.isNullOrBlank()) return clipped
        val data = intent.dataString
        return if (data != null && (data.startsWith("http://") || data.startsWith("https://"))) {
            data
        } else {
            null
        }
    }

    private fun extractStreams(intent: Intent): List<Uri> {
        val values = when (intent.action) {
            Intent.ACTION_SEND -> {
                val single = parcelable<Uri>(intent, Intent.EXTRA_STREAM)
                if (single != null) listOf(single) else parcelableList<Uri>(intent, Intent.EXTRA_STREAM)
            }
            Intent.ACTION_SEND_MULTIPLE -> parcelableList<Uri>(intent, Intent.EXTRA_STREAM)
            else -> emptyList()
        }
        val result = LinkedHashSet<Uri>(values)
        val clip = intent.clipData
        if (clip != null) {
            for (index in 0 until clip.itemCount) {
                clip.getItemAt(index)?.uri?.let { result.add(it) }
            }
        }
        return result.toList()
    }

    private inline fun <reified T : Parcelable> parcelable(intent: Intent, key: String): T? =
        if (Build.VERSION.SDK_INT >= 33) {
            intent.getParcelableExtra(key, T::class.java)
        } else {
            @Suppress("DEPRECATION")
            (intent.getParcelableExtra(key) as? T)
        }

    private inline fun <reified T : Parcelable> parcelableList(
        intent: Intent,
        key: String,
    ): List<T> =
        if (Build.VERSION.SDK_INT >= 33) {
            intent.getParcelableArrayListExtra(key, T::class.java) ?: emptyList()
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableArrayListExtra<Parcelable>(key)?.filterIsInstance<T>()
                ?: emptyList()
        }

    private fun enqueue(batch: JSONObject) {
        synchronized(lock) {
            val queue = JSONArray(preferences.getString(KEY_QUEUE, "[]") ?: "[]")
            val next = JSONArray()
            for (index in 0 until queue.length()) {
                val item = queue.optJSONObject(index) ?: continue
                if (item.optString("id") != batch.optString("id")) next.put(item)
            }
            next.put(batch)
            preferences.edit().putString(KEY_QUEUE, next.toString()).commit()
        }
    }

    private fun remove(id: String) {
        synchronized(lock) {
            if (textQueue.remove(id) != null) return
            val queue = JSONArray(preferences.getString(KEY_QUEUE, "[]") ?: "[]")
            val next = JSONArray()
            for (index in 0 until queue.length()) {
                val item = queue.optJSONObject(index) ?: continue
                if (item.optString("id") != id) next.put(item)
            }
            preferences.edit().putString(KEY_QUEUE, next.toString()).commit()
        }
    }

    private fun readQueue(): List<Map<String, Any?>> = synchronized(lock) {
        val queue = JSONArray(preferences.getString(KEY_QUEUE, "[]") ?: "[]")
        val result = ArrayList<Map<String, Any?>>(queue.length() + textQueue.size)
        result.addAll(textQueue.values)
        for (index in 0 until queue.length()) {
            queue.optJSONObject(index)?.let { result.add(convert(it)) }
        }
        result
    }

    private fun convert(value: JSONObject): Map<String, Any?> {
        val result = LinkedHashMap<String, Any?>()
        val keys = value.keys()
        while (keys.hasNext()) {
            val key = keys.next()
            result[key] = convertValue(value.opt(key))
        }
        return result
    }

    private fun convertValue(value: Any?): Any? = when (value) {
        null, JSONObject.NULL -> null
        is JSONObject -> convert(value)
        is JSONArray -> {
            val result = ArrayList<Any?>(value.length())
            for (index in 0 until value.length()) result.add(convertValue(value.opt(index)))
            result
        }
        else -> value
    }

    private fun notifyDart() {
        if (disposed) return
        activity.runOnUiThread {
            if (!disposed) channel?.invokeMethod("shareReceived", null)
        }
    }

    private companion object {
        const val KEY_QUEUE = "pending"
        const val DUPLICATE_WINDOW_MS = 1500L
    }
}
