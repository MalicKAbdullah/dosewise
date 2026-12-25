import 'package:dose_wise/src/features/reminders/models/recorded_action.dart';
import 'package:dose_wise/src/features/reminders/models/reminder_issue.dart';
import 'package:dose_wise/src/features/reminders/models/reminder_plan.dart';

/// Dose notifications. Abstract so tests and widget previews can inject a
/// fake — the platform-backed implementations are only constructed in main().
abstract interface class ReminderService {
  Future<void> initialize();

  /// Asks the OS for notification permission. Returns whether granted.
  Future<bool> requestPermission();

  /// Puts [plan] in force, replacing the one before it.
  Future<void> sync(ReminderPlan plan);

  Future<void> cancelAll();

  /// Shows an immediate "running low — refill" notification.
  Future<void> showRefillAlert({required String title, required String body});

  /// Doses marked from a notification that the vault does not hold yet.
  Future<List<RecordedAction>> recordedActions();

  /// Tells the platform the vault now holds [saved].
  Future<void> acknowledge(List<RecordedAction> saved);

  /// Fires when a dose is marked from a notification while the app runs.
  Stream<void> get onActionRecorded;

  Future<Set<ReminderIssue>> issues();

  /// Opens the system page where [issue] can be put right.
  Future<void> openSettings(ReminderIssue issue);
}

/// Default no-op implementation used outside a real device context.
final class NoopReminderService implements ReminderService {
  const NoopReminderService();

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> requestPermission() async => false;

  @override
  Future<void> sync(ReminderPlan plan) async {}

  @override
  Future<void> cancelAll() async {}

  @override
  Future<void> showRefillAlert({
    required String title,
    required String body,
  }) async {}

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
}
