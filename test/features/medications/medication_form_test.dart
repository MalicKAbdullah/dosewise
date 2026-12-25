import 'dart:async';
import 'dart:typed_data';

import 'package:core_ui/core_ui.dart';
import 'package:dose_wise/src/core/data/data_key_manager.dart';
import 'package:dose_wise/src/core/data/dose_wise_repository.dart';
import 'package:dose_wise/src/core/data/i_file_store.dart';
import 'package:dose_wise/src/core/providers/app_data_provider.dart';
import 'package:dose_wise/src/core/providers/app_providers.dart';
import 'package:dose_wise/src/features/medications/models/medication.dart';
import 'package:dose_wise/src/features/medications/models/medication_colors.dart';
import 'package:dose_wise/src/features/medications/models/schedule.dart';
import 'package:dose_wise/src/features/medications/screens/medication_form_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fakes/fakes.dart';

/// Holds every write open while [gate] is set, as a slow disk would.
final class _GatedFileStore implements IFileStore {
  final _inner = InMemoryFileStore();
  Completer<void>? gate;

  @override
  Future<Uint8List?> read() => _inner.read();

  @override
  Future<void> write(Uint8List data) async {
    await gate?.future;
    await _inner.write(data);
  }

  @override
  Future<void> delete() => _inner.delete();
}

