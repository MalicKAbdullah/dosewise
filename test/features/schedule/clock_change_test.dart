import 'package:dose_wise/src/core/data/app_data.dart';
import 'package:dose_wise/src/core/utils/formatters.dart';
import 'package:dose_wise/src/features/medications/models/medication.dart';
import 'package:dose_wise/src/features/medications/models/schedule.dart';
import 'package:dose_wise/src/features/reminders/models/reminder_plan.dart';
import 'package:dose_wise/src/features/reminders/services/local_notification_reminder_service.dart';
import 'package:dose_wise/src/features/schedule/services/dose_scheduler.dart';
import 'package:dose_wise/src/features/stats/services/adherence_calculator.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fakes/fake_notifications_plugin.dart';
import '../../support/time_zone.dart';

/// New York: 2:00 to 3:00 does not happen on 8 March 2026, and 1:00 to 2:00
/// happens twice on 1 November.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTimeZone('America/New_York');

  Medication med(List<(int, int)> times) => Medication(
        id: 'm',
        name: 'M',
        dosage: '1',
        form: MedicationForm.tablet,
        colorValue: 0,
        startDate: DateTime(2026, 1, 1),
        schedule: Schedule.weekly(
          times: [for (final (h, m) in times) DoseTime(hour: h, minute: m)],
          weekdays: const {1, 2, 3, 4, 5, 6, 7},
        ),
      );

  List<DateTime> dosesOn(DateTime day, List<(int, int)> times) => [
        for (final dose in const DoseScheduler()
            .forDay(medications: [med(times)], day: day))
          dose.time,
      ];

  test('the 23 hour day holds its own doses and none of the next', () {
    expect(
      dosesOn(DateTime(2026, 3, 8), [(0, 30), (2, 30), (23, 30)]),
      [
        DateTime(2026, 3, 8, 0, 30),
        // 2:30 is skipped by the clock, so it is due an hour on.
        DateTime(2026, 3, 8, 3, 30),
        DateTime(2026, 3, 8, 23, 30),
      ],
    );
  });

  test('the 25 hour day keeps its last dose, and the repeated hour rings once',
      () {
    final day = DateTime(2026, 11, 1);
    final expected = [
      DateTime(2026, 11, 1, 0, 30),
      DateTime(2026, 11, 1, 1, 30),
      DateTime(2026, 11, 1, 23, 30),
    ];
    expect(dosesOn(day, [(0, 30), (1, 30), (23, 30)]), expected);

    final plan = ReminderPlan.of(
      AppData(
        medications: [
          med([(0, 30), (1, 30), (23, 30)]),
        ],
      ),
      now: day,
    );
    expect(
      [for (final r in plan.between(day, DateTime(2026, 11, 2))) r.dose.time],
      expected,
    );
  });

  test('adherence counts every dose of a clock change day', () {
    final month = const AdherenceCalculator().forMonth(
      medications: [
        med([(0, 30), (23, 30)]),
      ],
      records: const [],
      month: DateTime(2026, 11),
      now: DateTime(2026, 12),
    );

    expect(month.map((d) => d.scheduled).toSet(), {2});
  });

  test('the day before the short day is still yesterday', () {
    expect(
      formatDay(DateTime(2026, 3, 8), now: DateTime(2026, 3, 9, 12)),
      'Yesterday',
    );
  });

  test('iOS schedules a whole week across the long day', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('flutter_timezone'),
      (_) async => 'America/New_York',
    );
    final plugin = FakeNotificationsPlugin();
    final now = DateTime(2026, 10, 28, 8, 30);

    await LocalNotificationReminderService(plugin: plugin, clock: () => now)
        .sync(
      ReminderPlan.of(
        AppData(
          medications: [
            med([(8, 0)]),
          ],
        ),
        now: now,
      ),
    );

    expect(plugin.scheduled, hasLength(7));
  });
}
