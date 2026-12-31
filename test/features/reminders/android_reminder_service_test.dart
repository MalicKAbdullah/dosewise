import 'package:dose_wise/src/core/data/app_data.dart';
import 'package:dose_wise/src/features/dose_log/models/dose_record.dart';
import 'package:dose_wise/src/features/medications/models/medication.dart';
import 'package:dose_wise/src/features/medications/models/schedule.dart';
import 'package:dose_wise/src/features/reminders/models/reminder_issue.dart';
import 'package:dose_wise/src/features/reminders/models/reminder_plan.dart';
import 'package:dose_wise/src/features/reminders/services/android_reminder_service.dart';
import 'package:dose_wise/src/features/reminders/services/local_notification_reminder_service.dart';
import 'package:dose_wise/src/features/schedule/models/scheduled_dose.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fakes/fake_notifications_plugin.dart';

/// The method names and keys here are the ones `ReminderChannel.kt` uses.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('dose_wise/reminders');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late FakeNotificationsPlugin plugin;
  late AndroidReminderService service;
  late List<MethodCall> calls;
  Object? reply;
  var failNative = false;

  setUp(() async {
    plugin = FakeNotificationsPlugin();
    calls = plugin.calls;
    reply = null;
    failNative = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (failNative) throw PlatformException(code: 'error');
      calls.add(call);
      return reply;
    });
    service = AndroidReminderService(
      LocalNotificationReminderService(plugin: plugin),
    );
    await service.initialize();
    calls.clear();
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  final plan = ReminderPlan.of(
    AppData(
      medications: [
        Medication(
          id: 'm1',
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
      ],
    ),
    now: DateTime(2026, 7, 3),
  );

  test('a new plan reaches Android before the old alarms are cancelled',
      () async {
    await service.sync(plan);

    expect(
      calls.map((c) => c.method),
      ['replacePlan', 'cancelAllPendingNotifications'],
    );
    expect(calls.first.arguments, {
      'timing': plan.timingJson(),
      'names': plan.namesJson(),
    });
  });

  test('if Android refuses the plan, the earlier alarms stay', () async {
    failNative = true;

    await expectLater(service.sync(plan), throwsA(isA<PlatformException>()));

    expect(calls, isEmpty);
  });

  test('turning reminders off clears the chain and the notifications',
      () async {
    await service.cancelAll();

    expect(calls.map((c) => c.method), ['clear', 'cancelAll']);
  });

  test('taps recorded by Android are read, then handed back as they came',
      () async {
    final at = DateTime(2026, 7, 3, 8, 4).millisecondsSinceEpoch;
    final wire = [
      {'dose': 'm1|2026-07-03T08:00:00.000', 'outcome': 'take', 'at': at},
      {'dose': 'm1|2026-07-02T20:00:00.000', 'outcome': 'skip', 'at': at + 1},
    ];
    reply = wire;

    final actions = await service.recordedActions();
    reply = null;
    await service.acknowledge(actions);

    expect(actions.first.dose.key, 'm1|2026-07-03T08:00:00.000');
    expect(
      actions.first.dose,
      ScheduledDose(medicationId: 'm1', time: DateTime(2026, 7, 3, 8)),
    );
    expect(actions.map((a) => a.outcome), [
      DoseOutcome.taken,
      DoseOutcome.skipped,
    ]);
    expect(actions.first.at, DateTime(2026, 7, 3, 8, 4));
    expect(calls.map((c) => c.method), ['pendingActions', 'acknowledge']);
    // Android drops an action only when all three fields match its own.
    expect(calls.last.arguments, {'actions': wire});
  });

  test('a tap recorded while the app is open is announced', () async {
    final announced = expectLater(service.onActionRecorded, emits(null));

    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec()
          .encodeMethodCall(const MethodCall('actionsRecorded')),
      null,
    );

    await announced;
  });

  test('each thing blocking reminders is reported', () async {
    reply = {
      'notifications': true,
      'exactAlarms': true,
      'keptWhenUnused': true,
    };
    expect(await service.issues(), isEmpty);

    reply = {
      'notifications': false,
      'exactAlarms': true,
      'keptWhenUnused': true,
    };
    expect(await service.issues(), {ReminderIssue.notificationsBlocked});

    reply = {
      'notifications': true,
      'exactAlarms': false,
      'keptWhenUnused': false,
    };
    expect(await service.issues(), {
      ReminderIssue.exactAlarmsOff,
      ReminderIssue.pausedWhenUnused,
    });
  });

  test('each issue opens its own settings page', () async {
    for (final issue in ReminderIssue.values) {
      await service.openSettings(issue);
    }

    expect(
      [for (final c in calls) (c.arguments as Map)['page']],
      [
        for (final issue in ReminderIssue.values)
          switch (issue) {
            ReminderIssue.notificationsBlocked => 'notifications',
            ReminderIssue.exactAlarmsOff => 'exactAlarms',
            ReminderIssue.pausedWhenUnused => 'app',
          },
      ],
    );
  });
}
