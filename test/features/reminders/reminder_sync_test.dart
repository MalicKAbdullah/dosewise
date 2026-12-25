import 'package:dose_wise/src/core/data/data_key_manager.dart';
import 'package:dose_wise/src/core/data/dose_wise_repository.dart';
import 'package:dose_wise/src/core/providers/app_data_provider.dart';
import 'package:dose_wise/src/core/providers/app_providers.dart';
import 'package:dose_wise/src/features/dose_log/models/dose_record.dart';
import 'package:dose_wise/src/features/medications/models/medication.dart';
import 'package:dose_wise/src/features/medications/models/schedule.dart';
import 'package:dose_wise/src/features/reminders/models/recorded_action.dart';
import 'package:dose_wise/src/features/reminders/models/reminder_issue.dart';
import 'package:dose_wise/src/features/reminders/providers/reminder_issues_provider.dart';
import 'package:dose_wise/src/features/schedule/models/scheduled_dose.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fakes/fakes.dart';

void main() {
  final now = DateTime(2026, 7, 3, 8, 20);
  final dose = ScheduledDose(medicationId: 'm', time: DateTime(2026, 7, 3, 8));

  Medication med({int? stock, Schedule? schedule}) => Medication(
        id: 'm',
        name: 'Metformin',
        dosage: '500 mg',
        form: MedicationForm.tablet,
        colorValue: 0,
        startDate: DateTime(2026, 6, 1),
        currentStock: stock,
        schedule: schedule ??
            const Schedule.weekly(
              times: [DoseTime(hour: 8, minute: 0)],
              weekdays: {1, 2, 3, 4, 5, 6, 7},
            ),
      );

  Future<(ProviderContainer, FakeReminderService, DoseWiseRepository)> boot({
    Medication? medication,
    List<RecordedAction> recorded = const [],
  }) async {
    final repo = DoseWiseRepository(
      fileStore: InMemoryFileStore(),
      keyManager: DataKeyManager(InMemorySecureStorage()),
    );
    await repo.initialize();
    await repo.upsertMedication(medication ?? med());
    final reminders = FakeReminderService()..recorded = List.of(recorded);
    final container = ProviderContainer(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        secureStorageProvider.overrideWithValue(InMemorySecureStorage()),
        reminderServiceProvider.overrideWithValue(reminders),
        clockProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(container.dispose);
    await container.read(appDataProvider.future);
    return (container, reminders, repo);
  }

  test('the plan covers doses far beyond a week', () async {
    final (_, reminders, _) = await boot();
    final year = reminders.plan!
        .between(now, DateTime(now.year + 1, now.month, now.day, 23));
    expect(year, hasLength(365));
  });

  test('a late dose that is snoozed rings again, as the same dose', () async {
    final (container, reminders, _) = await boot();
    await container.read(appDataProvider.notifier).snoozeDose(dose);

    final next =
        reminders.plan!.between(now, now.add(const Duration(hours: 1)));
    expect(next.single.at, DateTime(2026, 7, 3, 8, 35));
    expect(next.single.dose, dose);
  });

  test('a dose marked while the app was closed is in the vault on start',
      () async {
    final at = DateTime(2026, 7, 3, 8, 4);
    final (_, reminders, repo) = await boot(
      medication: med(stock: 10),
      recorded: [
        RecordedAction(dose: dose, outcome: DoseOutcome.taken, at: at),
      ],
    );

    final record = repo.data.records.single;
    expect(record.doseKey, dose.key);
    expect(record.recordedAt, at);
    expect(repo.data.medications.single.currentStock, 9);
    expect(reminders.recorded, isEmpty);
    expect(reminders.plan!.acted, {dose.key});
  });

  test('a tap delivered twice uses one tablet; changing it gives it back',
      () async {
    final (container, reminders, repo) = await boot(
      medication: med(stock: 10),
    );
    final notifier = container.read(appDataProvider.notifier);
    int? stock() => repo.data.medications.single.currentStock;

    final taken =
        RecordedAction(dose: dose, outcome: DoseOutcome.taken, at: now);
    for (var i = 0; i < 2; i++) {
      reminders.recorded = [taken];
      await notifier.reloadFromDisk();
    }
    expect(stock(), 9);

    reminders.recorded = [
      RecordedAction(dose: dose, outcome: DoseOutcome.skipped, at: now),
    ];
    await notifier.reloadFromDisk();
    expect(stock(), 10);
    expect(repo.data.records.single.outcome, DoseOutcome.skipped);
  });

  test('a tap while the app is open shows without leaving it', () async {
    final (container, reminders, _) = await boot();
    reminders
      ..recorded = [
        RecordedAction(dose: dose, outcome: DoseOutcome.taken, at: now),
      ]
      ..actionRecorded.add(null);
    await pumpEventQueue();
    final records = container.read(appDataProvider).requireValue.records;
    expect(records.single.doseKey, dose.key);
  });

  test('writes at the same moment both survive', () async {
    final (container, reminders, repo) = await boot();
    final notifier = container.read(appDataProvider.notifier);
    reminders.recorded = [
      RecordedAction(dose: dose, outcome: DoseOutcome.taken, at: now),
    ];
    await Future.wait([
      notifier.addProfile('Amma'),
      notifier.reloadFromDisk(),
      notifier.setRemindersEnabled(true),
    ]);
    await repo.reload();
    expect(repo.data.records, hasLength(1));
    expect(repo.data.profiles, hasLength(2));
  });

  test('erasing everything forgets taps that were not taken in yet', () async {
    final (container, reminders, repo) = await boot();
    reminders.recorded = [
      RecordedAction(dose: dose, outcome: DoseOutcome.taken, at: now),
    ];
    await container.read(appDataProvider.notifier).eraseAll();
    expect(reminders.recorded, isEmpty);
    expect(reminders.plan, isNull);
    expect(repo.data.medications, isEmpty);
  });

  group('issues', () {
    test('are raised only for someone who expects reminders', () async {
      final (asNeeded, fake, _) =
          await boot(medication: med(schedule: const Schedule.asNeeded()));
      fake.currentIssues = ReminderIssue.values.toSet();
      expect(await asNeeded.read(reminderIssuesProvider.future), isEmpty);

      final (container, reminders, _) = await boot();
      reminders.currentIssues = ReminderIssue.values.toSet();
      expect(
        await container.read(reminderIssuesProvider.future),
        ReminderIssue.values,
      );
      await container.read(appDataProvider.notifier).setRemindersEnabled(false);
      expect(await container.read(reminderIssuesProvider.future), isEmpty);
    });

    test('permission is asked for only while it is missing', () async {
      final (container, reminders, _) = await boot();
      final provider = reminderIssuesProvider.notifier;
      await container.read(provider).askForNotifications();
      expect(reminders.permissionRequested, isFalse);

      reminders.currentIssues = {ReminderIssue.notificationsBlocked};
      container.invalidate(reminderIssuesProvider);
      await container.read(provider).askForNotifications();
      expect(reminders.permissionRequested, isTrue);
    });

    test('leaving the unused-app pause on is remembered', () async {
      final (container, reminders, _) = await boot();
      reminders.currentIssues = {
        ReminderIssue.exactAlarmsOff,
        ReminderIssue.pausedWhenUnused,
      };
      await container
          .read(reminderIssuesProvider.notifier)
          .acceptPauseWhenUnused();
      expect(
        await container.read(reminderIssuesProvider.future),
        [ReminderIssue.exactAlarmsOff],
      );
    });
  });
}
