package dev.abdullah.dose_wise.reminders

import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.ZonedDateTime

/** A dose and the moment to remind about it (its own time, or a snooze's). */
data class Reminder(val dose: Dose, val at: Instant)

/**
 * How far reminders have been delivered.
 *
 * Doses are wall-clock times, so the zone is part of the mark: after flying
 * east, a dose whose local time was jumped over is still owed; after flying
 * west, one whose local time comes round again is due again.
 */
data class Watermark(val at: Instant, val zone: ZoneId) {
    /** Where delivery resumes at [now] in [zone]. Never later than [now]. */
    fun resume(now: Instant, zone: ZoneId): Instant {
        val mark = if (zone == this.zone) at else at.atZone(this.zone).withZoneSameLocal(zone).toInstant()
        return minOf(mark, now)
    }

    override fun toString(): String = at.atZone(zone).toString()

    companion object {
        fun parse(text: String): Watermark = ZonedDateTime.parse(text).let { Watermark(it.toInstant(), it.zone) }
    }
}

/**
 * The doses among [showing] whose reminder gives way to the one for [dose].
 *
 * One reminder per medication: a stack of them reads as several tablets to
 * take now, and Android drops an app's notifications once 50 are showing.
 */
fun replacedBy(dose: Dose, showing: List<Dose>): List<Dose> =
    showing.filter { it.medicationId == dose.medicationId && it != dose }

/** What to do now ([due]), when to wake next ([next]) and the new [mark]. */
data class Step(val due: List<Reminder>, val next: Instant?, val mark: Watermark)

/**
 * The reminder chain: each event (an alarm, a boot, a clock or zone change, a
 * new plan) delivers what is due and names the one next moment to wake up.
 * Pure, so the whole schedule can be tested without a device.
 */
class ReminderChain(private val plan: ReminderPlan, private val zone: ZoneId) {
    /**
     * @param mark null before the first plan has been in force: nothing is owed.
     * @param acted doses acted on from a notification that the plan does not know about yet.
     */
    fun advance(mark: Watermark?, now: Instant, acted: Set<String>): Step {
        val from = mark?.resume(now, zone) ?: now
        val done = plan.acted + acted
        val snoozed = plan.snoozes
            .filterKeys { it.key !in done }
            .map { (dose, until) -> Reminder(dose, instant(until)) }

        val due = plan.medications.mapNotNull { medication ->
            // Several doses can be owed when the phone was off. Only the latest
            // one can still be taken; the app's log shows the ones before it.
            open(medication, from, done).takeWhile { it.at <= now }.lastOrNull()
        } + snoozed.filter { it.at > from && it.at <= now }

        val next = plan.medications.mapNotNull { open(it, now, done).firstOrNull()?.at } +
            snoozed.map { it.at }.filter { it > now }

        return Step(due.sortedBy { it.at }, next.minOrNull(), Watermark(now, zone))
    }

    /** Whether a reminder already showing for [dose] still asks for something at [now]. */
    fun isOpen(dose: Dose, now: Instant, acted: Set<String>): Boolean =
        plan.medications.any { it.id == dose.medicationId } &&
            dose.key !in plan.acted + acted &&
            plan.snoozes[dose].let { it == null || instant(it) <= now }

    private fun open(medication: MedicationTiming, after: Instant, done: Set<String>): Sequence<Reminder> =
        occurrences(medication, after).filter { it.dose.key !in done && it.dose !in plan.snoozes }

    /** Doses of [medication] strictly after [after], soonest first, without end unless the course ends. */
    fun occurrences(medication: MedicationTiming, after: Instant): Sequence<Reminder> {
        if (medication.times.isEmpty()) return emptySequence()
        return generateSequence(medication.nextDay(after.atZone(zone).toLocalDate())) {
            medication.nextDay(it.plusDays(1))
        }.flatMap { day ->
            // A time skipped by daylight saving moves past the gap, so a day's
            // doses are ordered by moment and named by the time they land on.
            medication.times
                .map { day.atTime(it).atZone(zone) }
                .map { Reminder(Dose(medication.id, it.toLocalDateTime()), it.toInstant()) }
                .sortedBy { it.at }
        }.filter { it.at > after }
    }

    private fun instant(local: LocalDateTime): Instant = local.atZone(zone).toInstant()
}
