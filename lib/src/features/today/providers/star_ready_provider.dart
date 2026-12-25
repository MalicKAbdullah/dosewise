import 'package:dose_wise/src/core/providers/app_data_provider.dart';
import 'package:dose_wise/src/core/providers/app_providers.dart';
import 'package:dose_wise/src/features/reminders/providers/reminder_issues_provider.dart';
import 'package:dose_wise/src/features/today/providers/today_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether DoseWise is in real use and nothing waits for the user: doses have
/// been recorded on more than one day, no dose of any profile is due or late,
/// and no reminder, supply or update banner shows. False while any of that is
/// still being read.
final starReadyProvider = Provider.autoDispose<bool>((ref) {
  final data = ref.watch(appDataProvider).valueOrNull;
  final issues = ref.watch(reminderIssuesProvider);
  final lowStock = ref.watch(lowStockMedicationsProvider);
  final update = ref.watch(updateCheckProvider);
  final updateDismissed = ref.watch(updateDismissedProvider);
  ref.watch(todayTickProvider); // A dose becomes due as time passes.
  final now = ref.watch(clockProvider)();
  if (data == null) return false;

  final daysRecorded = {
    for (final record in data.records)
      DateTime(
        record.recordedAt.year,
        record.recordedAt.month,
        record.recordedAt.day,
      ),
  };
  final recorded = {for (final record in data.records) record.doseKey};
  final snoozes = ref.watch(snoozeServiceProvider);
  final waiting = ref
      .watch(doseSchedulerProvider)
      .forDay(medications: data.medications, day: now)
      .any(
        (dose) =>
            !recorded.contains(dose.key) &&
            !now.isBefore(
              snoozes
                  .effectiveTime(dose, data.snoozes)
                  .subtract(dueWindowBefore),
            ),
      );

  return daysRecorded.length > 1 &&
      !waiting &&
      // A value being read again may be out of date.
      !issues.isLoading &&
      issues.valueOrNull?.isEmpty == true &&
      lowStock.isEmpty &&
      // While the check is still out, its banner may yet take the place.
      !update.isLoading &&
      (update.valueOrNull == null || updateDismissed);
});
