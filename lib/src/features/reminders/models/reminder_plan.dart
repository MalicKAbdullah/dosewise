import 'dart:convert';

import 'package:dose_wise/src/core/data/app_data.dart';
import 'package:dose_wise/src/features/medications/models/medication.dart';
import 'package:dose_wise/src/features/medications/models/schedule.dart';
import 'package:dose_wise/src/features/schedule/models/scheduled_dose.dart';
import 'package:dose_wise/src/features/schedule/services/dose_scheduler.dart';

/// A dose and the notification that announces it.
final class ReminderRequest {
  const ReminderRequest({
    required this.dose,
    required this.at,
    required this.text,
  });

  /// The dose as scheduled. A snooze moves [at], never the dose: the record
  /// written for it has to match the schedule.
  final ScheduledDose dose;

  final DateTime at;
  final ReminderText text;

  /// Deterministic 31-bit notification id derived from the dose identity.
  int get notificationId {
    // FNV-1a over the dose key: stable across runs (unlike hashCode).
    var hash = 0x811c9dc5;
    for (final unit in dose.key.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0xFFFFFFFF;
    }
    return hash & 0x7FFFFFFF;
  }
}

/// The words on a medication's reminders.
final class ReminderText {
  /// [profileName] is set when more than one profile exists, so caregivers
  /// can tell whose dose a reminder is for.
  ReminderText.of(Medication medication, {String? profileName})
      : title = profileName == null
            ? 'Time for ${medication.name}'
            : '$profileName — ${medication.name}',
        body = '${medication.dosage} · ${medication.form.label}'.trim();

  final String title;
  final String body;
}

/// Everything there is to remind about, as schedules rather than dates, so it
/// stays right for as long as the medications do.
final class ReminderPlan {
  const ReminderPlan._({
    required this.medications,
    required this.texts,
    required this.snoozes,
    required this.acted,
  });

  /// The plan for [data] across every profile, not just the active one.
  factory ReminderPlan.of(AppData data, {required DateTime now}) {
    final medications = [
      for (final m in data.medications)
        if (m.remindersEnabled &&
            !m.archived &&
            m.schedule.type != ScheduleType.asNeeded)
          m,
    ];
    final ids = {for (final m in medications) m.id};
    final profileNames = data.profiles.length > 1
        ? {for (final p in data.profiles) p.id: p.name}
        : const <String, String>{};
    final actedKeys = {for (final r in data.records) r.doseKey};
    return ReminderPlan._(
      medications: medications,
      texts: {
        for (final m in medications)
          m.id: ReminderText.of(m, profileName: profileNames[m.profileId]),
      },
      snoozes: {
        for (final MapEntry(:key, :value) in data.snoozes.entries)
          if (ids.contains(ScheduledDose.parseKey(key).medicationId) &&
              !actedKeys.contains(key))
            key: value,
      },
      acted: {
        for (final r in data.records)
          if (ids.contains(r.medicationId) &&
              r.scheduledTime.isAfter(now.subtract(_furthestClockShift)))
            r.doseKey,
      },
    );
  }

  /// UTC+14 to UTC-12: the most a wall clock can go back by travelling, and
  /// so the oldest dose that can come round a second time.
  static const Duration _furthestClockShift = Duration(hours: 26);

  final List<Medication> medications;

  /// By medication id.
  final Map<String, ReminderText> texts;

  /// Dose key -> the time the dose was pushed back to.
  final Map<String, DateTime> snoozes;

  /// Keys of doses already taken or skipped.
  final Set<String> acted;

  /// The reminders in `(from, to]`, soonest first.
  List<ReminderRequest> between(DateTime from, DateTime to) {
    ReminderRequest request(ScheduledDose dose, DateTime at) =>
        ReminderRequest(dose: dose, at: at, text: texts[dose.medicationId]!);
    return [
      for (final dose in const DoseScheduler()
          .generate(medications: medications, rangeStart: from, rangeEnd: to))
        if (dose.time.isAfter(from) &&
            !acted.contains(dose.key) &&
            !snoozes.containsKey(dose.key))
          request(dose, dose.time),
      for (final MapEntry(:key, :value) in snoozes.entries)
        if (value.isAfter(from) && !value.isAfter(to))
          request(ScheduledDose.parseKey(key), value),
    ]..sort((a, b) => a.at.compareTo(b.at));
  }

  /// When reminders are due, naming medications only by id: Android keeps
  /// this part where it can be read before the phone's first unlock.
  String timingJson() => jsonEncode({
        'medications': [
          for (final m in medications)
            {
              'id': m.id,
              'startDate': _date(m.startDate),
              if (m.endDate case final end?) 'endDate': _date(end),
              'schedule': m.schedule.toJson(),
            },
        ],
        'snoozes': {
          for (final MapEntry(:key, :value) in snoozes.entries)
            key: value.toIso8601String(),
        },
        'acted': acted.toList(),
      });

  /// What the reminders say, by medication id.
  String namesJson() => jsonEncode({
        for (final MapEntry(:key, :value) in texts.entries)
          key: {'title': value.title, 'body': value.body},
      });

  static String _date(DateTime day) =>
      DateTime(day.year, day.month, day.day).toIso8601String();
}
