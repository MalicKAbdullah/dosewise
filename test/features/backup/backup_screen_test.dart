import 'dart:io';

import 'package:dose_wise/src/core/app_info.dart';
import 'package:dose_wise/src/core/data/app_data.dart';
import 'package:dose_wise/src/core/data/data_key_manager.dart';
import 'package:dose_wise/src/core/data/dose_wise_repository.dart';
import 'package:dose_wise/src/core/providers/app_data_provider.dart';
import 'package:dose_wise/src/core/providers/app_providers.dart';
import 'package:dose_wise/src/features/backup/screens/backup_screen.dart';
import 'package:dose_wise/src/features/medications/models/medication.dart';
import 'package:dose_wise/src/features/medications/models/schedule.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fakes/fakes.dart';

/// The system file dialog; [path] is what the user picks.
class _Picker extends FilePicker {
  String? path;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async =>
      path == null
          ? null
          : FilePickerResult(
              [PlatformFile(name: 'b.dwbackup', path: path, size: 0)],
            );
}

const _passphrase = 'long backup passphrase';

Medication _med(String id, String name) => Medication(
      id: id,
      name: name,
      dosage: '5 mg',
      form: MedicationForm.tablet,
      colorValue: 0,
      startDate: DateTime(2026, 6, 1),
      schedule: const Schedule.weekly(
        times: [DoseTime(hour: 8, minute: 0)],
        weekdays: {1, 2, 3, 4, 5, 6, 7},
      ),
    );

/// One installed app: its own vault and reminders.
final class _Phone {
  _Phone(this.repo, this.container, this.reminders);

  final DoseWiseRepository repo;
  final ProviderContainer container;
  final FakeReminderService reminders;

  List<String> get names => [for (final m in repo.data.medications) m.name];
}

