import 'package:dose_wise/src/core/data/app_data.dart';
import 'package:dose_wise/src/core/providers/app_data_provider.dart';
import 'package:dose_wise/src/core/providers/app_providers.dart';
import 'package:dose_wise/src/features/reminders/models/reminder_issue.dart';
import 'package:dose_wise/src/features/reminders/models/reminder_plan.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What currently keeps reminders from working, for someone who has any.
/// Invalidated when the app resumes: the answers live in system settings.
final reminderIssuesProvider =
    AsyncNotifierProvider<ReminderIssuesNotifier, List<ReminderIssue>>(
  ReminderIssuesNotifier.new,
);

final class ReminderIssuesNotifier extends AsyncNotifier<List<ReminderIssue>> {
  /// Set once the user chose to leave "pause app activity if unused" on.
  static const String _keepPauseKey = 'dose_wise_keep_pause_when_unused';

  @override
  Future<List<ReminderIssue>> build() async {
    final now = ref.watch(clockProvider);
    final expectsReminders = ref.watch(
      appDataProvider.select(
        (async) => switch (async.valueOrNull) {
          final AppData data => data.settings.remindersEnabled &&
              ReminderPlan.of(data, now: now()).medications.isNotEmpty,
          null => false,
        },
      ),
    );
    if (!expectsReminders) return const [];
    final found = await ref.watch(reminderServiceProvider).issues();
    final keepsPause =
        await ref.watch(secureStorageProvider).read(key: _keepPauseKey);
    return [
      for (final issue in ReminderIssue.values)
        if (found.contains(issue) &&
            !(issue == ReminderIssue.pausedWhenUnused && keepsPause == 'true'))
          issue,
    ];
  }

  /// Shows Android's permission prompt when it is all that stands between the
  /// user's reminders and the screen. Returns whether they are still blocked.
  Future<bool> askForNotifications() async {
    if (!(await future).contains(ReminderIssue.notificationsBlocked)) {
      return false;
    }
    final granted = await ref.read(reminderServiceProvider).requestPermission();
    ref.invalidateSelf();
    return !granted;
  }

  Future<void> acceptPauseWhenUnused() async {
    await ref
        .read(secureStorageProvider)
        .write(key: _keepPauseKey, value: 'true');
    ref.invalidateSelf();
  }
}
