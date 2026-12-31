import 'dart:async';

import 'package:dose_wise/src/core/data/app_data.dart';
import 'package:dose_wise/src/core/data/dose_wise_repository.dart';
import 'package:dose_wise/src/core/providers/app_providers.dart';
import 'package:dose_wise/src/features/backup/services/backup_service.dart';
import 'package:dose_wise/src/features/dose_log/models/dose_record.dart';
import 'package:dose_wise/src/features/medications/models/medication.dart';
import 'package:dose_wise/src/features/medications/models/medication_colors.dart';
import 'package:dose_wise/src/features/profiles/models/profile.dart';
import 'package:dose_wise/src/features/reminders/models/reminder_plan.dart';
import 'package:dose_wise/src/features/reminders/services/notification_action_handler.dart';
import 'package:dose_wise/src/features/schedule/models/scheduled_dose.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final appDataProvider =
    AsyncNotifierProvider<AppDataNotifier, AppData>(AppDataNotifier.new);

/// Owns all mutations. Every mutation persists via the repository, then
/// reschedules reminders to reflect the new data.
final class AppDataNotifier extends AsyncNotifier<AppData> {
  DoseWiseRepository get _repository => ref.read(repositoryProvider);

  @override
  Future<AppData> build() async {
    final recorded = ref
        .read(reminderServiceProvider)
        .onActionRecorded
        .listen((_) => unawaited(_refresh(_takeRecordedActions)));
    ref.onDispose(recorded.cancel);
    await _repository.initialize();
    final data = await _takeRecordedActions();
    await _syncReminders(data);
    return data;
  }

  Future<void> _refresh(Future<AppData> Function() read) async {
    await future;
    await _exclusive(() async {
      final data = await read();
      state = AsyncData(data);
      await _syncReminders(data);
    });
  }

  /// Saves a medication, stamping [Medication.updatedAt] so backup merges
  /// can pick the newer version of a medication edited on two devices.
  ///
  /// An editor passes the medication as it [opened] it. Stock it left
  /// untouched stays as it is now: doses are taken from notifications while
  /// the editor is open.
  Future<void> upsertMedication(Medication medication, {Medication? opened}) =>
      _mutate((repo, data) {
        final current = _medicationIn(data, medication.id);
        final untouched = current != null &&
            opened != null &&
            medication.currentStock == opened.currentStock;
        return repo.upsertMedication(
          _stamped(
            untouched
                ? medication.copyWith(currentStock: current.currentStock)
                : medication,
          ),
        );
      });

  Future<void> deleteMedication(String medicationId) =>
      _mutate((repo, _) => repo.deleteMedication(medicationId));

  /// Archives or restores a medication. Archived medications keep their
  /// history but stop producing doses and reminders.
  Future<void> setArchived(String medicationId, bool archived) =>
      _mutate((repo, data) async {
        final medication = _medicationIn(data, medicationId);
        if (medication == null) return data;
        return repo.upsertMedication(
          _stamped(medication.copyWith(archived: archived)),
        );
      });

  /// Marks a scheduled dose taken or skipped, recording the actual time.
  /// Taking a dose consumes one unit of tracked stock.
  Future<void> markDose(ScheduledDose dose, DoseOutcome outcome) {
    final at = ref.read(clockProvider)();
    return _mutate((repo, _) async {
      await _actionHandler().record(dose, outcome, at: at);
      return repo.data;
    });
  }

  /// Logs a dose of an as-needed medication right now.
  Future<void> logAsNeededDose(Medication medication) {
    final now = ref.read(clockProvider)();
    return _mutate((repo, data) async {
      final current = _medicationIn(data, medication.id);
      if (current == null) return data;
      final update = ref.read(refillServiceProvider).consumeDose(current);
      return repo.saveRecord(
        DoseRecord(
          id: ref.read(uuidProvider).v4(),
          medicationId: current.id,
          scheduledTime: now,
          outcome: DoseOutcome.taken,
          recordedAt: now,
          profileId: current.profileId,
        ),
        medicationUpdate: update == null ? null : _stamped(update),
      );
    });
  }

  /// Removes the taken/skipped record for a dose (undo). Undoing a taken
  /// dose returns one unit of tracked stock.
  Future<void> undoDose(String doseKey) => _mutate((repo, data) async {
        DoseRecord? record;
        for (final r in data.records) {
          if (r.doseKey == doseKey) record = r;
        }
        if (record == null) return data;
        final medication = _medicationIn(data, record.medicationId);
        final update = record.outcome == DoseOutcome.taken && medication != null
            ? ref.read(refillServiceProvider).returnDose(medication)
            : null;
        return repo.deleteRecord(
          doseKey,
          medicationUpdate: update == null ? null : _stamped(update),
        );
      });

  Medication _stamped(Medication medication) =>
      medication.copyWith(updatedAt: ref.read(clockProvider)());

  /// Pushes a due/late dose back (default 15 minutes) — its spot on the
  /// timeline and its reminder move; adherence math is untouched.
  Future<void> snoozeDose(ScheduledDose dose) {
    final now = ref.read(clockProvider)();
    return _mutate(
      (repo, data) => repo.updateSnoozes(
        ref.read(snoozeServiceProvider).snooze(data.snoozes, dose, now),
      ),
    );
  }

