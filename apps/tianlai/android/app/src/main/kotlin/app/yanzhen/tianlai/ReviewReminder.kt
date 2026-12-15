package app.yanzhen.tianlai

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import org.json.JSONArray
import java.util.Calendar

/** Only due times and quiet hours leave the Flutter scheduler. No titles or user data. */
class ReviewReminder : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val pending = prefs(context).getString("windows", null) ?: return
        process(context, JSONArray(pending), deliver = true)
    }

    companion object {
        private const val CHANNEL = "review_reminders"
        private const val ID = 3033
        private const val TASK_ID = 3034
        private fun prefs(c: Context) = c.getSharedPreferences(CHANNEL, Context.MODE_PRIVATE)
        private fun notifications(c: Context) = c.getSystemService(NotificationManager::class.java)
        private fun alarms(c: Context) = c.getSystemService(AlarmManager::class.java)
        private fun trigger(c: Context) = PendingIntent.getBroadcast(
            c, ID, Intent(c, ReviewReminder::class.java), PendingIntent.FLAG_IMMUTABLE
        )

        fun allowed(c: Context): Boolean {
            val manager = notifications(c)
            return manager.areNotificationsEnabled() &&
                manager.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE
        }

        fun status(c: Context): String = when {
            !prefs(c).getBoolean("enabled", false) -> "off"
            !allowed(c) -> "blocked"
            else -> "on"
        }

        fun enable(c: Context, forTask: Boolean = false): String {
            notifications(c).createNotificationChannel(
                NotificationChannel(CHANNEL, "回顾与待办", NotificationManager.IMPORTANCE_DEFAULT)
            )
            if (!allowed(c)) return "blocked"
            if (!forTask) prefs(c).edit().putBoolean("enabled", true).apply()
            return "on"
        }

        fun disable(c: Context): String {
            prefs(c).edit().putBoolean("enabled", false).apply()
            notifications(c).cancel(ID)
            val pending = prefs(c).getString("windows", null)
            if (pending != null) process(c, JSONArray(pending), deliver = false)
            return "off"
        }

        private fun clear(c: Context, opened: String? = null) {
            prefs(c).edit().remove("windows").apply()
            alarms(c).cancel(trigger(c))
            if (opened != "task") notifications(c).cancel(ID)
            if (opened != "review") notifications(c).cancel(TASK_ID)
        }

        fun foreground(c: Context, intent: Intent): String? {
            val target = when {
                intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0 -> null
                intent.getBooleanExtra("openTask", false) -> "task"
                intent.getBooleanExtra("openReview", false) -> "review"
                else -> null
            }
            intent.removeExtra("openTask")
            intent.removeExtra("openReview")
            clear(c, target)
            return target
        }

        fun settings(c: Context): Intent {
            val manager = notifications(c)
            return if (manager.areNotificationsEnabled() && manager.getNotificationChannel(CHANNEL) != null)
                Intent(android.provider.Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                    .putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, c.packageName)
                    .putExtra(android.provider.Settings.EXTRA_CHANNEL_ID, CHANNEL)
            else Intent(android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, c.packageName)
        }

        fun arm(c: Context, windows: String) {
            process(c, JSONArray(windows), deliver = false)
        }

        // One reminder per outstanding plan. Opening the app consumes overdue
        // windows in SQLite and calculates the following occurrence.
        private fun process(c: Context, windows: JSONArray, deliver: Boolean) {
            if (!allowed(c)) {
                clear(c)
                return
            }
            val batch = reminderBatch(windows, System.currentTimeMillis(), deliver, status(c) == "on")
            prefs(c).edit().putString("windows", batch.remaining.toString()).apply()
            if (batch.remaining.length() == 0) {
                alarms(c).cancel(trigger(c))
            } else {
                alarms(c).setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, batch.next, trigger(c))
            }
            if (batch.reviewDue) post(c, false)
            if (batch.taskDue) post(c, true)
        }

        internal data class ReminderBatch(
            val remaining: JSONArray, val next: Long, val reviewDue: Boolean, val taskDue: Boolean
        )

        // Consume a simultaneous group once. Later groups reuse the notification
        // slot but must still be audible if the earlier notification is unread.
        internal fun reminderBatch(
            windows: JSONArray, now: Long, deliver: Boolean, reviewsEnabled: Boolean
        ): ReminderBatch {
            val remaining = JSONArray()
            var next = Long.MAX_VALUE
            var reviewDue = false
            var taskDue = false
            for (i in 0 until windows.length()) {
                val plan = windows.getJSONObject(i)
                val task = plan.optBoolean("task")
                if (!task && !reviewsEnabled) continue
                val at = Calendar.getInstance().apply { timeInMillis = maxOf(now, plan.getLong("due")) }
                val start = plan.getInt("start")
                val end = plan.getInt("end")
                val hour = at.get(Calendar.HOUR_OF_DAY)
                val quiet = if (start < end) hour in start until end
                    else start > end && (hour >= start || hour < end)
                if (quiet) {
                    if (hour >= start && start > end) at.add(Calendar.DAY_OF_MONTH, 1)
                    at.set(Calendar.HOUR_OF_DAY, end)
                    at.set(Calendar.MINUTE, 0)
                    at.set(Calendar.SECOND, 0)
                    at.set(Calendar.MILLISECOND, 0)
                }
                if (deliver && at.timeInMillis <= now) {
                    if (task) taskDue = true else reviewDue = true
                } else {
                    remaining.put(plan)
                    next = minOf(next, at.timeInMillis)
                }
            }
            return ReminderBatch(remaining, next, reviewDue, taskDue)
        }

        private fun post(c: Context, task: Boolean) {
            if (!allowed(c)) return
            val id = if (task) TASK_ID else ID
            val open = PendingIntent.getActivity(c, id, Intent(c, MainActivity::class.java)
                    .putExtra(if (task) "openTask" else "openReview", true)
                    .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            try {
                notifications(c).notify(id, Notification.Builder(c, CHANNEL)
                    .setSmallIcon(android.R.drawable.ic_popup_reminder)
                    .setContentTitle("天籁之声")
                    .setContentText(if (task) "有待办已到时间" else "有一份回顾等你查看")
                    .setVisibility(Notification.VISIBILITY_PRIVATE)
                    .setContentIntent(open)
                    .setAutoCancel(true)
                    .build())
            } catch (_: SecurityException) {
                // Notification permission can be revoked between the check and notify().
                if (!allowed(c)) clear(c)
            }
        }
    }
}
