import 'package:core_theme/core_theme.dart';
import 'package:dose_wise/src/core/data/data_key_manager.dart';
import 'package:dose_wise/src/core/data/dose_wise_repository.dart';
import 'package:dose_wise/src/core/providers/app_providers.dart';
import 'package:dose_wise/src/features/medications/models/medication.dart';
import 'package:dose_wise/src/features/medications/models/schedule.dart';
import 'package:dose_wise/src/features/reminders/models/reminder_issue.dart';
import 'package:dose_wise/src/features/reminders/widgets/reminder_issue_banners.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fakes/fakes.dart';

void main() {
  Future<FakeReminderService> pump(
    WidgetTester tester,
    Set<ReminderIssue> issues,
  ) async {
    final repo = DoseWiseRepository(
      fileStore: InMemoryFileStore(),
      keyManager: DataKeyManager(InMemorySecureStorage()),
    );
    await repo.initialize();
    await repo.upsertMedication(
      Medication(
        id: 'm',
        name: 'Metformin',
        dosage: '500 mg',
        form: MedicationForm.tablet,
        colorValue: 0,
        startDate: DateTime(2026),
        schedule: const Schedule.weekly(
          times: [DoseTime(hour: 8, minute: 0)],
          weekdays: {1},
        ),
      ),
    );
    final reminders = FakeReminderService()..currentIssues = issues;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          secureStorageProvider.overrideWithValue(InMemorySecureStorage()),
          reminderServiceProvider.overrideWithValue(reminders),
        ],
        child: MaterialApp(
          theme: AppTheme.build(Brightness.light, accent: AppAccents.dosewise),
          home: const Scaffold(body: ReminderIssueBanners()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return reminders;
  }

  testWidgets('denied exact alarms are said plainly and lead to the setting',
      (tester) async {
    final reminders = await pump(tester, {ReminderIssue.exactAlarmsOff});
    expect(find.text('Dose reminders can be late'), findsOneWidget);
    await tester.tap(find.text('Allow'));
    expect(reminders.openedSettings, [ReminderIssue.exactAlarmsOff]);
  });

  testWidgets('takes no space when reminders work', (tester) async {
    await pump(tester, {});
    expect(tester.getSize(find.byType(ReminderIssueBanners)), Size.zero);
  });

  testWidgets('the unused-app pause can be left on', (tester) async {
    await pump(tester, {ReminderIssue.pausedWhenUnused});
    await tester.tap(find.text('Leave it on'));
    await tester.pumpAndSettle();
    expect(find.text('Leave it on'), findsNothing);
  });
}
