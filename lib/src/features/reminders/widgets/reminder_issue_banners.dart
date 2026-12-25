import 'package:core_theme/core_theme.dart';
import 'package:core_ui/core_ui.dart';
import 'package:dose_wise/src/core/providers/app_providers.dart';
import 'package:dose_wise/src/features/reminders/models/reminder_issue.dart';
import 'package:dose_wise/src/features/reminders/providers/reminder_issues_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Says plainly, at the top of Today, what is stopping reminders and how to
/// put it right. Takes no space when nothing is.
final class ReminderIssueBanners extends ConsumerWidget {
  const ReminderIssueBanners({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final issues = ref.watch(reminderIssuesProvider).valueOrNull;
    if (issues == null || issues.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        AppSpacing.md,
        AppSpacing.gutter,
        0,
      ),
      child: Column(
        spacing: AppSpacing.sm,
        children: [for (final issue in issues) _banner(ref, issue)],
      ),
    );
  }

  Widget _banner(WidgetRef ref, ReminderIssue issue) {
    final service = ref.read(reminderServiceProvider);
    return switch (issue) {
      ReminderIssue.notificationsBlocked => AppBanner(
          kind: BannerKind.error,
          title: 'Dose reminders are blocked',
          message: 'DoseWise is not allowed to show notifications, so no '
              'reminder can reach you.',
          actionLabel: 'Allow',
          onAction: () => _allowNotifications(ref),
        ),
      ReminderIssue.exactAlarmsOff => AppBanner(
          kind: BannerKind.error,
          title: 'Dose reminders can be late',
          message: 'Alarms are turned off for DoseWise, so Android may hold '
              'a reminder back for an hour or longer.',
          actionLabel: 'Allow',
          onAction: () => service.openSettings(issue),
        ),
      ReminderIssue.pausedWhenUnused => Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            AppBanner(
              kind: BannerKind.warning,
              title: 'Reminders can stop if you never open DoseWise',
              message: 'After a few months unopened, Android stops the app. To '
                  'prevent that, turn off the switch for unused apps near '
                  'the bottom of its settings page.',
              actionLabel: 'Open',
              onAction: () => service.openSettings(issue),
            ),
            TextButton(
              onPressed: ref
                  .read(reminderIssuesProvider.notifier)
                  .acceptPauseWhenUnused,
              child: const Text('Leave it on'),
            ),
          ],
        ),
    };
  }

  /// Android shows its prompt only until it has been refused; after that the
  /// settings page is the one way back.
  Future<void> _allowNotifications(WidgetRef ref) async {
    final service = ref.read(reminderServiceProvider);
    final blocked =
        await ref.read(reminderIssuesProvider.notifier).askForNotifications();
    if (blocked) await service.openSettings(ReminderIssue.notificationsBlocked);
  }
}
