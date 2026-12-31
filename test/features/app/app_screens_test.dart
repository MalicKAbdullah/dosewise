import 'package:core_theme/core_theme.dart';
import 'package:dose_wise/src/core/data/data_key_manager.dart';
import 'package:dose_wise/src/core/data/dose_wise_repository.dart';
import 'package:dose_wise/src/core/providers/app_providers.dart';
import 'package:dose_wise/src/core/router/app_router.dart';
import 'package:dose_wise/src/core/utils/formatters.dart';
import 'package:dose_wise/src/features/dose_log/models/dose_record.dart';
import 'package:dose_wise/src/features/medications/models/medication.dart';
import 'package:dose_wise/src/features/medications/models/schedule.dart';
import 'package:dose_wise/src/features/onboarding/onboarding_flag.dart';
import 'package:dose_wise/src/features/stats/widgets/adherence_heatmap.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../fakes/fakes.dart';

void main() {
  // Friday 3 July 2026, 09:30.
  final now = DateTime(2026, 7, 3, 9, 30);

  Medication med(
    String id,
    String name, {
    int? stock,
    bool archived = false,
    DateTime? endDate,
    Schedule schedule = const Schedule.weekly(
      times: [DoseTime(hour: 8, minute: 0)],
      weekdays: {1, 2, 3, 4, 5, 6, 7},
    ),
  }) =>
      Medication(
        id: id,
        name: name,
        dosage: '500 mg',
        form: MedicationForm.tablet,
        colorValue: 0xFF14B8A6,
        startDate: DateTime(2026, 7, 1),
        endDate: endDate,
        schedule: schedule,
        currentStock: stock,
        archived: archived,
      );

  late DoseWiseRepository repo;
  late InMemorySecureStorage storage;
  late FakeReminderService reminders;

  late AppearanceController appearance;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    appearance = await AppearanceController.load();
    storage = InMemorySecureStorage()..values[updateAutoCheckKey] = 'false';
    reminders = FakeReminderService();
    repo = DoseWiseRepository(
      fileStore: InMemoryFileStore(),
      keyManager: DataKeyManager(InMemorySecureStorage()),
    );
    await repo.initialize();
  });

  Future<void> record(String id, int day, DoseOutcome outcome) =>
      repo.saveRecord(
        DoseRecord(
          id: '$id-$day',
          medicationId: id,
          scheduledTime: DateTime(2026, 7, day, 8),
          outcome: outcome,
          recordedAt: DateTime(2026, 7, day, 8, 5),
        ),
      );

  Future<void> start(WidgetTester tester, {bool onboarded = true}) async {
    tester.view.physicalSize = const Size(800, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          appearanceProvider.overrideWithValue(appearance),
          secureStorageProvider.overrideWithValue(storage),
          reminderServiceProvider.overrideWithValue(reminders),
          clockProvider.overrideWithValue(() => now),
          onboardingSeenOnLaunchProvider.overrideWithValue(onboarded),
        ],
        child: Consumer(
          builder: (context, ref, _) =>
              MaterialApp.router(routerConfig: ref.watch(routerProvider)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> goTo(WidgetTester tester, String tab) async {
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text(tab),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  /// Ends the Today screen's minute ticker.
  Future<void> close(WidgetTester tester) async =>
      tester.pumpWidget(const SizedBox());

  testWidgets('a first launch opens onboarding, not the schedule',
      (tester) async {
    await start(tester, onboarded: false);

    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Skip'), findsOneWidget);
  });

  testWidgets('a low supply is announced once, and again after a refill',
      (tester) async {
    await repo.upsertMedication(med('a', 'Metformin', stock: 3));

    await start(tester);
    expect(reminders.refillAlerts, 1);
    await close(tester);
    await start(tester);
    expect(reminders.refillAlerts, 1);

    await close(tester);
    await repo.upsertMedication(med('a', 'Metformin', stock: 30));
    await start(tester);
    await close(tester);
    await repo.upsertMedication(med('a', 'Metformin', stock: 2));
    await start(tester);
    expect(reminders.refillAlerts, 2);
    await close(tester);
  });

  group('medications tab', () {
    setUp(() async {
      await repo.upsertMedication(med('a', 'Metformin', stock: 2));
      await repo.upsertMedication(med('b', 'Old course', archived: true));
      await repo.upsertMedication(
        med('c', 'Antibiotic', endDate: DateTime(2026, 7, 2)),
      );
    });

    testWidgets('shows what is low, ended or archived, and searches by name',
        (tester) async {
      await start(tester);
      await goTo(tester, 'Medications');

      expect(find.text('Low'), findsOneWidget);
      expect(
        find.text('Ended ${formatDate(DateTime(2026, 7, 2))}'),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(find.text('Old course')).dy,
        greaterThan(tester.getTopLeft(find.text('Metformin')).dy),
      );

      await tester.enterText(find.byType(TextField), 'metf');
      await tester.pumpAndSettle();
      expect(find.text('Metformin'), findsOneWidget);
      expect(find.text('Antibiotic'), findsNothing);
      expect(find.text('Old course'), findsNothing);

      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pumpAndSettle();
      expect(find.text('No medications match your search'), findsOneWidget);
      await close(tester);
    });

    testWidgets('archiving stops reminders and restoring brings them back',
        (tester) async {
      await start(tester);
      await goTo(tester, 'Medications');
      await tapAndSettle(tester, find.text('Metformin'));
      Medication stored() =>
          repo.data.medications.firstWhere((m) => m.id == 'a');
      Iterable<String> reminded() =>
          reminders.plan!.medications.map((m) => m.id);

      await tapAndSettle(tester, find.byTooltip('More'));
      await tapAndSettle(tester, find.text('Archive'));
      expect(stored().archived, isTrue);
      expect(reminded(), isNot(contains('a')));

      await tapAndSettle(tester, find.byTooltip('More'));
      await tapAndSettle(tester, find.text('Restore'));
      expect(stored().archived, isFalse);
      expect(reminded(), contains('a'));
      await close(tester);
    });

    testWidgets('deleting asks first, then removes it with its history',
        (tester) async {
      await record('a', 1, DoseOutcome.taken);
      await record('c', 1, DoseOutcome.taken);
      await start(tester);
      await goTo(tester, 'Medications');
      await tapAndSettle(tester, find.text('Metformin'));

      await tapAndSettle(tester, find.byTooltip('More'));
      await tapAndSettle(tester, find.text('Delete'));
      await tapAndSettle(tester, find.text('Cancel'));
      expect(repo.data.medications, hasLength(3));

      await tapAndSettle(tester, find.byTooltip('More'));
      await tapAndSettle(tester, find.text('Delete'));
      await tapAndSettle(tester, find.widgetWithText(FilledButton, 'Delete'));

      expect(repo.data.medications.map((m) => m.id), isNot(contains('a')));
      expect(repo.data.records.map((r) => r.medicationId), ['c']);
      // Back on the list it was opened from.
      expect(find.text('Antibiotic'), findsOneWidget);
      expect(find.text('Metformin'), findsNothing);
      await close(tester);
    });
  });

  group('stats tab', () {
    testWidgets('has nothing to report before any dose was due',
        (tester) async {
      await start(tester);
      await goTo(tester, 'Stats');

      expect(find.text('No adherence data yet'), findsOneWidget);
      expect(find.byTooltip('Share report'), findsNothing);
      await close(tester);
    });

    testWidgets('counts taken, skipped and missed doses', (tester) async {
      // 1 July taken, 2 July skipped, 3 July (today) still open.
      await repo.upsertMedication(med('a', 'Metformin'));
      await record('a', 1, DoseOutcome.taken);
      await record('a', 2, DoseOutcome.skipped);
      await start(tester);
      await goTo(tester, 'Stats');

      expect(find.text('1 of 3 doses taken'), findsOneWidget);
      expect(
        find.text('1 taken · 1 skipped · 1 missed of 3'),
        findsOneWidget,
      );
      await close(tester);
    });

    testWidgets('a day in the calendar lists what happened that day',
        (tester) async {
      await repo.upsertMedication(med('a', 'Metformin'));
      await repo.upsertMedication(
        med('p', 'Paracetamol', schedule: const Schedule.asNeeded()),
      );
      await record('a', 2, DoseOutcome.skipped);
      await record('p', 2, DoseOutcome.taken);
      await start(tester);
      await goTo(tester, 'Stats');

      await tapAndSettle(
        tester,
        find.descendant(
          of: find.byType(AdherenceHeatmap),
          matching: find.text('2'),
        ),
      );
      expect(find.text(formatDate(DateTime(2026, 7, 2))), findsOneWidget);
      expect(find.text('Skipped'), findsOneWidget);
      expect(find.text('Taken'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      await tapAndSettle(
        tester,
        find.descendant(
          of: find.byType(AdherenceHeatmap),
          matching: find.text('1'),
        ),
      );
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('Missed'),
        ),
        findsOneWidget,
      );
      await close(tester);
    });

    testWidgets('earlier months can be read, later ones cannot',
        (tester) async {
      await repo.upsertMedication(med('a', 'Metformin'));
      await start(tester);
      await goTo(tester, 'Stats');
      IconButton next() => tester.widget<IconButton>(
            find.ancestor(
              of: find.byIcon(Icons.chevron_right),
              matching: find.byType(IconButton),
            ),
          );

      expect(find.text('July 2026'), findsOneWidget);
      expect(next().onPressed, isNull);
      await tapAndSettle(tester, find.byTooltip('Previous month'));
      expect(find.text('June 2026'), findsOneWidget);
      await tapAndSettle(tester, find.byTooltip('Next month'));
      expect(find.text('July 2026'), findsOneWidget);
      await close(tester);
    });

    testWidgets('the dose log lists the newest day first', (tester) async {
      await repo.upsertMedication(med('a', 'Metformin'));
      await record('a', 1, DoseOutcome.taken);
      await record('a', 2, DoseOutcome.skipped);
      await start(tester);
      await goTo(tester, 'Stats');

      await tapAndSettle(tester, find.byTooltip('Dose log'));

      expect(find.text('Metformin'), findsNWidgets(2));
      expect(
        tester.getTopLeft(find.text('Skipped')).dy,
        lessThan(tester.getTopLeft(find.textContaining('Taken at')).dy),
      );
      await close(tester);
    });
  });

  group('settings tab', () {
    setUp(() => repo.upsertMedication(med('a', 'Metformin')));

    testWidgets('erasing asks first, then removes everything and the reminders',
        (tester) async {
      await start(tester);
      await goTo(tester, 'Settings');

      await tapAndSettle(tester, find.text('Erase all data'));
      await tapAndSettle(tester, find.text('Cancel'));
      expect(repo.data.medications, hasLength(1));

      await tapAndSettle(tester, find.text('Erase all data'));
      await tapAndSettle(tester, find.text('Erase everything'));

      expect(find.text('All data erased.'), findsOneWidget);
      expect(repo.data.medications, isEmpty);
      expect(reminders.cancelAllCount, 1);
      await close(tester);
    });

    testWidgets('the reminders switch cancels them and schedules them again',
        (tester) async {
      await start(tester);
      await goTo(tester, 'Settings');

      await tapAndSettle(tester, find.text('Dose reminders'));
      expect(repo.data.settings.remindersEnabled, isFalse);
      expect(reminders.cancelAllCount, 1);

      reminders.plan = null;
      await tapAndSettle(tester, find.text('Dose reminders'));
      expect(repo.data.settings.remindersEnabled, isTrue);
      expect(reminders.plan!.medications.single.name, 'Metformin');
      await close(tester);
    });
  });
}
