<div align="center">

<img src="assets/icon/icon.png" alt="DoseWise icon" width="96">

# DoseWise

Medication reminders for you and the people you care for.

[![Latest release](https://img.shields.io/github/v/release/MalicKAbdullah/dosewise)](https://github.com/MalicKAbdullah/dosewise/releases/latest)
[![MIT licence](https://img.shields.io/github/license/MalicKAbdullah/dosewise)](LICENSE)
[DoseWise on the Offlyne store](https://offlyne-store.vercel.app/dosewise)

</div>

<table>
  <tr>
    <td width="33%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/1-dark.webp"><img src="docs/screenshots/1-light.webp" alt="Today's schedule with a ring showing three of five doses taken and a low supply warning." width="100%"></picture></td>
    <td width="33%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/2-dark.webp"><img src="docs/screenshots/2-light.webp" alt="Adherence over 30 days with a month heatmap of taken and missed days." width="100%"></picture></td>
    <td width="33%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/3-dark.webp"><img src="docs/screenshots/3-light.webp" alt="A dose reminder notification with Take and Skip buttons." width="100%"></picture></td>
  </tr>
  <tr>
    <td align="center">Today's doses</td>
    <td align="center">What you took</td>
    <td align="center">Take or skip</td>
  </tr>
</table>

DoseWise is a free, open-source medication and pill reminder for Android. It tells you when a dose is due, keeps track of what you took and warns you when you are running low. It can also look after a family member's medicines. It is a reminder app, not medical advice.

## Features

- **Schedules**: times on chosen weekdays, every few days, or as needed.
- **Reminders**: at the time you set, even if you don't open the app for weeks. Take or skip right from the notification.
- **Today's list**: what is taken, due, late and still to come, with a 15 minute snooze.
- **Adherence**: 7 and 30 day rates, your streak, a month heatmap and a breakdown per medication.
- **Supply tracking**: counts down as you take doses and warns you when stock is low.
- **Profiles**: keep medicines for other people separate from your own.
- **Doctor report**: export the last 30 or 90 days as a PDF made on the phone.
- **App lock**: a password or fingerprint, with a recovery key.
- **Encrypted backup**: save a backup protected by its own passphrase, by hand or on a schedule.

<table>
  <tr>
    <td width="33%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/4-dark.webp"><img src="docs/screenshots/4-light.webp" alt="A medication's page with its schedule, remaining supply, adherence and recent doses." width="100%"></picture></td>
    <td width="33%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/5-dark.webp"><img src="docs/screenshots/5-light.webp" alt="The list of medications with dose, schedule and supply." width="100%"></picture></td>
    <td width="33%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/6-dark.webp"><img src="docs/screenshots/6-light.webp" alt="Today's doses for a second profile, Rosa." width="100%"></picture></td>
  </tr>
  <tr>
    <td align="center">Supply and history</td>
    <td align="center">Your medication list</td>
    <td align="center">Someone you care for</td>
  </tr>
</table>

## Install

1. On your phone, open the [latest release](https://github.com/MalicKAbdullah/dosewise/releases/latest).
2. Under Assets, download the file named `dosewise-v<version>-arm64-v8a.apk`. It fits most phones made since 2017. If Android says the app is not compatible, download `dosewise-v<version>-universal.apk`.
3. Open the downloaded file. Android says your browser is not allowed to install unknown apps. Tap Settings, allow it, go back and tap Install.
4. Google Play Protect may warn about an app it has not seen or ask to scan it. The source for this app is in this repository if you want to check it first.
5. Open DoseWise, add a medication with its times and allow notifications.
6. The app tells you when a new version is out. Tap the card to download it, then confirm the install. You can switch the check off in Settings.

## Privacy and permissions

Medications, schedules, dose history and profiles stay on the phone in one file encrypted with AES-256-GCM. The key is kept in Android Keystore. So that reminders work before you unlock the phone after a restart, their times are kept in a separate file without medicine names, and the names are encrypted. A reminder shows the medicine name and dose, and with more than one profile the person's name, so others may see it on your lock screen. A report you share is not encrypted.

DoseWise switches off Android's own app backup and phone-to-phone transfer for its files. To keep a copy or move your data, use its encrypted backup.

Network requests:

- If you choose a backup folder that a cloud app syncs, that app uploads the encrypted backup.
- The app asks `api.github.com` for the latest version when it opens. You can switch this off in Settings.
- It downloads an update from GitHub only when you tap to update.

There are no accounts, ads, analytics or crash reporting.

| Permission | Why | Optional |
| --- | --- | --- |
| Internet | Update check and download | Used only for those |
| Notifications | Dose reminders and low supply warnings | Yes, but reminders need it |
| Exact alarms | Show a reminder at the time you set | On Android 12 only |
| Run at boot | Set reminders again after a restart | No |
| Biometrics, fingerprint | Unlock the app | Yes |
| Vibrate | Reminder notifications | No |
| Install packages | Hand a downloaded update to Android's installer | Used only when you update |
| Shared storage | Added to the app by a library that opens a downloaded update. The app never asks for it | Not requested |

## Limits

- It does not give medical advice, check doses or warn about interactions. Do not rely on it as your only safeguard for a critical medicine.
- Some phone makers stop apps in the background to save battery, which can delay a reminder. Android also shows none while the phone is off or after you force stop the app.
- Reminders are notifications, not ringing alarms.
- Releases are for Android only. There is no sync between phones, so a caregiver does not see another person's phone.

## Questions

### Will the reminder arrive at the exact minute?

It is set for the exact minute, and Android wakes the phone for it. Some phone makers still delay apps to save battery, so use an alarm clock as well for a dose where minutes matter.

### Do I need an account or internet?

No account. Reminders work offline. The app goes online only to check for and download updates.

### Can I manage medicines for someone else?

Yes. Add a profile for them. Their reminders appear on your phone.

### Is DoseWise free?

Yes. It is free, open source under the MIT licence, and has no ads or paid tier.

### Is DoseWise a medical device?

No. It is a reminder and record keeping app. Follow your doctor or pharmacist about what to take and when.

## Build from source

You need Flutter 3.41.3 and the Android SDK.

```sh
git clone https://github.com/MalicKAbdullah/dosewise.git
cd dosewise
flutter pub get
flutter test
flutter build apk --release
```

Without `android/key.properties` the release build is signed with your debug key, so it cannot update an installed copy from GitHub.

[How it works](docs/how-it-works.md) describes the design.

## More from Offlyne

- [OpenLock](https://offlyne-store.vercel.app/openlock): Keeps your private apps private. Lock any app with a PIN or fingerprint, keep its notifications private and choose when it locks.
- [Tessera](https://offlyne-store.vercel.app/tessera): Beautiful widgets for your home screen, from clocks and weather to battery and calendar, styled the way you like.
- [Vaultly](https://offlyne-store.vercel.app/vaultly): One safe place for your passwords, passkeys, cards and two-factor codes, ready to fill in when you sign in.
- [Aithra](https://offlyne-store.vercel.app/aithra): A private AI assistant that lives on your phone. Talk to it, ask about your photos and documents, and let it help with everyday tasks.
- [Budgetly](https://offlyne-store.vercel.app/budgetly): A complete picture of your money: spending, budgets, accounts and what you share with friends, all in one place.
- [Reflect](https://offlyne-store.vercel.app/reflect): A private journal for your thoughts, photos and moods over time.
- [Ledgerly](https://offlyne-store.vercel.app/ledgerly): Helps freelancers send invoices, follow payments and see what they earn.

## Licence

[MIT](LICENSE), copyright 2026 Abdullah Malik.
