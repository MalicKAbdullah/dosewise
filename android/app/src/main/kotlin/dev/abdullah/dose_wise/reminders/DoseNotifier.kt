package dev.abdullah.dose_wise.reminders

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.os.Build
import android.text.format.DateFormat
import dev.abdullah.dose_wise.R
import java.time.Instant
import java.time.temporal.ChronoUnit
import java.util.Date

/** Shows and clears dose reminders. */
class DoseNotifier(private val context: Context) {
    private val manager = context.getSystemService(NotificationManager::class.java)

    /** Whether a reminder posted now would be shown at all. */
    val isAllowed: Boolean
        get() {
            createChannel()
            val channelOn = Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
                manager.getNotificationChannel(CHANNEL).importance != NotificationManager.IMPORTANCE_NONE
            return manager.areNotificationsEnabled() && channelOn
        }

    /**
     * @param text null before the first unlock, when the medication's name cannot be read.
     * @param isExact false when Android may deliver this app's alarms late.
     */
    fun show(reminder: Reminder, text: ReminderText?, now: Instant, isExact: Boolean) {
        createChannel()
        val key = reminder.dose.key
        val builder = builder()
            .setContentTitle(text?.title ?: "A dose is due")
            .setContentText(listOfNotNull(lateness(reminder.at, now), text?.body ?: "Open DoseWise to see which one").joinToString(" · "))
            .setCategory(Notification.CATEGORY_REMINDER)
            .setWhen(reminder.at.toEpochMilli())
            .setShowWhen(true)
        if (!isExact) builder.setSubText("Can be late: allow exact alarms in DoseWise")
        if (text != null) {
            builder.addAction(action(key, DoseActions.TAKE, "Take"))
            builder.addAction(action(key, DoseActions.SKIP, "Skip"))
        }
        replacedBy(reminder.dose, showing()).forEach { dismiss(it.key) }
        manager.notify(key, DOSE_ID, builder.build())
    }

    /** Said out loud because the alternative is a medication reminder that just stops. */
    fun showStopped() {
        createChannel()
        manager.notify(
            STOPPED_ID,
            builder()
                .setContentTitle("Dose reminders have stopped")
                .setContentText("Open DoseWise to turn them back on.")
                .build(),
        )
    }

    fun dismiss(doseKey: String) = manager.cancel(doseKey, DOSE_ID)

    /** Clears reminders for doses that [isOpen] no longer holds for, and the "stopped" notice. */
    fun retain(isOpen: (Dose) -> Boolean) {
        manager.cancel(STOPPED_ID)
        showing().filterNot(isOpen).forEach { dismiss(it.key) }
    }

    private fun showing(): List<Dose> =
        manager.activeNotifications.filter { it.id == DOSE_ID && it.tag != null }.map { Dose.parse(it.tag) }

    /** "Was due 08:00", once the clock has moved past the minute the reminder was for. */
    private fun lateness(at: Instant, now: Instant): String? {
        if (at.truncatedTo(ChronoUnit.MINUTES) == now.truncatedTo(ChronoUnit.MINUTES)) return null
        val date = Date.from(at)
        val time = DateFormat.getTimeFormat(context).format(date)
        val sameDay = DateFormat.getDateFormat(context).run { format(date) == format(Date.from(now)) }
        return if (sameDay) "Was due $time" else "Was due ${DateFormat.getMediumDateFormat(context).format(date)}, $time"
    }

    private fun builder(): Notification.Builder {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context).setPriority(Notification.PRIORITY_HIGH).setDefaults(Notification.DEFAULT_ALL)
        }
        return builder
            .setSmallIcon(R.drawable.ic_stat_notify)
            .setColor(ACCENT)
            .setAutoCancel(true)
            .setContentIntent(
                PendingIntent.getActivity(
                    context,
                    0,
                    openAppIntent(context),
                    PendingIntent.FLAG_IMMUTABLE,
                ),
            )
    }

    private fun action(doseKey: String, outcome: String, label: String): Notification.Action {
        val builder = Notification.Action.Builder(null, label, DoseActions.pendingIntent(context, doseKey, outcome))
        // Marking a dose changes a medical record, so a locked phone asks for
        // its unlock first. Older versions reach that through the activity.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) builder.setAuthenticationRequired(true)
        return builder.build()
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL, "Dose reminders", NotificationManager.IMPORTANCE_HIGH)
                .apply { description = "When a scheduled dose is due" },
        )
    }

    companion object {
        const val CHANNEL = "dose_reminders"
        private const val DOSE_ID = 1
        private const val STOPPED_ID = 2

        // AppAccents.dosewise.light
        private const val ACCENT = 0xFF08805F.toInt()
    }
}
