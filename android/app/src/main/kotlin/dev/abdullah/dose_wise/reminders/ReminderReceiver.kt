package dev.abdullah.dose_wise.reminders

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Moves the reminder chain on: when its alarm fires, and whenever Android has
 * dropped the alarm or moved the clock under it (restart, app update, time or
 * time zone change, exact alarms allowed again). What happened does not
 * matter; the stored watermark says what is owed.
 */
class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = ReminderEngine(context).advance()
}
