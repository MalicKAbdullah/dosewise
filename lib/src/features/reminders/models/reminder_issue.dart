/// Something in the phone's settings that keeps reminders from arriving on
/// time, most serious first.
enum ReminderIssue {
  /// No reminder can be shown at all.
  notificationsBlocked,

  /// Android may deliver reminders late.
  exactAlarmsOff,

  /// Android stops reminders once the app goes unopened for months.
  pausedWhenUnused,
}
