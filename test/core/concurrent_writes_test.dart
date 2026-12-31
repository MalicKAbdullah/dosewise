import 'package:dose_wise/src/core/data/app_data.dart';
import 'package:dose_wise/src/core/data/data_key_manager.dart';
import 'package:dose_wise/src/core/data/dose_wise_repository.dart';
import 'package:dose_wise/src/core/providers/app_data_provider.dart';
import 'package:dose_wise/src/core/providers/app_providers.dart';
import 'package:dose_wise/src/features/dose_log/models/dose_record.dart';
import 'package:dose_wise/src/features/medications/models/medication.dart';
import 'package:dose_wise/src/features/medications/models/schedule.dart';
import 'package:dose_wise/src/features/schedule/models/scheduled_dose.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fakes.dart';

/// Writes asked for before the ones ahead of them have finished.
void main() {
  Medication med(String id, {ScheduleType type = ScheduleType.weekly}) =>
      Medication(
        id: id,
        name: id,
        dosage: '1',
        form: MedicationForm.tablet,
        colorValue: 0,
        startDate: DateTime(2026, 6, 1),
        currentStock: 10,
        schedule: type == ScheduleType.asNeeded
            ? const Schedule.asNeeded()
            : const Schedule.weekly(
                times: [
                  DoseTime(hour: 8, minute: 0),
                  DoseTime(hour: 9, minute: 0),
                ],
                weekdays: {1, 2, 3, 4, 5, 6, 7},
              ),
      );

  final eight = ScheduledDose(medicationId: 'a', time: DateTime(2026, 7, 3, 8));
  final nine = ScheduledDose(medicationId: 'a', time: DateTime(2026, 7, 3, 9));

  late DoseWiseRepository repo;
  late AppDataNotifier notifier;

  setUp(() async {
    repo = DoseWiseRepository(
      fileStore: InMemoryFileStore(),
      keyManager: DataKeyManager(InMemorySecureStorage()),
    );
    await repo.initialize();
    await repo.upsertMedication(med('a'));
    final container = ProviderContainer(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        reminderServiceProvider.overrideWithValue(FakeReminderService()),
        clockProvider.overrideWithValue(() => DateTime(2026, 7, 3, 9, 30)),
      ],
    );
    addTearDown(container.dispose);
    await container.read(appDataProvider.future);
    notifier = container.read(appDataProvider.notifier);
  });

  int stock([String id = 'a']) =>
      repo.data.medications.firstWhere((m) => m.id == id).currentStock!;

  test('two doses taken together both come out of stock', () async {
    await Future.wait([
      notifier.markDose(eight, DoseOutcome.taken),
      notifier.markDose(nine, DoseOutcome.taken),
    ]);

    expect(repo.data.records, hasLength(2));
    expect(stock(), 8);
  });

  test('one dose taken twice comes out of stock once', () async {
    await Future.wait([
      notifier.markDose(eight, DoseOutcome.taken),
      notifier.markDose(eight, DoseOutcome.taken),
    ]);

    expect(stock(), 9);
  });

  test('two snoozes are both kept', () async {
    await Future.wait(
      [notifier.snoozeDose(eight), notifier.snoozeDose(nine)],
    );

    expect(repo.data.snoozes.keys.toSet(), {eight.key, nine.key});
  });

  test('two as-needed doses both come out of stock', () async {
    final prn = med('p', type: ScheduleType.asNeeded);
    await notifier.upsertMedication(prn);

    await Future.wait(
      [notifier.logAsNeededDose(prn), notifier.logAsNeededDose(prn)],
    );

    expect(stock('p'), 8);
  });

  test('two undos of one dose return one unit', () async {
    await notifier.markDose(eight, DoseOutcome.taken);

    await Future.wait(
      [notifier.undoDose(eight.key), notifier.undoDose(eight.key)],
    );

    expect(stock(), 10);
  });

  test('a refill during a dose counts both', () async {
    await Future.wait([
      notifier.markDose(eight, DoseOutcome.taken),
      notifier.refillMedication('a', 30),
    ]);

    expect(stock(), 39);
  });

  test('archiving during a dose keeps the stock it used', () async {
    await Future.wait([
      notifier.markDose(eight, DoseOutcome.taken),
      notifier.setArchived('a', true),
    ]);

    expect(stock(), 9);
    expect(repo.data.medications.single.archived, isTrue);
  });

  test('a merged backup keeps a dose taken while it was being applied',
      () async {
    await Future.wait([
      notifier.markDose(eight, DoseOutcome.taken),
      notifier.importBackup(const AppData(), merge: true),
    ]);

    expect(repo.data.records.single.doseKey, eight.key);
    expect(stock(), 9);
  });

  test('two profiles added together get their own colours', () async {
    await Future.wait(
      [notifier.addProfile('Amma'), notifier.addProfile('Abba')],
    );

    final added = repo.data.profiles.skip(1);
    expect(added.map((p) => p.colorValue).toSet(), hasLength(2));
  });

  test('saving an untouched supply field keeps a dose taken meanwhile',
      () async {
    final opened = repo.data.medications.single;
    await notifier.markDose(eight, DoseOutcome.taken);

    await notifier.upsertMedication(
      opened.copyWith(name: 'Renamed'),
      opened: opened,
    );

    expect(stock(), 9);
    expect(repo.data.medications.single.name, 'Renamed');
  });

  test('a supply typed into the editor is what is saved', () async {
    final opened = repo.data.medications.single;
    await notifier.markDose(eight, DoseOutcome.taken);

    await notifier.upsertMedication(
      opened.copyWith(currentStock: 60),
      opened: opened,
    );

    expect(stock(), 60);
  });
}
