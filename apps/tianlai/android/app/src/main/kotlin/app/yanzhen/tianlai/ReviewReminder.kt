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
        private fun prefs(c: Context) = c.getSharedPreferences(CHANNEL, Context.MODE_PRIVATE)
        private fun notifications(c: Context) = c.getSystemService(NotificationManager::class.java)
        private fun alarms(c: Context) = c.getSystemService(AlarmManager::class.java)
        private fun trigger(c: Context) = PendingIntent.getBroadcast(
            c, ID, Intent(c, ReviewReminder::class.java), PendingIntent.FLAG_IMMUTABLE
        )

        private fun allowed(c: Context): Boolean {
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
            clear(c)
            return "off"
        }

        fun clear(c: Context) {
            prefs(c).edit().remove("windows").apply()
            alarms(c).cancel(trigger(c))
            notifications(c).cancel(ID)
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
            val now = System.currentTimeMillis()
            val remaining = JSONArray()
            var next = Long.MAX_VALUE
            var due = false
            var taskDue = false
            val reviewsEnabled = status(c) == "on"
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
                    due = true
                    taskDue = taskDue || task
                } else {
                    remaining.put(plan.put("due", at.timeInMillis))
                    next = minOf(next, at.timeInMillis)
                }
            }
            prefs(c).edit().putString("windows", remaining.toString()).apply()
            if (remaining.length() == 0) {
                alarms(c).cancel(trigger(c))
            } else {
                alarms(c).setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, trigger(c))
            }
            if (due && allowed(c)) {
                val open = PendingIntent.getActivity(c, ID, Intent(c, MainActivity::class.java)
                    .putExtra("openReview", true)
                    .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
                    PendingIntent.FLAG_IMMUTABLE)
                notifications(c).notify(ID, Notification.Builder(c, CHANNEL)
                    .setSmallIcon(android.R.drawable.ic_popup_reminder)
                    .setContentTitle("天籁之声")
                    .setContentText(if (taskDue) "有待办已到时间" else "有一份回顾等你查看")
                    .setVisibility(Notification.VISIBILITY_PRIVATE)
                    .setContentIntent(open)
                    .setOnlyAlertOnce(true)
                    .setAutoCancel(true)
                    .build())
            }
        }
    }
}
