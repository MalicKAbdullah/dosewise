import 'package:dose_wise/src/core/data/app_data.dart';
import 'package:dose_wise/src/features/medications/models/medication.dart';
import 'package:dose_wise/src/features/medications/models/schedule.dart';
import 'package:dose_wise/src/features/reminders/models/reminder_plan.dart';
import 'package:dose_wise/src/features/reminders/services/local_notification_reminder_service.dart';
import 'package:dose_wise/src/features/reminders/services/notification_action_handler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fakes/fake_notifications_plugin.dart';

/// iOS holds a list of dated notifications, refilled on each open.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final now = DateTime(2026, 7, 3, 9);
  late FakeNotificationsPlugin plugin;

  setUp(() {
    plugin = FakeNotificationsPlugin();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('flutter_timezone'),
      (_) async => 'Asia/Karachi',
    );
  });

  Medication med(String id, List<int> hours) => Medication(
        id: id,
        name: 'Med $id',
        dosage: '500 mg',
        form: MedicationForm.tablet,
        colorValue: 0,
        startDate: DateTime(2026, 6, 1),
        schedule: Schedule.weekly(
          times: [for (final h in hours) DoseTime(hour: h, minute: 0)],
          weekdays: const {1, 2, 3, 4, 5, 6, 7},
        ),
      );

  Future<void> sync(List<Medication> medications) =>
      LocalNotificationReminderService(plugin: plugin, clock: () => now).sync(
        ReminderPlan.of(AppData(medications: medications), now: now),
      );

  test('schedules the coming week, each notification naming its dose',
      () async {
    await sync([
      med('a', [8, 20]),
    ]);

    expect(plugin.scheduled, hasLength(14));
    final first = plugin.scheduled.first;
    expect(first.title, 'Time for Med a');
    expect(first.body, '500 mg · Tablet');
    expect(first.at.location.name, 'Asia/Karachi');
    expect(first.at.isAtSameMomentAs(DateTime(2026, 7, 3, 20)), isTrue);
    final dose = NotificationActionHandler.decodePayload(first.payload)!;
    expect(dose.medicationId, 'a');
    expect(dose.time, DateTime(2026, 7, 3, 20));
    expect(plugin.scheduled.map((s) => s.id).toSet(), hasLength(14));
  });

  test('keeps the 64 soonest when there are more', () async {
    await sync([
      for (var i = 0; i < 6; i++) med('$i', [8, 20]),
    ]);

    expect(plugin.scheduled, hasLength(64));
    final last = plugin.scheduled.last.at;
    expect(last.isBefore(DateTime(2026, 7, 9)), isTrue);
    expect(
      plugin.scheduled.first.at.isAtSameMomentAs(DateTime(2026, 7, 3, 20)),
      isTrue,
    );
  });

  test('a new plan replaces the old notifications', () async {
    await sync([
      med('a', [8]),
    ]);
    await sync([
      med('b', [8]),
    ]);

    expect(plugin.scheduled, hasLength(7));
    expect(plugin.scheduled.map((s) => s.title).toSet(), {'Time for Med b'});
  });

  test('a tap while running reaches the app, and so does the launching tap',
      () async {
    final heard = <(String?, String?)>[];
    final service = LocalNotificationReminderService(
      plugin: plugin,
      onResponse: (action, payload) => heard.add((action, payload)),
    );
    await service.initialize();
    const response = NotificationResponse(
      notificationResponseType:
          NotificationResponseType.selectedNotificationAction,
      actionId: NotificationActions.take,
      payload: 'dose',
    );

    plugin.onResponse!(response);
    expect(heard, [('take', 'dose')]);

    expect(await service.launchResponse(), isNull);
    plugin.launchDetails = const NotificationAppLaunchDetails(
      false,
      notificationResponse: response,
    );
    expect(await service.launchResponse(), isNull);
    plugin.launchDetails = const NotificationAppLaunchDetails(
      true,
      notificationResponse: response,
    );
    expect(await service.launchResponse(), ('take', 'dose'));
  });
}
