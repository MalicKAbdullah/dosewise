package dev.abdullah.dose_wise.reminders

import java.time.DayOfWeek
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import org.json.JSONObject

/** One dose of a medication, named by the wall-clock time it is scheduled for. */
data class Dose(val medicationId: String, val scheduled: LocalDateTime) {
    /** Must equal Dart's `ScheduledDose.doseKey`: records are matched by it. */
    val key: String get() = "$medicationId|${keyTime.format(scheduled)}"

    companion object {
        private val keyTime = DateTimeFormatter.ofPattern("uuuu-MM-dd'T'HH:mm:ss.SSS")

        fun parse(key: String): Dose {
            val split = key.lastIndexOf('|')
            require(split > 0) { "Not a dose key" }
            return Dose(key.substring(0, split), LocalDateTime.parse(key.substring(split + 1)))
        }
    }
}

/** Which calendar days a medication falls on. Mirrors Dart's `Schedule.occursOn`. */
sealed interface Recurrence {
    data class Weekly(val days: Set<DayOfWeek>) : Recurrence
    data class EveryDays(val days: Long) : Recurrence
}

/** When one medication is due, without its name: this part is readable before first unlock. */
data class MedicationTiming(
    val id: String,
    val start: LocalDate,
    val end: LocalDate?,
    val recurrence: Recurrence,
    val times: List<LocalTime>,
) {
    /** The first dose day on or after [day], or null when the course is over. */
    fun nextDay(day: LocalDate): LocalDate? {
        val from = maxOf(day, start)
        val next = when (recurrence) {
            is Recurrence.Weekly -> DayOfWeek.entries.indices
                .map { from.plusDays(it.toLong()) }
                .firstOrNull { it.dayOfWeek in recurrence.days }
            is Recurrence.EveryDays -> {
                val into = ChronoUnit.DAYS.between(start, from) % recurrence.days
                if (into == 0L) from else from.plusDays(recurrence.days - into)
            }
        }
        return next?.takeIf { end == null || it <= end }
    }
}

/**
 * Every reminder there will ever be, as rules rather than a list of dates: it
 * does not run out, so nothing has to refill it.
 *
 * @property snoozes dose key to the wall-clock time the dose was pushed back to.
 * @property acted keys of doses already taken or skipped.
 */
data class ReminderPlan(
    val medications: List<MedicationTiming>,
    val snoozes: Map<Dose, LocalDateTime>,
    val acted: Set<String>,
) {
    companion object {
        fun parse(json: String): ReminderPlan {
            val root = JSONObject(json)
            val medications = root.getJSONArray("medications")
            val snoozes = root.getJSONObject("snoozes")
            val acted = root.getJSONArray("acted")
            return ReminderPlan(
                medications = List(medications.length()) { timing(medications.getJSONObject(it)) },
                snoozes = snoozes.keys().asSequence().associate {
                    Dose.parse(it) to LocalDateTime.parse(snoozes.getString(it))
                },
                acted = List(acted.length(), acted::getString).toSet(),
            )
        }

        private fun timing(json: JSONObject): MedicationTiming {
            val schedule = json.getJSONObject("schedule")
            val times = schedule.getJSONArray("times")
            return MedicationTiming(
                id = json.getString("id"),
                start = date(json.getString("startDate")),
                end = if (json.has("endDate")) date(json.getString("endDate")) else null,
                recurrence = when (val type = schedule.getString("type")) {
                    "weekly" -> {
                        val days = schedule.getJSONArray("weekdays")
                        Recurrence.Weekly(List(days.length()) { DayOfWeek.of(days.getInt(it)) }.toSet())
                    }
                    "interval" -> Recurrence.EveryDays(schedule.getLong("intervalDays"))
                    else -> throw IllegalArgumentException("Schedule type $type has no reminders")
                },
                times = List(times.length()) { LocalTime.parse(times.getString(it)) },
            )
        }

        private fun date(iso: String): LocalDate = LocalDateTime.parse(iso).toLocalDate()
    }
}
