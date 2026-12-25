import 'dart:convert';
import 'dart:io';

import 'package:dose_wise/src/core/data/app_data.dart';
import 'package:dose_wise/src/features/medications/models/medication.dart';
import 'package:dose_wise/src/features/medications/models/schedule.dart';
import 'package:dose_wise/src/features/reminders/models/reminder_plan.dart';
import 'package:dose_wise/src/features/schedule/services/dose_scheduler.dart';
import 'package:flutter_test/flutter_test.dart';

/// The native reminder chain works out dose times on its own while the app is
/// closed. `ReminderChainTest.kt` reads the same file, so the two cannot drift
/// apart, and the medication JSON in it is what the app really sends.
void main() {
  final file = File('test/fixtures/schedule_parity.json').readAsStringSync();
  final cases = (jsonDecode(file) as Map<String, dynamic>)['cases'] as List;

  for (final entry in cases.cast<Map<String, dynamic>>()) {
    test(entry['name'], () {
      final json = entry['medication'] as Map<String, dynamic>;
      final medication = Medication(
        id: json['id'] as String,
        name: 'Metformin',
        dosage: '500 mg',
        form: MedicationForm.tablet,
        colorValue: 0,
        startDate: DateTime.parse(json['startDate'] as String),
        endDate: json['endDate'] == null
            ? null
            : DateTime.parse(json['endDate'] as String),
        schedule: Schedule.fromJson(json['schedule'] as Map<String, dynamic>),
      );
      final after = DateTime.parse(entry['after'] as String);
      final doses = const DoseScheduler()
          .generate(
            medications: [medication],
            rangeStart: after,
            rangeEnd: DateTime.parse(entry['until'] as String),
          )
          .where((d) => d.time.isAfter(after))
          .map((d) => d.time.toIso8601String());
      expect(doses, entry['doses']);

      final sent = (jsonDecode(
        ReminderPlan.of(AppData(medications: [medication]), now: after)
            .timingJson(),
      ) as Map<String, dynamic>)['medications'] as List;
      final times = ((json['schedule'] as Map)['times'] as List)..sort();
      expect(sent.single, {
        ...json,
        'schedule': {...json['schedule'] as Map, 'times': times},
      });
    });
  }
}
