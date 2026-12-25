package dev.abdullah.dose_wise.reminders

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import java.time.Instant

/**
 * The single pending wake-up.
 *
 * An alarm clock is the only alarm Android never moves: Doze, battery saver
 * and a "Restricted" battery setting all defer or ration the other kinds.
 */
class DoseAlarm(private val context: Context) {
    private val manager = context.getSystemService(AlarmManager::class.java)

    val isExact: Boolean
        get() = Build.VERSION.SDK_INT < Build.VERSION_CODES.S || manager.canScheduleExactAlarms()

    fun arm(at: Instant?) {
        manager.cancel(exact())
        manager.cancel(inexact())
        if (at == null) return
        val exactly = isExact
        if (exactly) {
            val openApp = PendingIntent.getActivity(
                context,
                0,
                openAppIntent(context),
                PendingIntent.FLAG_IMMUTABLE,
            )
            manager.setAlarmClock(AlarmManager.AlarmClockInfo(at.toEpochMilli(), openApp), exact())
        }
        if (!exactly || EXACT_CAN_BE_REVOKED) {
            // Revoking "Alarms & reminders" deletes exact alarms and stops the
            // app without telling it. Only an inexact alarm outlives that, and
            // its reminder says why it was late.
            manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at.toEpochMilli(), inexact())
        }
    }

    private fun exact() = wake(ACTION_EXACT)

    private fun inexact() = wake(ACTION_INEXACT)

    private fun wake(action: String) = PendingIntent.getBroadcast(
        context,
        0,
        Intent(context, ReminderReceiver::class.java).setAction(action),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    private companion object {
        const val ACTION_EXACT = "dev.abdullah.dose_wise.REMINDER_EXACT"
        const val ACTION_INEXACT = "dev.abdullah.dose_wise.REMINDER_INEXACT"

        // From Android 13 the app holds USE_EXACT_ALARM, which cannot be revoked.
        val EXACT_CAN_BE_REVOKED =
            Build.VERSION.SDK_INT in Build.VERSION_CODES.S..Build.VERSION_CODES.S_V2
    }
}
