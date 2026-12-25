import 'dart:async';

import 'package:dose_wise/src/features/dose_log/models/dose_record.dart';
import 'package:dose_wise/src/features/reminders/models/recorded_action.dart';
import 'package:dose_wise/src/features/reminders/models/reminder_issue.dart';
import 'package:dose_wise/src/features/reminders/models/reminder_plan.dart';
import 'package:dose_wise/src/features/reminders/services/local_notification_reminder_service.dart';
import 'package:dose_wise/src/features/reminders/services/reminder_service.dart';
import 'package:dose_wise/src/features/schedule/models/scheduled_dose.dart';
import 'package:flutter/services.dart';

/// Hands the plan to the native reminder chain (`ReminderEngine.kt`), which
/// runs without the app: each alarm shows its reminder and sets the next one.
final class AndroidReminderService implements ReminderService {
  AndroidReminderService(this._notifications);

  static const MethodChannel _channel = MethodChannel('dose_wise/reminders');

  /// Permission prompts and refill alerts, which only happen in the app.
  final LocalNotificationReminderService _notifications;

  final StreamController<void> _recorded = StreamController.broadcast();

  @override
  Future<void> initialize() async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'actionsRecorded') _recorded.add(null);
    });
    await _notifications.initialize();
  }

  @override
  Future<bool> requestPermission() => _notifications.requestPermission();

  @override
  Future<void> sync(ReminderPlan plan) async {
    await _channel.invokeMethod<void>('replacePlan', {
      'timing': plan.timingJson(),
      'names': plan.namesJson(),
    });
    // Only once the chain is in charge, so an updated install is never
    // without reminders in between.
    await _notifications.cancelScheduled();
  }

  @override
  Future<void> cancelAll() async {
    await _channel.invokeMethod<void>('clear');
    await _notifications.cancelAll();
  }

  @override
  Future<void> showRefillAlert({
    required String title,
    required String body,
  }) =>
      _notifications.showRefillAlert(title: title, body: body);

  @override
  Future<List<RecordedAction>> recordedActions() async {
    final actions = await _channel
        .invokeListMethod<Map<Object?, Object?>>('pendingActions');
    return [
      for (final action in actions!)
        RecordedAction(
          dose: ScheduledDose.parseKey(action['dose']! as String),
          outcome: DoseOutcome.values.byName(
            switch (action['outcome']! as String) {
              'take' => 'taken',
              'skip' => 'skipped',
              final other => throw FormatException('Unknown outcome $other'),
            },
          ),
          at: DateTime.fromMillisecondsSinceEpoch(action['at']! as int),
        ),
    ];
  }

  @override
  Future<void> acknowledge(List<RecordedAction> saved) =>
      _channel.invokeMethod<void>('acknowledge', {
        'actions': [
          for (final action in saved)
            {
              'dose': action.dose.key,
              'outcome': switch (action.outcome) {
                DoseOutcome.taken => 'take',
                DoseOutcome.skipped => 'skip',
              },
              'at': action.at.millisecondsSinceEpoch,
            },
        ],
      });

  @override
  Stream<void> get onActionRecorded => _recorded.stream;

  @override
  Future<Set<ReminderIssue>> issues() async {
    final health = (await _channel.invokeMapMethod<String, bool>('health'))!;
    return {
      if (!health['notifications']!) ReminderIssue.notificationsBlocked,
      if (!health['exactAlarms']!) ReminderIssue.exactAlarmsOff,
      if (!health['keptWhenUnused']!) ReminderIssue.pausedWhenUnused,
    };
  }

  @override
  Future<void> openSettings(ReminderIssue issue) =>
      _channel.invokeMethod<void>('openSettings', {
        'page': switch (issue) {
          ReminderIssue.notificationsBlocked => 'notifications',
          ReminderIssue.exactAlarmsOff => 'exactAlarms',
          ReminderIssue.pausedWhenUnused => 'app',
        },
      });
}
