import 'package:core_star/core_star.dart';
import 'package:core_theme/core_theme.dart';
import 'package:core_update/core_update.dart';
import 'package:dose_wise/src/core/data/data_key_manager.dart';
import 'package:dose_wise/src/core/data/dose_wise_repository.dart';
import 'package:dose_wise/src/core/providers/app_providers.dart';
import 'package:dose_wise/src/core/store_build.dart';
import 'package:dose_wise/src/features/dose_log/models/dose_record.dart';
import 'package:dose_wise/src/features/medications/models/medication.dart';
import 'package:dose_wise/src/features/medications/models/schedule.dart';
import 'package:dose_wise/src/features/profiles/models/profile.dart';
import 'package:dose_wise/src/features/reminders/models/reminder_issue.dart';
import 'package:dose_wise/src/features/settings/screens/settings_screen.dart';
import 'package:dose_wise/src/features/today/screens/today_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes/fakes.dart';

const _title = 'DoseWise is free, with no ads or tracking.';

class _Updates implements IUpdateService {
  _Updates(this.result);
  final UpdateCheck result;
  @override
  Future<UpdateCheck> check() async => result;
  @override
  Future<bool> openDownload(UpdateInfo info) async => true;
}

class _MemoryStarStore implements StarStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String value) async => this.value = value;
}

const _update = UpdateAvailable(
  UpdateInfo(
    version: '9.9.9',
    notes: '',
    downloadUrl: 'https://example.test/app.apk',
    releaseUrl: 'https://example.test/release',
  ),
);

/// Friday noon: the 08:00 dose has passed, the 20:00 one is still ahead.
final _now = DateTime(2026, 7, 3, 12);

Medication _medication({
  String profileId = Profile.defaultId,
  String id = 'm1',
  int hour = 8,
  int? stock,
}) =>
    Medication(
      id: id,
      profileId: profileId,
      name: 'Amoxicillin',
      dosage: '500 mg',
      form: MedicationForm.capsule,
      colorValue: 0xFF6366F1,
      startDate: DateTime(2026, 6, 1),
      schedule: Schedule.weekly(
        times: [DoseTime(hour: hour, minute: 0)],
        weekdays: const {1, 2, 3, 4, 5, 6, 7},
      ),
      currentStock: stock,
    );

DoseRecord _taken(int day) => DoseRecord(
      id: 'r$day',
      medicationId: 'm1',
      scheduledTime: DateTime(2026, 7, day, 8),
      outcome: DoseOutcome.taken,
      recordedAt: DateTime(2026, 7, day, 8, 5),
    );

void main() {
  late FakeReminderService reminders;
  late List<Uri> opened;
  late UpdateCheck update;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    reminders = FakeReminderService();
    opened = [];
    update = const UpToDate();
  });

  Future<void> start(
    WidgetTester tester, {
    List<Medication>? medications,
    List<DoseRecord>? records,
    Widget home = const TodayScreen(),
  }) async {
    // Wide because the test font draws every glyph a full em wide, and tall so
    // that every row is built.
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 4000);
    addTearDown(tester.view.reset);
    final repo = DoseWiseRepository(
      fileStore: InMemoryFileStore(),
      keyManager: DataKeyManager(InMemorySecureStorage()),
    );
    await repo.initialize();
    for (final medication in medications ?? [_medication()]) {
      await repo.upsertMedication(medication);
    }
    for (final record in records ?? [_taken(2), _taken(3)]) {
      await repo.saveRecord(record);
    }
    final appearance = await AppearanceController.load();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          reminderServiceProvider.overrideWithValue(reminders),
          secureStorageProvider.overrideWithValue(InMemorySecureStorage()),
          clockProvider.overrideWithValue(() => _now),
          appearanceProvider.overrideWithValue(appearance),
          updateServiceProvider.overrideWithValue(_Updates(update)),
          starPromptProvider.overrideWith(
            (ref) => StarPrompt(
              const StarProject(
                appName: 'DoseWise',
                owner: 'MalicKAbdullah',
                repo: 'dosewise',
              ),
              store: _MemoryStarStore(),
              installTime: () async => DateTime(2000),
              launch: (link) async {
                opened.add(link);
                return true;
              },
            ),
          ),
        ],
        child: MaterialApp(home: home),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('the star card on Today', () {
    testWidgets('shows once every dose due so far is recorded', (tester) async {
      await start(tester);
      expect(find.text(_title), findsOneWidget);
    });

    testWidgets('not with doses recorded on one day only', (tester) async {
      await start(tester, records: [_taken(3)]);
      expect(find.text(_title), findsNothing);
    });

    testWidgets('not while a dose is late', (tester) async {
      await start(tester, records: [_taken(1), _taken(2)]);
      expect(find.text(_title), findsNothing);
    });

    testWidgets('not while a dose is due soon', (tester) async {
      await start(
        tester,
        medications: [_medication(), _medication(id: 'm2', hour: 12)],
      );
      expect(find.text(_title), findsNothing);
    });

    testWidgets('not while another profile has a late dose', (tester) async {
      await start(
        tester,
        medications: [
          _medication(),
          _medication(id: 'm2', profileId: 'other'),
        ],
      );
      expect(find.text(_title), findsNothing);
    });

    testWidgets('not beside a reminder banner', (tester) async {
      reminders.currentIssues = {ReminderIssue.exactAlarmsOff};
      await start(tester);
      expect(find.text(_title), findsNothing);
    });

    testWidgets('not beside the low supply banner', (tester) async {
      await start(tester, medications: [_medication(stock: 1)]);
      expect(find.text(_title), findsNothing);
    });

    testWidgets('not beside the update banner', (tester) async {
      update = _update;
      await start(tester);
      // The test font draws every glyph a full em wide, which can overflow the
      // shared banner's button row.
      tester.takeException();
      // A store build has no banner to yield to.
      expect(find.text(_title), kStoreBuild ? findsOneWidget : findsNothing);
      if (!kStoreBuild) {
        await tester.tap(find.text('Remind later'));
        await tester.pumpAndSettle();
        expect(find.text(_title), findsOneWidget);
      }
    });
  });

  testWidgets('Settings has the row, opening this repository', (tester) async {
    await start(tester, home: const SettingsScreen());
    await tester.tap(find.text('Star on GitHub'));
    await tester.pumpAndSettle();
    expect(opened, [Uri.parse('https://github.com/MalicKAbdullah/dosewise')]);
  });
}
