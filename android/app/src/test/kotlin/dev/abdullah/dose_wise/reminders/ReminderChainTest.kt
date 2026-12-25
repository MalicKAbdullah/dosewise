package dev.abdullah.dose_wise.reminders

import java.io.File
import java.time.DayOfWeek
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.ZoneId
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ReminderChainTest {
    private val karachi = ZoneId.of("Asia/Karachi")
    private val london = ZoneId.of("Europe/London")
    private val newYork = ZoneId.of("America/New_York")

    private fun daily(id: String, vararg times: String) = MedicationTiming(
        id = id,
        start = LocalDate.of(2026, 1, 1),
        end = null,
        recurrence = Recurrence.Weekly(DayOfWeek.entries.toSet()),
        times = times.map(LocalTime::parse),
    )

    private fun plan(
        vararg medications: MedicationTiming,
        snoozes: Map<Dose, LocalDateTime> = emptyMap(),
        acted: Set<String> = emptySet(),
    ) = ReminderPlan(medications.toList(), snoozes, acted)

    private fun dose(id: String, at: String) = Dose(id, LocalDateTime.parse(at))

    private fun ZoneId.at(local: String): Instant = LocalDateTime.parse(local).atZone(this).toInstant()

    private fun Step.keys() = due.map { it.dose.key }

    /** Runs the chain the way the phone does: each wake-up only knows the last mark. */
    private fun wakeUps(plan: ReminderPlan, zone: ZoneId, start: Instant): Sequence<Step> =
        generateSequence(ReminderChain(plan, zone).advance(null, start, emptySet())) { step ->
            step.next?.let { ReminderChain(plan, zone).advance(step.mark, it, emptySet()) }
        }

    @Test
    fun `reminds for a year without a new plan`() {
        val steps = wakeUps(plan(daily("m", "08:00", "20:00")), karachi, karachi.at("2026-03-01T12:00")).drop(1)
        val year = steps.take(730).toList()
        assertTrue(year.all { it.due.size == 1 })
        assertEquals("m|2026-03-01T20:00:00.000", year.first().keys().single())
        assertEquals("m|2027-03-01T08:00:00.000", year.last().keys().single())
    }

    @Test
    fun `delivers every dose of a busy day, at its own minute`() {
        val medications = (0 until 100).map { daily("m$it", "%02d:%02d".format(it / 60, it % 60)) }
        val start = karachi.at("2026-03-01T23:59")
        val steps = wakeUps(plan(*medications.toTypedArray()), karachi, start).drop(1).take(100).toList()
        assertEquals((0 until 100).map { "m$it" }, steps.map { it.due.single().dose.medicationId })
        steps.forEach { assertEquals(it.due.single().at, it.mark.at) }
    }

    @Test
    fun `medications due together all ring together`() {
        val step = ReminderChain(plan(daily("a", "08:00"), daily("b", "08:00")), karachi)
            .advance(Watermark(karachi.at("2026-03-01T07:00"), karachi), karachi.at("2026-03-01T08:00"), emptySet())
        assertEquals(listOf("a", "b"), step.due.map { it.dose.medicationId })
    }

    @Test
    fun `a first plan owes nothing from before it`() {
        val step = ReminderChain(plan(daily("m", "08:00")), karachi)
            .advance(null, karachi.at("2026-03-01T10:00"), emptySet())
        assertTrue(step.due.isEmpty())
        assertEquals(karachi.at("2026-03-02T08:00"), step.next)
    }

    @Test
    fun `after days switched off, only the latest dose of each medication is owed`() {
        val step = ReminderChain(plan(daily("a", "08:00", "20:00"), daily("b", "09:00")), karachi)
            .advance(Watermark(karachi.at("2026-03-01T12:00"), karachi), karachi.at("2026-03-04T08:30"), emptySet())
        assertEquals(listOf("b|2026-03-03T09:00:00.000", "a|2026-03-04T08:00:00.000"), step.keys())
        assertEquals(karachi.at("2026-03-04T09:00"), step.next)
    }

    @Test
    fun `flying east past a dose time still reminds`() {
        // 07:00 in London is 12:00 in Karachi: 08:00 never came round locally.
        val step = ReminderChain(plan(daily("m", "08:00")), karachi)
            .advance(Watermark(london.at("2026-01-15T06:00"), london), london.at("2026-01-15T07:00"), emptySet())
        assertEquals(listOf("m|2026-01-15T08:00:00.000"), step.keys())
    }

    @Test
    fun `flying west does not ask again for a dose already taken`() {
        val taken = dose("m", "2026-01-15T08:00")
        // 10:00 in Karachi is 05:00 in London.
        val now = karachi.at("2026-01-15T10:00")
        val mark = Watermark(now, karachi)
        val untaken = ReminderChain(plan(daily("m", "08:00")), london).advance(mark, now, emptySet())
        assertEquals(london.at("2026-01-15T08:00"), untaken.next)
        val step = ReminderChain(plan(daily("m", "08:00"), acted = setOf(taken.key)), london).advance(mark, now, emptySet())
        assertTrue(step.due.isEmpty())
        assertEquals(london.at("2026-01-16T08:00"), step.next)
    }

    @Test
    fun `setting the clock back brings the next dose back`() {
        val step = ReminderChain(plan(daily("m", "08:00")), karachi)
            .advance(Watermark(karachi.at("2026-03-20T12:00"), karachi), karachi.at("2026-03-01T07:00"), emptySet())
        assertTrue(step.due.isEmpty())
        assertEquals(karachi.at("2026-03-01T08:00"), step.next)
    }

    @Test
    fun `daylight saving keeps the wall-clock time and never repeats a dose`() {
        val steps = wakeUps(plan(daily("m", "08:00")), newYork, newYork.at("2026-03-07T12:00")).drop(1).take(2).toList()
        // Clocks go forward on 8 March 2026: the next 08:00 is only 23 hours on.
        assertEquals(newYork.at("2026-03-08T08:00"), steps[0].mark.at)
        assertEquals(Duration.ofHours(24), Duration.between(steps[0].mark.at, steps[1].mark.at))

        // Clocks go back on 1 November 2026: 01:30 happens twice.
        val twice = wakeUps(plan(daily("m", "01:30")), newYork, newYork.at("2026-10-31T12:00")).drop(1).take(2).toList()
        assertEquals(listOf("m|2026-11-01T01:30:00.000", "m|2026-11-02T01:30:00.000"), twice.flatMap { it.keys() })

        // 02:30 does not exist on 8 March; the dose lands after the gap.
        val gap = wakeUps(plan(daily("m", "02:30")), newYork, newYork.at("2026-03-07T12:00")).drop(1).first()
        assertEquals(listOf("m|2026-03-08T03:30:00.000"), gap.keys())
    }

    @Test
    fun `a snoozed dose rings at the snoozed time, once, under its own name`() {
        val late = dose("m", "2026-03-01T08:00")
        val snoozed = plan(daily("m", "08:00"), snoozes = mapOf(late to LocalDateTime.parse("2026-03-01T08:35:12.345678")))
        val first = ReminderChain(snoozed, karachi).advance(null, karachi.at("2026-03-01T08:20:12"), emptySet())
        assertEquals(karachi.at("2026-03-01T08:35:12.345678"), first.next)
        val second = ReminderChain(snoozed, karachi).advance(first.mark, first.next!!, emptySet())
        assertEquals(listOf(late.key), second.keys())
        assertEquals(karachi.at("2026-03-02T08:00"), second.next)
    }

    @Test
    fun `snoozing ahead of the dose time moves the reminder`() {
        val early = dose("m", "2026-03-01T08:00")
        val step = ReminderChain(
            plan(daily("m", "08:00"), snoozes = mapOf(early to LocalDateTime.parse("2026-03-01T08:05"))),
            karachi,
        ).advance(null, karachi.at("2026-03-01T07:50"), emptySet())
        assertEquals(karachi.at("2026-03-01T08:05"), step.next)
    }

    @Test
    fun `a dose acted on ahead of time does not ring`() {
        val key = dose("m", "2026-03-01T08:00").key
        val chain = ReminderChain(plan(daily("m", "08:00")), karachi)
        assertEquals(karachi.at("2026-03-02T08:00"), chain.advance(null, karachi.at("2026-03-01T07:40"), setOf(key)).next)
    }

    @Test
    fun `a finished course ends the chain`() {
        val course = daily("m", "08:00").copy(end = LocalDate.of(2026, 3, 1))
        val step = ReminderChain(plan(course), karachi).advance(null, karachi.at("2026-03-01T09:00"), emptySet())
        assertNull(step.next)
    }

    @Test
    fun `a shown reminder closes when its dose is done, snoozed or gone`() {
        val shown = dose("m", "2026-03-01T08:00")
        val now = karachi.at("2026-03-01T08:10")
        assertTrue(ReminderChain(plan(daily("m", "08:00")), karachi).isOpen(shown, now, emptySet()))
        assertFalse(ReminderChain(plan(daily("m", "08:00")), karachi).isOpen(shown, now, setOf(shown.key)))
        assertFalse(ReminderChain(plan(daily("n", "08:00")), karachi).isOpen(shown, now, emptySet()))
        val snoozed = plan(daily("m", "08:00"), snoozes = mapOf(shown to LocalDateTime.parse("2026-03-01T08:25")))
        assertFalse(ReminderChain(snoozed, karachi).isOpen(shown, now, emptySet()))
        assertTrue(ReminderChain(snoozed, karachi).isOpen(shown, karachi.at("2026-03-01T08:25"), emptySet()))
    }

    @Test
    fun `a reminder replaces the one before it for the same medication only`() {
        fun dose(id: String, at: String) = Dose(id, LocalDateTime.parse(at))
        val yesterday = dose("m", "2026-03-01T08:00")
        val today = dose("m", "2026-03-02T08:00")
        val other = dose("n", "2026-03-01T08:00")
        assertEquals(listOf(yesterday), replacedBy(today, listOf(yesterday, other, today)))
    }

    @Test
    fun `the watermark survives being written down`() {
        val mark = Watermark(Instant.parse("2026-11-01T06:30:00.123Z"), newYork)
        assertEquals(mark, Watermark.parse(mark.toString()))
    }

    /** test/features/schedule/schedule_parity_test.dart holds the Dart schedule engine to the same file. */
    @Test
    fun `agrees with the app's own schedule`() {
        val cases = JSONObject(File("../../test/fixtures/schedule_parity.json").readText()).getJSONArray("cases")
        for (i in 0 until cases.length()) {
            val case = cases.getJSONObject(i)
            val plan = ReminderPlan.parse(
                JSONObject()
                    .put("medications", JSONArray().put(case.getJSONObject("medication")))
                    .put("snoozes", JSONObject())
                    .put("acted", JSONArray())
                    .toString(),
            )
            val until = karachi.at(case.getString("until"))
            val doses = ReminderChain(plan, karachi)
                .occurrences(plan.medications.single(), karachi.at(case.getString("after")))
                .takeWhile { it.at <= until }
                .map { it.dose.key }
                .toList()
            val expected = case.getJSONArray("doses").let { times -> List(times.length()) { "m|${times.getString(it)}" } }
            assertEquals(case.getString("name"), expected, doses)
        }
    }
}