void main() {
  late Directory temp;
  late _Picker picker;
  late List<String> shared;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('dosewise_backup');
    FilePicker.platform = picker = _Picker();
    shared = [];
  });
  tearDown(() => temp.delete(recursive: true));

  Future<_Phone> phone(List<Medication> medications) async {
    final repo = DoseWiseRepository(
      fileStore: InMemoryFileStore(),
      keyManager: DataKeyManager(InMemorySecureStorage()),
    );
    await repo.initialize();
    for (final m in medications) {
      await repo.upsertMedication(m);
    }
    final reminders = FakeReminderService();
    final container = ProviderContainer(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        reminderServiceProvider.overrideWithValue(reminders),
        keyDerivationProvider.overrideWithValue(FakeKeyDerivation()),
        appVersionProvider.overrideWith((ref) async => '1.13.1'),
        clockProvider.overrideWithValue(() => DateTime(2026, 7, 3, 9)),
      ],
    );
    return _Phone(repo, container, reminders);
  }

  Future<String> backupFile(AppData data, {String name = 'b'}) async {
    final source = await phone([]);
    final json = await source.container
        .read(backupServiceProvider)
        .export(data: data, passphrase: _passphrase);
    source.container.dispose();
    final file = File('${temp.path}/$name.dwbackup')..writeAsStringSync(json);
    return file.path;
  }

  /// The screen reads and writes real files, which only move while the real
  /// event loop runs.
  Future<void> waitFor(WidgetTester tester, bool Function() done) async {
    final patience = Stopwatch()..start();
    while (!done()) {
      if (patience.elapsed > const Duration(seconds: 20)) {
        fail('Never happened');
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> waitForText(WidgetTester tester, String text) =>
      waitFor(tester, () => find.textContaining(text).evaluate().isNotEmpty);

  Future<void> open(WidgetTester tester, _Phone target) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(target.container.dispose);
    await target.container.read(appDataProvider.future);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: target.container,
        child: const MaterialApp(home: BackupScreen()),
      ),
    );
  }

  Future<void> pick(
    WidgetTester tester,
    String path, {
    String passphrase = _passphrase,
  }) async {
    picker.path = path;
    await tester.tap(find.text('Import backup file'));
    await waitForText(tester, 'Passphrase for this file');
    await tester.enterText(find.byType(TextField).last, passphrase);
    await tester.tap(find.text('Open'));
  }

  Future<void> export(
    WidgetTester tester,
    String first,
    String second,
  ) async {
    await tester.enterText(find.byType(TextField).at(0), first);
    await tester.enterText(find.byType(TextField).at(1), second);
    await tester.tap(find.text('Export encrypted backup'));
    await tester.pump();
  }

  void mockShare(WidgetTester tester, String? Function(String path) onShare) {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => temp.path,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/share'),
      (call) async {
        final path =
            ((call.arguments as Map)['paths'] as List).single as String;
        return onShare(path);
      },
    );
  }

  testWidgets('a shared backup restores the medications on another phone',
      (tester) async {
    mockShare(tester, (path) {
      shared.add(File(path).readAsStringSync());
      return 'ok';
    });
    await open(tester, await phone([_med('a', 'Metformin')]));

    await export(tester, _passphrase, _passphrase);
    await waitFor(
      tester,
      () => shared.isNotEmpty && temp.listSync().isEmpty,
    );

    expect(shared.single, isNot(contains('Metformin')));
    final file = File('${temp.path}/sent.dwbackup')
      ..writeAsStringSync(shared.single);

    final other = await phone([]);
    await tester.pumpWidget(const SizedBox());
    await open(tester, other);
    await pick(tester, file.path);
    await waitForText(tester, 'This backup contains 1 medication');
    await tester.tap(find.text('Replace'));
    await waitForText(tester, 'Data replaced from backup');

    expect(other.names, ['Metformin']);
    expect(other.reminders.plan!.medications.single.name, 'Metformin');
  });

  testWidgets('a short or mistyped passphrase shares nothing', (tester) async {
    mockShare(tester, (path) {
      shared.add(path);
      return 'ok';
    });
    await open(tester, await phone([_med('a', 'Metformin')]));

    await export(tester, 'short', 'short');
    expect(find.text('Use at least 8 characters'), findsOneWidget);
    await export(tester, _passphrase, '${_passphrase}x');
    expect(find.text('Passphrases do not match'), findsOneWidget);

    expect(shared, isEmpty);
  });

  testWidgets('a failed share is reported', (tester) async {
    mockShare(tester, (_) => throw PlatformException(code: 'no-share'));
    await open(tester, await phone([_med('a', 'Metformin')]));

    await export(tester, _passphrase, _passphrase);

    await waitForText(tester, 'Could not create the backup');
  });

  testWidgets('merge adds the backup to what is already here', (tester) async {
    final path = await backupFile(
      AppData.defaults().copyWith(medications: [_med('b', 'Lisinopril')]),
    );
    final target = await phone([_med('a', 'Metformin')]);
    await open(tester, target);

    await pick(tester, path);
    await waitForText(tester, 'Restore backup');
    await tester.tap(find.text('Merge'));
    await waitForText(tester, 'Backup merged into your data');

    expect(target.names, ['Lisinopril', 'Metformin']);
    expect(
      target.reminders.plan!.medications.map((m) => m.id).toSet(),
      {'a', 'b'},
    );
  });

  testWidgets('cancelling the preview changes nothing', (tester) async {
    final path = await backupFile(
      AppData.defaults().copyWith(medications: [_med('b', 'Lisinopril')]),
    );
    final target = await phone([_med('a', 'Metformin')]);
    await open(tester, target);

    await pick(tester, path);
    await waitForText(tester, 'Restore backup');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(target.names, ['Metformin']);
  });

  testWidgets('a wrong passphrase or a wrong file changes nothing',
      (tester) async {
    final good = await backupFile(
      AppData.defaults().copyWith(medications: [_med('b', 'Lisinopril')]),
    );
    final cut = File('${temp.path}/cut.dwbackup')
      ..writeAsStringSync(File(good).readAsStringSync().substring(0, 40));
    final newer = File('${temp.path}/newer.dwbackup')
      ..writeAsStringSync(
        File(good)
            .readAsStringSync()
            .replaceFirst('"formatVersion":2', '"formatVersion":99'),
      );
    final target = await phone([_med('a', 'Metformin')]);
    await open(tester, target);

    for (final (path, passphrase, message) in [
      (good, 'not the passphrase', 'Wrong passphrase for this backup'),
      (cut.path, _passphrase, 'Not a DoseWise backup file'),
      (newer.path, _passphrase, 'needs a newer version of DoseWise'),
      ('${temp.path}/gone.dwbackup', '', 'Could not read that file'),
    ]) {
      if (passphrase.isEmpty) {
        picker.path = path;
        await tester.tap(find.text('Import backup file'));
      } else {
        await pick(tester, path, passphrase: passphrase);
      }
      await waitForText(tester, message);
      ScaffoldMessenger.of(tester.element(find.byType(BackupScreen)))
          .removeCurrentSnackBar();
      await tester.pumpAndSettle();
      expect(target.names, ['Metformin'], reason: message);
    }
  });
}