void main() {
  final now = DateTime(2026, 7, 3, 9);

  late DoseWiseRepository repo;
  late _GatedFileStore store;

  Future<void> pumpForm(WidgetTester tester, Widget widget) async {
    // Tall viewport so the whole form (incl. the save button) is built.
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(widget);
    await tester.pumpAndSettle();
  }

  setUp(() async {
    store = _GatedFileStore();
    repo = DoseWiseRepository(
      fileStore: store,
      keyManager: DataKeyManager(InMemorySecureStorage()),
    );
    await repo.initialize();
  });

  Widget app() => ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          reminderServiceProvider.overrideWithValue(FakeReminderService()),
          clockProvider.overrideWithValue(() => now),
        ],
        child: const MaterialApp(home: MedicationFormScreen()),
      );

  testWidgets(
      'save with empty fields shows validation errors and saves '
      'nothing', (tester) async {
    await pumpForm(tester, app());

    await tester.tap(find.text('Save medication'));
    await tester.pumpAndSettle();

    expect(find.text('Name is required'), findsOneWidget);
    expect(find.text('Dosage is required'), findsOneWidget);
    expect(repo.data.medications, isEmpty);
  });

  testWidgets('weekly schedule requires at least one weekday', (tester) async {
    await pumpForm(tester, app());

    await tester.enterText(find.byType(TextFormField).at(0), 'Amoxicillin');
    await tester.enterText(find.byType(TextFormField).at(1), '500 mg');

    // Deselect all default weekdays.
    for (final label in ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']) {
      await tester.tap(find.text(label));
      await tester.pump();
    }

    await tester.tap(find.text('Save medication'));
    await tester.pumpAndSettle();

    expect(find.text('Select at least one weekday.'), findsOneWidget);
    expect(repo.data.medications, isEmpty);
  });

  testWidgets('valid form saves an encrypted medication', (tester) async {
    await pumpForm(tester, app());

    await tester.enterText(find.byType(TextFormField).at(0), 'Amoxicillin');
    await tester.enterText(find.byType(TextFormField).at(1), '500 mg');

    await tester.tap(find.text('Save medication'));
    await tester.pumpAndSettle();

    expect(repo.data.medications, hasLength(1));
    final saved = repo.data.medications.single;
    expect(saved.name, 'Amoxicillin');
    expect(saved.dosage, '500 mg');
    expect(saved.schedule.type, ScheduleType.weekly);
    expect(saved.schedule.weekdays, hasLength(7));
    expect(
      saved.schedule.times.single,
      const DoseTime(hour: 8, minute: 0),
    );
  });

  group('leaving the form', () {
    Widget pushed({String? medicationId}) => ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(repo),
            secureStorageProvider.overrideWithValue(InMemorySecureStorage()),
            reminderServiceProvider.overrideWithValue(FakeReminderService()),
            clockProvider.overrideWithValue(() => now),
          ],
          child: MaterialApp(
            // Today, under the form in the app, keeps the data loaded.
            home: Consumer(
              builder: (context, ref, _) {
                ref.watch(appDataProvider);
                return TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          MedicationFormScreen(medicationId: medicationId),
                    ),
                  ),
                  child: const Text('open'),
                );
              },
            ),
          ),
        );

    Future<void> open(WidgetTester tester, Widget widget) async {
      await pumpForm(tester, widget);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    void expectClosed() {
      expect(find.text('Discard changes?'), findsNothing);
      expect(find.byType(MedicationFormScreen), findsNothing);
    }

    testWidgets('saving closes it without asking', (tester) async {
      await open(tester, pushed());
      await tester.enterText(find.byType(TextFormField).at(0), 'Amoxicillin');
      await tester.enterText(find.byType(TextFormField).at(1), '500 mg');
      await tester.tap(find.text('Save medication'));
      await tester.pumpAndSettle();

      expect(repo.data.medications, hasLength(1));
      expectClosed();
    });

    testWidgets('deleting an edited medication closes it without asking',
        (tester) async {
      await repo.upsertMedication(
        Medication(
          id: 'm1',
          name: 'Amoxicillin',
          dosage: '500 mg',
          form: MedicationForm.capsule,
          colorValue: 0xFF6366F1,
          startDate: now,
          schedule: const Schedule.asNeeded(),
        ),
      );
      await open(tester, pushed(medicationId: 'm1'));
      await tester.enterText(find.byType(TextFormField).at(1), '250 mg');
      await tester.tap(find.byTooltip('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(repo.data.medications, isEmpty);
      expectClosed();
    });

    Medication existing() => Medication(
          id: 'm1',
          name: 'Amoxicillin',
          dosage: '500 mg',
          form: MedicationForm.capsule,
          colorValue: MedicationColors.defaultColor,
          startDate: DateTime(2026, 7, 1),
          schedule: const Schedule.weekly(
            times: [DoseTime(hour: 8, minute: 0)],
            weekdays: {1, 2, 3, 4, 5, 6, 7},
          ),
        );

    Future<void> fillNew(WidgetTester tester) async {
      await tester.enterText(find.byType(TextFormField).at(0), 'Amoxicillin');
      await tester.enterText(find.byType(TextFormField).at(1), '500 mg');
    }

    VoidCallback? saveAction(WidgetTester tester) => tester
        .widget<VaultButton>(
          find.widgetWithText(VaultButton, 'Save medication'),
        )
        .onPressed;

    testWidgets('tapping Save twice writes one medication', (tester) async {
      await open(tester, pushed());
      await fillNew(tester);
      store.gate = Completer<void>();
      await tester.tap(find.text('Save medication'));
      await tester.tap(find.text('Save medication'));
      await tester.pump();

      expect(saveAction(tester), isNull);
      store.gate!.complete();
      await tester.pumpAndSettle();

      expect(repo.data.medications, hasLength(1));
      expectClosed();
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('going back during a save does not ask', (tester) async {
      await open(tester, pushed());
      await fillNew(tester);
      store.gate = Completer<void>();
      await tester.tap(find.text('Save medication'));
      await tester.pump();
      await tester.pageBack();
      await tester.pump();

      expect(find.text('Discard changes?'), findsNothing);
      store.gate!.complete();
      await tester.pumpAndSettle();
      expectClosed();
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('cancelling a delete leaves Save usable', (tester) async {
      await repo.upsertMedication(existing());
      await open(tester, pushed(medicationId: 'm1'));
      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(saveAction(tester), isNotNull);
    });

    Future<void> pickDay(WidgetTester tester, String shown, String day) async {
      await tester.tap(find.text(shown));
      await tester.pumpAndSettle();
      await tester.tap(find.text(day));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    }

    Future<void> tapText(WidgetTester tester, String text) async {
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    final changes = <String, Future<void> Function(WidgetTester)>{
      'the start date': (tester) => pickDay(tester, 'Jul 1, 2026', '15'),
      'an end date': (tester) => pickDay(tester, 'No end date', '20'),
      'a weekday': (tester) => tapText(tester, 'Tue'),
      'the schedule type': (tester) => tapText(tester, 'As needed'),
      'a dose time': (tester) async {
        tester.widget<InputChip>(find.byType(InputChip)).onDeleted!();
        await tester.pumpAndSettle();
      },
      'the form': (tester) async {
        await tapText(tester, 'Capsule');
        await tester.tap(find.text('Liquid').last);
        await tester.pumpAndSettle();
      },
      'the colour': (tester) async {
        await tester.tap(find.byType(CircleAvatar).at(1));
        await tester.pumpAndSettle();
      },
      'supply tracking': (tester) => tapText(tester, 'Track supply'),
      'reminders': (tester) => tapText(tester, 'Reminders'),
    };

    for (final MapEntry(key: what, value: change) in changes.entries) {
      testWidgets('going back after changing $what asks', (tester) async {
        await repo.upsertMedication(existing());
        await open(tester, pushed(medicationId: 'm1'));
        await change(tester);
        await tester.pageBack();
        await tester.pumpAndSettle();

        expect(find.text('Discard changes?'), findsOneWidget);
      });
    }

    testWidgets('going back with nothing changed does not ask', (tester) async {
      await repo.upsertMedication(existing());
      await open(tester, pushed(medicationId: 'm1'));
      await tapText(tester, 'Tue');
      await tapText(tester, 'Tue');
      await tester.enterText(find.byType(TextFormField).at(1), '250 mg');
      await tester.enterText(find.byType(TextFormField).at(1), '500 mg');
      await tester.pump();
      await tester.pageBack();
      await tester.pumpAndSettle();

      expectClosed();
    });

    testWidgets('picking the date already shown is not a change',
        (tester) async {
      await open(tester, pushed());
      await pickDay(tester, 'Jul 3, 2026', '3');
      await tester.pageBack();
      await tester.pumpAndSettle();

      expectClosed();
    });

    testWidgets('going back with edits still asks', (tester) async {
      await open(tester, pushed());
      await tester.enterText(find.byType(TextFormField).at(0), 'Amoxicillin');
      await tester.pump();
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.text('Discard changes?'), findsOneWidget);
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expectClosed();
    });
  });
}