  /// Adds [units] to a medication's stock (refill picked up).
  Future<void> refillMedication(String medicationId, int units) =>
      _mutate((repo, data) async {
        final medication = _medicationIn(data, medicationId);
        if (medication == null || units <= 0) return data;
        return repo.upsertMedication(
          _stamped(
            ref.read(refillServiceProvider).refill(medication, units),
          ),
        );
      });

  Future<void> setRemindersEnabled(bool enabled) async {
    if (enabled) {
      await ref.read(reminderServiceProvider).requestPermission();
    }
    await _mutate(
      (repo, data) => repo.updateSettings(
        data.settings.copyWith(remindersEnabled: enabled),
      ),
    );
  }

  /// Creates a profile and switches to it.
  Future<void> addProfile(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    await _mutate((repo, data) async {
      final profile = Profile(
        id: ref.read(uuidProvider).v4(),
        name: trimmed,
        colorValue: MedicationColors
            .palette[data.profiles.length % MedicationColors.palette.length],
      );
      await repo.saveProfile(profile);
      return repo.setActiveProfile(profile.id);
    });
  }

  Future<void> renameProfile(String profileId, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    await _mutate((repo, data) async {
      for (final profile in data.profiles) {
        if (profile.id == profileId) {
          return repo.saveProfile(profile.copyWith(name: trimmed));
        }
      }
      return data;
    });
  }

  /// Deletes a profile and everything belonging to it (medications, dose
  /// history, snoozes). The repository refuses to delete the last one.
  Future<void> deleteProfile(String profileId) =>
      _mutate((repo, _) => repo.deleteProfile(profileId));

  Future<void> switchProfile(String profileId) =>
      _mutate((repo, _) => repo.setActiveProfile(profileId));

  /// Applies a Take/Skip notification action delivered to the running app
  /// (foreground tap or launch-by-notification). Returns the persisted
  /// outcome, or null when the response was not actionable.
  Future<DoseOutcome?> applyNotificationAction({
    required String? actionId,
    required String? payload,
  }) async {
    await future;
    return _exclusive(() async {
      final outcome =
          await _actionHandler().handle(actionId: actionId, payload: payload);
      if (outcome != null) {
        state = AsyncData(_repository.data);
        await _syncReminders(_repository.data);
      }
      return outcome;
    });
  }

  /// Takes in doses marked from notifications while the app was away: on
  /// iOS a background isolate wrote them to the vault, on Android they wait
  /// in the reminder service.
  Future<void> reloadFromDisk() => _refresh(() async {
        await _repository.reload();
        return _takeRecordedActions();
      });

  /// Applies a decrypted backup: merge it into the current state or
  /// replace the state with it (see [BackupService.merge]).
  Future<void> importBackup(AppData imported, {required bool merge}) => _mutate(
        (repo, data) => repo.replaceAll(
          merge ? BackupService.merge(data, imported) : imported,
        ),
      );

  /// Deletes the vault file and encryption key, then starts fresh.
  Future<void> eraseAll() async {
    await future;
    await _exclusive(() async {
      final service = ref.read(reminderServiceProvider);
      await service.cancelAll();
      await service.acknowledge(await service.recordedActions());
      await _repository.eraseAll();
      state = AsyncData(await _repository.initialize());
    });
  }

  static Medication? _medicationIn(AppData data, String id) {
    for (final medication in data.medications) {
      if (medication.id == id) return medication;
    }
    return null;
  }

  /// The one way to write. [change] is handed the data as it is once every
  /// earlier write is done; anything derived from the data belongs inside it,
  /// or a write made in the meantime is lost.
  Future<void> _mutate(
    Future<AppData> Function(DoseWiseRepository repo, AppData data) change,
  ) async {
    await future; // Ensure the repository finished initializing.
    await _exclusive(() async {
      final next = await change(_repository, _repository.data);
      state = AsyncData(next);
      await _syncReminders(next);
    });
  }

  /// Puts the reminders for [data] in force, or none when they are off.
  Future<void> _syncReminders(AppData data) {
    final service = ref.read(reminderServiceProvider);
    return data.settings.remindersEnabled
        ? service.sync(ReminderPlan.of(data, now: ref.read(clockProvider)()))
        : service.cancelAll();
  }

  /// Writes doses marked from notifications into the vault. The platform
  /// keeps each one until told it is saved, so a crash in between repeats
  /// the write rather than losing the dose.
  Future<AppData> _takeRecordedActions() async {
    final service = ref.read(reminderServiceProvider);
    final actions = await service.recordedActions();
    if (actions.isEmpty) return _repository.data;
    final handler = _actionHandler();
    for (final action in actions) {
      await handler.record(action.dose, action.outcome, at: action.at);
    }
    await service.acknowledge(actions);
    return _repository.data;
  }

  NotificationActionHandler _actionHandler() => NotificationActionHandler(
        repository: _repository,
        refillService: ref.read(refillServiceProvider),
        idGenerator: ref.read(uuidProvider).v4,
        clock: ref.read(clockProvider),
      );

  Future<void> _tail = Future.value();

  /// Runs [action] after every write before it. Each write replaces the whole
  /// vault, so two at once would drop one of the changes.
  Future<T> _exclusive<T>(Future<T> Function() action) {
    final run = _tail.then((_) => action());
    // A failed write reaches its own caller and does not block the next.
    _tail = run.then((_) {}, onError: (_) {});
    return run;
  }
}
