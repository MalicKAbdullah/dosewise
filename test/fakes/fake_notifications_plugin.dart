import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;

/// One notification handed to the system to show later.
typedef Scheduled = ({
  int id,
  String? title,
  String? body,
  tz.TZDateTime at,
  String? payload,
});

/// The notifications plugin: holds what is scheduled, and records the calls
/// that drop notifications.
final class FakeNotificationsPlugin extends Fake
    implements FlutterLocalNotificationsPlugin {
  final List<MethodCall> calls = [];
  final List<Scheduled> scheduled = [];
  final List<String?> shown = [];
  DidReceiveNotificationResponseCallback? onResponse;
  NotificationAppLaunchDetails? launchDetails;

  @override
  Future<bool?> initialize(
    InitializationSettings initializationSettings, {
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback?
        onDidReceiveBackgroundNotificationResponse,
  }) async {
    onResponse = onDidReceiveNotificationResponse;
    return true;
  }

  @override
  Future<void> cancelAll() async {
    calls.add(const MethodCall('cancelAll'));
    scheduled.clear();
  }

  @override
  Future<void> cancelAllPendingNotifications() async {
    calls.add(const MethodCall('cancelAllPendingNotifications'));
    scheduled.clear();
  }

  @override
  Future<void> zonedSchedule(
    int id,
    String? title,
    String? body,
    tz.TZDateTime scheduledDate,
    NotificationDetails notificationDetails, {
    required AndroidScheduleMode androidScheduleMode,
    String? payload,
    DateTimeComponents? matchDateTimeComponents,
  }) async {
    scheduled.add(
      (id: id, title: title, body: body, at: scheduledDate, payload: payload),
    );
  }

  @override
  Future<void> show(
    int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails, {
    String? payload,
  }) async {
    shown.add(title);
  }

  @override
  Future<NotificationAppLaunchDetails?>
      getNotificationAppLaunchDetails() async => launchDetails;
}
