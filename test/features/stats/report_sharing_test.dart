import 'dart:convert';
import 'dart:io';

import 'package:dose_wise/src/core/data/data_key_manager.dart';
import 'package:dose_wise/src/core/data/dose_wise_repository.dart';
import 'package:dose_wise/src/core/providers/app_providers.dart';
import 'package:dose_wise/src/features/medications/models/medication.dart';
import 'package:dose_wise/src/features/medications/models/schedule.dart';
import 'package:dose_wise/src/features/stats/screens/stats_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fakes/fakes.dart';
import '../../helpers/pdf_test_fonts.dart';

void main() {
  late Directory temp;

  setUp(() async => temp = await Directory.systemTemp.createTemp('dosewise'));
  tearDown(() => temp.delete(recursive: true));

  /// Opens Stats over one medication and hands each share to [onShare].
  Future<void> open(
    WidgetTester tester,
    void Function(Map<Object?, Object?>) onShare,
  ) async {
    final repo = DoseWiseRepository(
      fileStore: InMemoryFileStore(),
      keyManager: DataKeyManager(InMemorySecureStorage()),
    );
    await tester.runAsync(() async {
      await repo.initialize();
      await repo.upsertMedication(
        Medication(
          id: 'a',
          name: 'Metformin',
          dosage: '500 mg',
          form: MedicationForm.tablet,
          colorValue: 0,
          startDate: DateTime(2026, 7, 1),
          schedule: const Schedule.weekly(
            times: [DoseTime(hour: 8, minute: 0)],
            weekdays: {1, 2, 3, 4, 5, 6, 7},
          ),
        ),
      );
    });
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => temp.path,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/share'),
      (call) async {
        onShare(call.arguments as Map<Object?, Object?>);
        return 'ok';
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          reminderServiceProvider.overrideWithValue(FakeReminderService()),
          clockProvider.overrideWithValue(() => DateTime(2026, 7, 3, 9)),
        ],
        child: const MaterialApp(home: StatsScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the shared report names the medications', (tester) async {
    final shares = <Map<Object?, Object?>>[];
    await open(tester, shares.add);

    await tester.tap(find.byTooltip('Share report'));
    await tester.pumpAndSettle();

    expect(shares.single['text'], contains('Metformin'));
  });

  testWidgets('the PDF report is shared as a PDF and not left behind',
      (tester) async {
    final headers = <String>[];
    await open(tester, (share) {
      final path = (share['paths']! as List).single as String;
      headers.add(latin1.decode(File(path).readAsBytesSync().sublist(0, 5)));
    });

    // The test binding answers asset requests synchronously, which
    // `Future.wait` in the font loader cannot take; devices answer later.
    final fonts = loadTestFonts();
    tester.binding.defaultBinaryMessenger.setMockMessageHandler(
      'flutter/assets',
      (message) async {
        final key = utf8.decode(Uint8List.sublistView(message!));
        final font = key.contains('SemiBold')
            ? fonts.semiBold
            : key.contains('Bold')
                ? fonts.bold
                : fonts.regular;
        return ByteData.sublistView(font);
      },
    );
    await tester.tap(find.byTooltip('Export report (PDF)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Last 30 days'));
    // The document is rendered on another isolate and written to a real file.
    final patience = Stopwatch()..start();
    while (headers.isEmpty || temp.listSync().isNotEmpty) {
      if (patience.elapsed > const Duration(seconds: 20)) fail('No PDF');
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }

    expect(headers, ['%PDF-']);
  });
}
