package app.yanzhen.tianlai

import java.time.LocalDateTime
import java.time.ZoneId
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ReviewReminderTest {
    private fun at(day: Int, hour: Int) = LocalDateTime.of(2027, 1, day, hour, 0)
        .atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()

    private fun window(due: Long, task: Boolean = true) = JSONObject()
        .put("due", due).put("start", 22).put("end", 9).put("task", task)

    @Test
    fun simultaneousTasksAlertOnceAndTheNextGroupStillAlerts() {
        val windows = JSONArray().put(window(at(1, 10))).put(window(at(1, 10)))
            .put(window(at(1, 15)))
        val first = ReviewReminder.reminderBatch(windows, at(1, 10), true, false)
        assertTrue(first.taskDue)
        assertFalse(first.reviewDue)
        assertEquals(1, first.remaining.length())
        assertEquals(at(1, 15), first.next)

        // Re-read exactly what the receiver persists across a process restart.
        val saved = JSONArray(first.remaining.toString())
        val reboot = ReviewReminder.reminderBatch(saved, at(1, 11), true, false)
        assertFalse(reboot.taskDue)
        assertEquals(at(1, 15), reboot.next)
        val second = ReviewReminder.reminderBatch(reboot.remaining, at(1, 15), true, false)
        assertTrue(second.taskDue)
        assertEquals(0, second.remaining.length())
        assertFalse(ReviewReminder.reminderBatch(second.remaining, at(1, 15), true, false).taskDue)
    }

    @Test
    fun quietHoursSurviveRebootAndDisablingReviewsKeepsIndependentTasks() {
        val windows = JSONArray().put(window(at(1, 23))).put(window(at(1, 23), task = false))
        val armed = ReviewReminder.reminderBatch(windows, at(1, 20), false, true)
        assertEquals(at(2, 9), armed.next)
        val reboot = ReviewReminder.reminderBatch(JSONArray(armed.remaining.toString()), at(2, 7), true, true)
        assertFalse(reboot.taskDue || reboot.reviewDue)
        assertEquals(at(2, 9), reboot.next)
        val disabled = ReviewReminder.reminderBatch(reboot.remaining, at(2, 8), false, false)
        assertEquals(1, disabled.remaining.length())
        val morning = ReviewReminder.reminderBatch(disabled.remaining, at(2, 9), true, true)
        assertTrue(morning.taskDue)
        assertFalse(morning.reviewDue)
        assertEquals(0, morning.remaining.length())
    }
}
