import 'package:core_theme/core_theme.dart';
import 'package:dose_wise/src/core/utils/calendar_days.dart';
import 'package:dose_wise/src/features/reminders/models/recorded_action.dart';
import 'package:dose_wise/src/features/reminders/models/reminder_issue.dart';
import 'package:dose_wise/src/features/reminders/models/reminder_plan.dart';
import 'package:dose_wise/src/features/reminders/services/notification_action_background.dart';
import 'package:dose_wise/src/features/reminders/services/notification_action_handler.dart';
import 'package:dose_wise/src/features/reminders/services/reminder_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// flutter_local_notifications-backed [ReminderService]: all of it on iOS,
/// and on Android the parts that only happen while the app is open (see
/// `AndroidReminderService`).
///
/// Never construct this in tests — it talks to platform channels. Tests
/// use [NoopReminderService] or a fake.
final class LocalNotificationReminderService implements ReminderService {
  LocalNotificationReminderService({
    FlutterLocalNotificationsPlugin? plugin,
    this.onResponse,
    DateTime Function() clock = DateTime.now,
  })  : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
        _clock = clock;

  /// Status-bar icon: the brand glyph, white on transparent
  /// (`res/drawable/ic_stat_notify.xml`).
  static const String _smallIcon = 'ic_stat_notify';

  /// iOS keeps only the 64 soonest pending notifications of an app, and has
  /// no way to run the app when one fires. Each open refills them.
  static const int _iosPendingLimit = 64;
  static const int _iosHorizonDays = 7;

  static const String _darwinCategory = 'doseActions';

  /// Invoked for responses delivered to the running app (a body tap that
  /// opened the app, or an iOS action tap while foregrounded). Background
  /// action taps go to [notificationActionBackground] instead.
  final void Function(String? actionId, String? payload)? onResponse;

  static const DarwinNotificationDetails _darwinDetails =
      DarwinNotificationDetails(
    interruptionLevel: InterruptionLevel.timeSensitive,
    categoryIdentifier: _darwinCategory,
  );

  final FlutterLocalNotificationsPlugin _plugin;
  final DateTime Function() _clock;

  @override
  Future<void> initialize() async {
    final settings = InitializationSettings(
      android: const AndroidInitializationSettings(_smallIcon),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
        notificationCategories: [
          DarwinNotificationCategory(
            _darwinCategory,
            actions: [
              DarwinNotificationAction.plain(
                NotificationActions.take,
                'Take',
              ),
              DarwinNotificationAction.plain(
                NotificationActions.skip,
                'Skip',
              ),
            ],
          ),
        ],
      ),
    );
    await _plugin.initialize(
      settings,
      onDidReceiveNotificationResponse: (response) =>
          onResponse?.call(response.actionId, response.payload),
      onDidReceiveBackgroundNotificationResponse: notificationActionBackground,
    );
  }

  /// (actionId, payload) of the notification response that launched the
  /// app, if any — so an action tap that had to open the app still gets
  /// applied on startup.
  Future<(String?, String?)?> launchResponse() async {
    final details = await _plugin.getNotificationAppLaunchDetails();
    final response = details?.notificationResponse;
    if (details == null || !details.didNotificationLaunchApp) return null;
    if (response == null) return null;
    return (response.actionId, response.payload);
  }

  @override
  Future<bool> requestPermission() async {
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) {
      return await android.requestNotificationsPermission() ?? false;
    }
    final ios = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    if (ios != null) {
      return await ios.requestPermissions(
            alert: true,
            badge: true,
            sound: true,
          ) ??
          false;
    }
    return false;
  }

  @override
  Future<void> sync(ReminderPlan plan) async {
    tz_data.initializeTimeZones();
    tz.setLocalLocation(
      tz.getLocation(await FlutterTimezone.getLocalTimezone()),
    );
    await _plugin.cancelAll();
    final now = _clock();
    final upcoming = plan.between(now, addDays(now, _iosHorizonDays));
    for (final request in upcoming.take(_iosPendingLimit)) {
      await _plugin.zonedSchedule(
        request.notificationId,
        request.text.title,
        request.text.body,
        tz.TZDateTime.from(request.at, tz.local),
        const NotificationDetails(iOS: _darwinDetails),
        // The plugin requires a value; only Android reads it.
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        payload: NotificationActionHandler.encodePayload(request.dose),
      );
    }
  }

  /// Cancels notifications this plugin has scheduled, along with the copy of
  /// them it keeps on disk. Ones already showing stay.
  Future<void> cancelScheduled() => _plugin.cancelAllPendingNotifications();

  // iOS hands action taps to the app directly, and reports nothing here.
  @override
  Future<List<RecordedAction>> recordedActions() async => const [];

  @override
  Future<void> acknowledge(List<RecordedAction> saved) async {}

  @override
  Stream<void> get onActionRecorded => const Stream.empty();

  @override
  Future<Set<ReminderIssue>> issues() async => const {};

  @override
  Future<void> openSettings(ReminderIssue issue) async {}

  @override
  Future<void> cancelAll() => _plugin.cancelAll();

  static final AndroidNotificationDetails _refillDetails =
      AndroidNotificationDetails(
    'refill_alerts',
    'Refill reminders',
    icon: _smallIcon,
    color: AppAccents.dosewise.light,
    channelDescription: 'When a medication is running low on supply',
    importance: Importance.high,
    priority: Priority.high,
  );

  @override
  Future<void> showRefillAlert({
    required String title,
    required String body,
  }) async {
    await _plugin.show(
      910001,
      title,
      body,
      NotificationDetails(
        android: _refillDetails,
        iOS: const DarwinNotificationDetails(),
      ),
    );
  }
}
