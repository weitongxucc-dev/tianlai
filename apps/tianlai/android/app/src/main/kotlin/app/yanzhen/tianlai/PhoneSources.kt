package app.yanzhen.tianlai

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.CalendarContract
import android.provider.ContactsContract
import android.provider.Settings
import android.provider.Telephony
import android.service.notification.NotificationListenerService
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.util.Calendar
import java.util.TimeZone

/** No posted-event collection or history. Look up active notifications only on request. */
class CurrentNotices : NotificationListenerService() {
    companion object {
        @Volatile var connected: CurrentNotices? = null
            private set
    }

    override fun onListenerConnected() { connected = this }
    override fun onListenerDisconnected() { if (connected === this) connected = null }
    override fun onDestroy() {
        if (connected === this) connected = null
        super.onDestroy()
    }
}

internal class PhoneSources(private val activity: Activity) {
    private val location = OneShotLocation(activity)
    private var document: MethodChannel.Result? = null
    private val worker = Executors.newSingleThreadExecutor()
    private var pick: MethodChannel.Result? = null
    private var permission: MethodChannel.Result? = null
    private var calendarRequest: MethodChannel.Result? = null
    private val calendarPrefs = activity.getSharedPreferences("agenda", Context.MODE_PRIVATE)
    private val calendarGranted get() = activity.checkSelfPermission(Manifest.permission.READ_CALENDAR) ==
        PackageManager.PERMISSION_GRANTED
    private val calendarEnabled get() = calendarPrefs.getBoolean("show", false) && calendarGranted
    private val smsGranted get() = activity.checkSelfPermission(Manifest.permission.READ_SMS) ==
        PackageManager.PERMISSION_GRANTED
    private val noticesGranted get() = if (Build.VERSION.SDK_INT >= 27)
        activity.getSystemService(NotificationManager::class.java)
            .isNotificationListenerAccessGranted(ComponentName(activity, CurrentNotices::class.java))
        else CurrentNotices.connected != null

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "openMicrosoftLogin" -> {
                    activity.startActivity(Intent(Intent.ACTION_VIEW,
                        Uri.parse("https://microsoft.com/devicelogin")))
                    result.success(null)
                }
                "openIssue" -> {
                    val repo = call.argument<String>("repo").orEmpty()
                    val number = call.argument<Number>("number")?.toLong() ?: 0
                    if (!Regex("[a-z0-9][a-z0-9-]{0,38}/[a-z0-9_.-]{1,100}").matches(repo) ||
                        repo.substringAfter('/') in listOf(".", "..") || number <= 0) {
                        return result.error("invalid", "事项地址无效", null)
                    }
                    activity.startActivity(Intent(Intent.ACTION_VIEW,
                        Uri.parse("https://github.com/$repo/issues/$number")))
                    result.success(null)
                }
                "allowApproximate" -> location.authorize(result)
                "locationGranted" -> result.success(location.granted)
                "approximateLocation" -> location.locate(result)
                "cancelLocation" -> {
                    location.cancel()
                    result.success(null)
                }
                "pickText" -> {
                    if (document != null) return result.error("busy", "正在选取文件", null)
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "text/*"
                        putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("text/plain", "text/markdown"))
                        putExtra(Intent.EXTRA_LOCAL_ONLY, true)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    activity.startActivityForResult(intent, 7354)
                    document = result
                }
                "testText" -> if (activity.packageName.endsWith(".uitest")) {
                    read(result) { (call.arguments as ByteArray).inputStream().use(::readTextBytes) }
                } else result.notImplemented()
                "agendaOff" -> {
                    calendarPrefs.edit().putBoolean("show", false).apply()
                    result.success(null)
                }
                "agendaOn" -> {
                    if (calendarRequest != null) return result.error("busy", "正在请求授权", null)
                    if (calendarGranted) {
                        calendarPrefs.edit().putBoolean("show", true).apply()
                        result.success(true)
                    } else {
                        activity.requestPermissions(arrayOf(Manifest.permission.READ_CALENDAR), 7353)
                        calendarRequest = result
                    }
                }
                "agendaStatus" -> {
                    if (!calendarGranted) calendarPrefs.edit().remove("show").apply()
                    result.success(calendarEnabled)
                }
                "agendaToday" -> read(result) {
                    if (!calendarEnabled) throw SecurityException()
                    val events = today()
                    if (!calendarEnabled) throw SecurityException()
                    events
                }
                "calendarAvailable" -> result.success(calendarEditor().resolveActivity(activity.packageManager) != null)
                "calendarDraft" -> {
                    val title = call.argument<String>("title")?.trim().orEmpty()
                    val start = call.argument<Number>("start")?.toLong() ?: 0L
                    if (title.length !in 1..80 || start <= System.currentTimeMillis() || start > 4102444800000L) {
                        return result.error("invalid", "请核对标题与未来时间", null)
                    }
                    activity.startActivity(calendarEditor().apply {
                        putExtra(CalendarContract.Events.TITLE, title)
                        putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, start)
                        putExtra(CalendarContract.EXTRA_EVENT_END_TIME, start + 30 * 60000L)
                    })
                    // ACTION_INSERT does not attest to a calendar save.
                    result.success(null)
                }
                "testPreview" -> if (activity.packageName.endsWith(".uitest")) {
                    result.success(preview(call.arguments as String, "测试", 0))
                } else result.notImplemented()
                "status" -> result.success(mapOf("sms" to smsGranted, "notices" to noticesGranted))
                "contact" -> {
                    if (pick != null) return result.error("busy", "正在选取联系人", null)
                    val intent = Intent(Intent.ACTION_PICK, ContactsContract.CommonDataKinds.Phone.CONTENT_URI)
                    activity.startActivityForResult(intent, 7351)
                    pick = result
                }
                "allowSms" -> {
                    if (smsGranted) return result.success(true)
                    if (permission != null) return result.error("busy", "正在请求授权", null)
                    activity.requestPermissions(arrayOf(Manifest.permission.READ_SMS), 7352)
                    permission = result
                }
                "appSettings", "notificationSettings" -> {
                    val intent = if (call.method == "appSettings")
                        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + activity.packageName))
                    else Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
                    activity.startActivity(intent)
                    result.success(null)
                }
                "sms", "notices" -> {
                    val term = (call.arguments as? String)?.trim().orEmpty()
                    if (term.length !in 2..50) return result.error("query", "请输入 2 至 50 个字", null)
                    val sms = call.method == "sms"
                    read(result) {
                        if (sms && !smsGranted || !sms && !noticesGranted) throw SecurityException()
                        val hits = if (sms) inbox(term) else notices(term)
                        if (sms && !smsGranted || !sms && !noticesGranted) throw SecurityException()
                        hits
                    }
                }
                else -> result.notImplemented()
            }
        } catch (_: ActivityNotFoundException) {
            result.error("unavailable", "系统没有对应的选择器或设置页面", null)
        } catch (_: SecurityException) {
            result.error("denied", "系统未允许这项访问", null)
        }
    }

    private fun calendarEditor() = Intent(Intent.ACTION_INSERT).apply {
        setDataAndType(CalendarContract.Events.CONTENT_URI, "vnd.android.cursor.dir/event")
    }

    fun onPermission(code: Int): Boolean {
        if (location.permission(code)) return true
        if (code == 7353) {
            val request = calendarRequest ?: return true
            calendarRequest = null
            calendarPrefs.edit().putBoolean("show", calendarGranted).apply()
            request.success(calendarGranted)
            return true
        }
        if (code != 7352) return false
        permission?.success(smsGranted)
        permission = null
        return true
    }

    fun onPicked(code: Int, status: Int, data: Intent?): Boolean {
        if (code == 7354) {
            val result = document ?: return true
            document = null
            val uri = data?.data
            if (status != Activity.RESULT_OK || uri == null) result.success(null)
            else if (uri.scheme != "content" || uri.authority.isNullOrBlank()) {
                result.error("invalid", "文件来源无法核对", null)
            } else read(result) {
                // Never persist the picker grant, URI or original file.
                activity.contentResolver.openInputStream(uri)?.use(::readTextBytes)
                    ?: throw IOException()
            }
            return true
        }
        if (code != 7351) return false
        val result = pick ?: return true
        pick = null
        val uri = data?.data
        if (status != Activity.RESULT_OK || uri == null) {
            result.success(null)
        } else if (uri.scheme != "content" || uri.authority != ContactsContract.AUTHORITY) {
            result.error("invalid", "联系人来源无法核对", null)
        } else read(result) {
            val fields = arrayOf(ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME)
            activity.contentResolver.query(uri, fields, null, null, null)?.use { cursor ->
                check(cursor.moveToFirst())
                val name = cursor.getString(0).orEmpty().trim()
                mapOf("name" to name.takeUnless { it.count(Char::isDigit) >= 4 }.orEmpty())
            } ?: error("No contact")
        }
        return true
    }

    private class TooLarge : IOException()

    private fun readTextBytes(input: InputStream): ByteArray {
        val limit = 64 * 1024
        val out = ByteArrayOutputStream()
        val buffer = ByteArray(4096)
        while (true) {
            val n = input.read(buffer, 0, minOf(buffer.size, limit + 1 - out.size()))
            if (n < 0) return out.toByteArray()
            if (n == 0) throw IOException()
            if (out.size() + n > limit) throw TooLarge()
            out.write(buffer, 0, n)
        }
    }

    private fun read(result: MethodChannel.Result, block: () -> Any) {
        worker.execute {
            try {
                val value = block()
                activity.runOnUiThread { if (!activity.isDestroyed) result.success(value) }
            } catch (_: TooLarge) {
                result.error("tooLarge", "文件超过 64 KB", null)
            } catch (_: IOException) {
                result.error("fileRead", "无法读取文件，请重新选择", null)
            } catch (_: SecurityException) {
                result.error("denied", "访问受限或权限已撤回，请检查系统设置", null)
            } catch (_: RuntimeException) {
                result.error("unavailable", "来源暂不可用，请检查系统权限后重试", null)
            }
        }
    }

    // All-day instances use UTC day boundaries. Timed events use the device timezone.
    private fun today(): List<Map<String, Any>> {
        val day = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        val utc = Calendar.getInstance(TimeZone.getTimeZone("UTC")).apply {
            clear()
            set(day.get(Calendar.YEAR), day.get(Calendar.MONTH), day.get(Calendar.DAY_OF_MONTH))
        }
        val start = day.timeInMillis
        val allStart = utc.timeInMillis
        day.add(Calendar.DAY_OF_MONTH, 1)
        val end = day.timeInMillis
        val allEnd = allStart + 86400000L
        val uri = CalendarContract.Instances.CONTENT_URI.buildUpon()
        ContentUris.appendId(uri, minOf(start, allStart))
        ContentUris.appendId(uri, maxOf(end, allEnd))
        val fields = arrayOf("title", "begin", "end", "allDay")
        val selection = "visible = 1 AND (eventStatus IS NULL OR eventStatus != 2) AND " +
            "((allDay = 0 AND begin < ? AND end > ?) OR (allDay = 1 AND begin < ? AND end > ?))"
        val args = arrayOf(end, start, allEnd, allStart).map { it.toString() }.toTypedArray()
        val rows = mutableListOf<Map<String, Any>>()
        activity.contentResolver.query(uri.build(), fields, selection, args, "begin ASC")?.use {
            while (it.moveToNext() && rows.size < 51) {
                val all = it.getInt(3) == 1
                val title = it.getString(0).orEmpty()
                rows.add(mapOf("title" to title.take(100).ifBlank { "未命名日程" },
                    "start" to if (all) start else it.getLong(1),
                    "end" to if (all) end else it.getLong(2), "all" to all))
            }
        } ?: error("Calendar unavailable")
        return rows
    }

    private fun inbox(term: String): List<Map<String, Any>> {
        val hits = mutableListOf<Map<String, Any>>()
        val since = System.currentTimeMillis() - 7L * 86400000
        val sms = Telephony.Sms.Inbox.CONTENT_URI
        val cursor = activity.contentResolver.query(sms, arrayOf("body", "date"),
            "date >= ?", arrayOf(since.toString()), "date DESC") ?: error("No inbox")
        cursor.use {
            while (it.position < 49 && hits.size < 5 && it.moveToNext()) {
                preview(it.getString(0).orEmpty(), term, it.getLong(1))?.let(hits::add)
            }
        }
        return hits
    }

    private fun notices(term: String): List<Map<String, Any>> {
        val listener = CurrentNotices.connected ?: error("Not connected")
        val current = listener.activeNotifications ?: error("Unavailable")
        return current.asSequence().filter { it.packageName != activity.packageName }
            .sortedByDescending { it.postTime }.mapNotNull {
                val extra = it.notification.extras
                val text = listOfNotNull(extra.getCharSequence(Notification.EXTRA_TITLE),
                    extra.getCharSequence(Notification.EXTRA_BIG_TEXT)
                        ?: extra.getCharSequence(Notification.EXTRA_TEXT)).joinToString(" ")
                preview(text, term, it.postTime)
            }.take(5).toList()
    }

    private val sensitive = Regex(
        """验证码|驗證碼|校验码|动态码|口令|密码|取件码|安全码|登录码|银行卡|OTP|passcode|password|verification|securitycode|\bcode\b|\p{Nd}{4,}""",
        RegexOption.IGNORE_CASE
    )
    private val separators = Regex("""[\s\p{Z}\p{Cf}._-]+""")

    private fun preview(text: String, term: String, time: Long): Map<String, Any>? {
        if (sensitive.containsMatchIn(text) || sensitive.containsMatchIn(text.replace(separators, ""))) return null
        val at = text.indexOf(term, ignoreCase = true)
        if (at < 0) return null
        val start = maxOf(0, at - 40)
        return mapOf("text" to text.substring(start, minOf(start + 160, text.length)), "time" to time)
    }

    fun pause() = location.cancel()

    fun close() {
        location.close()
        document?.success(null)
        document = null
        calendarRequest?.success(false)
        calendarRequest = null
        pick?.success(null)
        permission?.success(false)
        worker.shutdownNow()
    }
}
