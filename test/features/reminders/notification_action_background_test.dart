import 'dart:io';

import 'package:core_storage/core_storage.dart';
import 'package:dose_wise/src/core/data/data_key_manager.dart';
import 'package:dose_wise/src/core/data/documents_file_store.dart';
import 'package:dose_wise/src/core/data/dose_wise_repository.dart';
import 'package:dose_wise/src/features/dose_log/models/dose_record.dart';
import 'package:dose_wise/src/features/medications/models/medication.dart';
import 'package:dose_wise/src/features/medications/models/schedule.dart';
import 'package:dose_wise/src/features/reminders/services/notification_action_background.dart';
import 'package:dose_wise/src/features/reminders/services/notification_action_handler.dart';
import 'package:dose_wise/src/features/schedule/models/scheduled_dose.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

/// The isolate that records a Take or Skip while the app is not running, over
/// the real vault file.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory documents;

  setUp(() async {
    documents = await Directory.systemTemp.createTemp('dosewise_bg');
    FlutterSecureStorage.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => documents.path,
    );
  });
  tearDown(() => documents.delete(recursive: true));

  DoseWiseRepository open() => DoseWiseRepository(
        fileStore: DocumentsFileStore(),
        keyManager: const DataKeyManager(
          SecureStorageImpl(FlutterSecureStorage()),
        ),
      );

  final dose = ScheduledDose(medicationId: 'm1', time: DateTime(2026, 7, 3, 8));

  Future<void> seed() async {
    final repo = open();
    await repo.initialize();
    await repo.upsertMedication(
      Medication(
        id: 'm1',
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
      ),
    );
  }

  NotificationResponse tap(String action) => NotificationResponse(
        notificationResponseType:
            NotificationResponseType.selectedNotificationAction,
        actionId: action,
        payload: NotificationActionHandler.encodePayload(dose),
      );

  test('Take is in the vault the next time the app opens it', () async {
    await seed();

    await notificationActionBackground(tap(NotificationActions.take));

    final data = await open().initialize();
    expect(data.records.single.doseKey, dose.key);
    expect(data.records.single.outcome, DoseOutcome.taken);
    expect(data.medications.single.currentStock, 9);
    expect(
      documents.listSync().map((f) => f.uri.pathSegments.last),
      ['dosewise.vault'],
    );
  });

  test('a vault it cannot open is left exactly as it was', () async {
    await seed();
    final file = File('${documents.path}/dosewise.vault');
    final damaged = file.readAsBytesSync()..last ^= 1;
    file.writeAsBytesSync(damaged);

    await notificationActionBackground(tap(NotificationActions.take));

    expect(file.readAsBytesSync(), damaged);
  });
}
