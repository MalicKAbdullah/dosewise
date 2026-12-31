import 'dart:typed_data';

import 'package:dose_wise/src/core/data/data_key_manager.dart';
import 'package:dose_wise/src/core/data/dose_wise_repository.dart';
import 'package:dose_wise/src/core/providers/app_data_provider.dart';
import 'package:dose_wise/src/core/providers/app_providers.dart';
import 'package:dose_wise/src/features/dose_log/models/dose_record.dart';
import 'package:dose_wise/src/features/medications/models/medication.dart';
import 'package:dose_wise/src/features/medications/models/schedule.dart';
import 'package:dose_wise/src/features/reminders/models/recorded_action.dart';
import 'package:dose_wise/src/features/reminders/services/notification_action_handler.dart';
import 'package:dose_wise/src/features/schedule/models/scheduled_dose.dart';
import 'package:dose_wise/src/features/today/screens/today_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fakes.dart';

/// A disk that can be made to fill up.
final class _FullableStore extends InMemoryFileStore {
  bool full = false;

  @override
  Future<void> write(Uint8List data) async {
    if (full) throw StateError('No space left on device');
    await super.write(data);
  }
}

void main() {
  final now = DateTime(2026, 7, 3, 8, 10);
  final dose = ScheduledDose(medicationId: 'm', time: DateTime(2026, 7, 3, 8));
  final medication = Medication(
    id: 'm',
    name: 'Metformin',
    dosage: '500 mg',
    form: MedicationForm.tablet,
    colorValue: 0,
    startDate: DateTime(2026, 6, 1),
    currentStock: 10,
    schedule: const Schedule.weekly(
      times: [DoseTime(hour: 8, minute: 0)],
      weekdays: {1, 2, 3, 4, 5, 6, 7},
    ),
  );

  late InMemorySecureStorage secure;
  late _FullableStore store;
  late FakeReminderService reminders;

  setUp(() async {
    secure = InMemorySecureStorage();
    store = _FullableStore();
    reminders = FakeReminderService();
    final repo = DoseWiseRepository(
      fileStore: store,
      keyManager: DataKeyManager(secure),
    );
    await repo.initialize();
    await repo.upsertMedication(medication);
  });

  ProviderContainer launch() {
    final container = ProviderContainer(
      overrides: [
        fileStoreProvider.overrideWithValue(store),
        secureStorageProvider.overrideWithValue(secure),
        reminderServiceProvider.overrideWithValue(reminders),
        clockProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<List<DoseRecord>> onDisk() async => (await DoseWiseRepository(
        fileStore: store,
        keyManager: DataKeyManager(secure),
      ).initialize())
          .records;

  test('a write that fails changes nothing, and the next one goes through',
      () async {
    final container = launch();
    await container.read(appDataProvider.future);
    final notifier = container.read(appDataProvider.notifier);

    store.full = true;
    await expectLater(
      notifier.markDose(dose, DoseOutcome.taken),
      throwsStateError,
    );
    final kept = container.read(appDataProvider).requireValue;
    expect(kept.records, isEmpty);
    expect(kept.medications.single.currentStock, 10);

    store.full = false;
    await notifier.markDose(dose, DoseOutcome.taken);
    expect((await onDisk()).single.doseKey, dose.key);
  });

  test('a tap that could not be saved is kept for the next start', () async {
    final first = launch();
    await first.read(appDataProvider.future);
    store.full = true;
    reminders.recorded = [
      RecordedAction(dose: dose, outcome: DoseOutcome.taken, at: now),
    ];

    await expectLater(
      first.read(appDataProvider.notifier).reloadFromDisk(),
      throwsStateError,
    );
    expect(reminders.recorded, hasLength(1));

    store.full = false;
    await launch().read(appDataProvider.future);
    expect((await onDisk()).single.doseKey, dose.key);
    expect(reminders.recorded, isEmpty);
  });

  test('a tap on the notification of a running app marks the dose', () async {
    final container = launch();
    await container.read(appDataProvider.future);
    final notifier = container.read(appDataProvider.notifier);

    final outcome = await notifier.applyNotificationAction(
      actionId: NotificationActions.take,
      payload: NotificationActionHandler.encodePayload(dose),
    );

    expect(outcome, DoseOutcome.taken);
    final data = container.read(appDataProvider).requireValue;
    expect(data.records.single.doseKey, dose.key);
    expect(data.medications.single.currentStock, 9);
    expect(reminders.plan!.acted, {dose.key});
    expect(
      await notifier.applyNotificationAction(actionId: null, payload: null),
      isNull,
    );
  });

  testWidgets('data that cannot be opened is reported and left on disk',
      (tester) async {
    final damaged = Uint8List.fromList(store.bytes!)..last ^= 1;
    store.bytes = damaged;
    final writes = store.writeCount;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: launch(),
        child: const MaterialApp(home: TodayScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Could not load your data.'), findsOneWidget);
    expect(store.writeCount, writes);
    expect(store.bytes, damaged);
    // Ends the screen's minute ticker.
    await tester.pumpWidget(const SizedBox());
  });
}
