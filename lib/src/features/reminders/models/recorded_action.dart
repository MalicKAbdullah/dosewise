import 'package:dose_wise/src/features/dose_log/models/dose_record.dart';
import 'package:dose_wise/src/features/schedule/models/scheduled_dose.dart';

/// A Take or Skip tapped on a reminder while the app was closed, kept by the
/// platform until it is written into the vault.
final class RecordedAction {
  const RecordedAction({
    required this.dose,
    required this.outcome,
    required this.at,
  });

  final ScheduledDose dose;
  final DoseOutcome outcome;

  /// When the button was tapped.
  final DateTime at;
}
