package dev.abdullah.dose_wise.reminders

import android.content.Context
import android.content.Intent
import java.time.Clock
import java.time.ZoneId

/**
 * Runs the reminder chain against the phone. Receivers and the app's channel
 * run on different threads of one process, so every step holds one lock.
 */
class ReminderEngine(
    private val context: Context,
    private val clock: Clock = Clock.systemUTC(),
) {
    private val store = ReminderStore(context)
    private val alarm = DoseAlarm(context)
    private val notifier = DoseNotifier(context)

    /** Delivers what is due under the stored plan and arms the next alarm. */
    fun advance() = synchronized(LOCK) { deliver(::showStopped) }

    /**
     * Puts a new plan in force. The old one is settled first, so a dose that
     * falls due at this very moment is not lost between the two, and a dose
     * time that was already past when it was added does not go off.
     */
    fun replacePlan(timing: String, names: String) = synchronized(LOCK) {
        deliver(whenUnreadable = {})
        val now = clock.instant()
        val zone = ZoneId.systemDefault()
        store.writePlan(timing, names)
        store.writeMark(Watermark(now, zone))
        val plan = ReminderPlan.parse(timing)
        val chain = ReminderChain(plan, zone)
        val acted = actedKeys()
        notifier.retain { chain.isOpen(it, now, acted) }
        alarm.arm(chain.advance(Watermark(now, zone), now, acted).next)
    }

    fun clear() = synchronized(LOCK) {
        alarm.arm(null)
        store.clearPlan()
        notifier.retain { false }
    }

    /** Keeps a tapped Take or Skip until the app writes it into the vault. */
    fun act(doseKey: String, outcome: String) = synchronized(LOCK) {
        store.writeActions(store.readActions() + DoseAction(doseKey, outcome, clock.instant()))
        notifier.dismiss(doseKey)
        context.sendBroadcast(Intent(ACTION_RECORDED).setPackage(context.packageName))
    }

    fun pendingActions(): List<DoseAction> = synchronized(LOCK) { store.readActions() }

    /** Drops [saved] now that the vault holds them; later taps stay. */
    fun acknowledge(saved: List<DoseAction>) = synchronized(LOCK) {
        store.writeActions(store.readActions() - saved.toSet())
    }

    private fun deliver(whenUnreadable: () -> Unit) {
        val plan = when (val timing = store.readTiming()) {
            is Sealed.Content -> ReminderPlan.parse(timing.text)
            Sealed.Absent -> return
            Sealed.Unreadable -> return whenUnreadable()
        }
        val now = clock.instant()
        val step = ReminderChain(plan, ZoneId.systemDefault()).advance(store.readMark(), now, actedKeys())
        // Armed before anything is shown, and marked after: if showing fails,
        // the chain goes on and the next step delivers these doses again.
        alarm.arm(step.next)
        if (step.due.isNotEmpty()) {
            val names = store.readNames()
            step.due.forEach { notifier.show(it, names?.get(it.dose.medicationId), now, alarm.isExact) }
        }
        store.writeMark(step.mark)
    }

    private fun showStopped() = notifier.showStopped()

    private fun actedKeys(): Set<String> = store.readActions().map { it.doseKey }.toSet()

    companion object {
        /** Sent inside the app when a tap was recorded, so an open screen can take it in. */
        const val ACTION_RECORDED = "dev.abdullah.dose_wise.DOSE_ACTION_RECORDED"
        private val LOCK = Any()
    }
}
