# How DoseWise works

DoseWise is a Flutter app (Riverpod for state, go_router for navigation, fl_chart for statistics). Encryption, storage, backup, app lock and updates come from [secure-suite-core](https://github.com/MalicKAbdullah/secure-suite-core).

## Schedules

A medication is scheduled at fixed times on chosen weekdays, at fixed times every N days counted from its start date, or as needed. The list of doses is computed from the schedule; only what you take or skip is recorded.

## Reminders

Reminders are kept as schedules, not as a list of dates, so they never run out. One exact alarm is set for the next dose. When it goes off, DoseWise sets the one after it and then shows the reminder. The alarm is set again after a restart, an app update and a clock or time zone change.

The schedules are readable before the phone's first unlock, so reminders work after an overnight restart. They name medicines only by a number. The names are encrypted under a key in Android Keystore. A Take or Skip tapped on a notification is kept until the app has saved it with the rest of your data. A snooze moves a dose by 15 minutes.

## Adherence and supply

Adherence is taken doses divided by doses already due, so a dose later today does not lower today's figure. The streak counts consecutive days with every due dose taken; days with nothing scheduled neither extend nor break it. Taking a dose removes one unit from tracked supply. A medication is low at 5 units unless you set another threshold.

## Storage and backup

All data is one file encrypted with AES-256-GCM under a random key held in the platform keystore. A `.dwbackup` file holds it encrypted under a separate passphrase with an Argon2id-derived key.

## Store build

`flutter build apk --release --dart-define=OFFLYNE_STORE=fdroid` removes the update check, for stores that deliver updates themselves.
