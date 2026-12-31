import 'dart:convert';

import 'package:dose_wise/src/core/data/app_data.dart';
import 'package:dose_wise/src/features/dose_log/models/dose_record.dart';
import 'package:dose_wise/src/features/medications/models/medication.dart';
import 'package:dose_wise/src/features/medications/models/schedule.dart';
import 'package:dose_wise/src/features/profiles/models/profile.dart';
import 'package:dose_wise/src/features/reminders/models/reminder_plan.dart';
import 'package:dose_wise/src/features/schedule/models/scheduled_dose.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 7, 3, 9);

  Medication med(
    String id, {
    bool reminders = true,
    bool archived = false,
    String profileId = Profile.defaultId,
    Schedule schedule = const Schedule.weekly(
      times: [DoseTime(hour: 8, minute: 0), DoseTime(hour: 20, minute: 0)],
      weekdays: {1, 2, 3, 4, 5, 6, 7},
    ),
  }) =>
      Medication(
        id: id,
        name: 'Med $id',
        dosage: '500 mg',
        form: MedicationForm.tablet,
        colorValue: 0,
        startDate: DateTime(2026, 6, 1),
        schedule: schedule,
        remindersEnabled: reminders,
        archived: archived,
        profileId: profileId,
      );

  DoseRecord taken(String medicationId, DateTime at) => DoseRecord(
        id: '$medicationId$at',
        medicationId: medicationId,
        scheduledTime: at,
        outcome: DoseOutcome.taken,
        recordedAt: at,
      );

  List<ReminderRequest> nextDay(AppData data, {DateTime? from}) =>
      ReminderPlan.of(data, now: from ?? now).between(
        from ?? now,
        (from ?? now).add(const Duration(hours: 24)),
      );

  test('only scheduled medications with reminders on are reminded', () {
    final requests = nextDay(
      AppData(
        medications: [
          med('on'),
          med('muted', reminders: false),
          med('archived', archived: true),
          med('prn', schedule: const Schedule.asNeeded()),
        ],
      ),
    );

    expect(requests.map((r) => r.dose.medicationId).toSet(), {'on'});
  });

  test('every profile is reminded, and named once there are two', () {
    const amma = Profile(id: 'amma', name: 'Amma', colorValue: 0);
    final requests = nextDay(
      AppData(
        profiles: [Profile.defaults(), amma],
        medications: [med('a'), med('b', profileId: 'amma')],
      ),
    );

    expect(
      requests.map((r) => r.text.title).toSet(),
      {'Me — Med a', 'Amma — Med b'},
    );
  });

  test('a dose already taken does not ring when the clock goes back', () {
    final evening = DateTime(2026, 7, 3, 20);
    final data = AppData(
      medications: [med('a')],
      records: [taken('a', evening)],
    );
    // Flying west: the wall clock is behind the dose again.
    final requests = nextDay(data, from: DateTime(2026, 7, 3, 12));

    expect(requests.map((r) => r.at), [DateTime(2026, 7, 4, 8)]);
  });

  test('a snooze replaces its dose and is dropped once the dose is taken', () {
    final dose =
        ScheduledDose(medicationId: 'a', time: DateTime(2026, 7, 3, 8));
    final until = DateTime(2026, 7, 3, 9, 30);
    final snoozed = AppData(
      medications: [med('a')],
      snoozes: {dose.key: until},
    );

    expect(nextDay(snoozed).first.at, until);
    expect(nextDay(snoozed).first.dose, dose);

    final done = snoozed.copyWith(records: [taken('a', dose.time)]);
    expect(nextDay(done).map((r) => r.at), isNot(contains(until)));
    final sent = jsonDecode(ReminderPlan.of(done, now: now).timingJson())
        as Map<String, dynamic>;
    expect(sent['snoozes'], isEmpty);
    expect(sent['acted'], [dose.key]);
  });

  test('each dose keeps its own notification id', () {
    final requests = nextDay(AppData(medications: [med('a'), med('b')]));
    final again = nextDay(AppData(medications: [med('a'), med('b')]));

    expect(requests.map((r) => r.notificationId).toSet(), hasLength(4));
    expect(
      again.map((r) => r.notificationId),
      requests.map((r) => r.notificationId),
    );
  });
}
