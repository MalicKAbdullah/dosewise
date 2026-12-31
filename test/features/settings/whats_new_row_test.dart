import 'package:core_theme/core_theme.dart';
import 'package:core_update/core_update.dart';
import 'package:dose_wise/src/core/data/data_key_manager.dart';
import 'package:dose_wise/src/core/data/dose_wise_repository.dart';
import 'package:dose_wise/src/core/providers/app_providers.dart';
import 'package:dose_wise/src/core/store_build.dart';
import 'package:dose_wise/src/features/settings/screens/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../fakes/fakes.dart';

/// Run plain, and with `--dart-define=OFFLYNE_STORE=fdroid`.
void main() {
  testWidgets("Settings opens What's new, above the update check",
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 4000);
    addTearDown(tester.view.reset);
    final repo = DoseWiseRepository(
      fileStore: InMemoryFileStore(),
      keyManager: DataKeyManager(InMemorySecureStorage()),
    );
    await repo.initialize();
    final appearance = await AppearanceController.load();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          reminderServiceProvider.overrideWithValue(FakeReminderService()),
          secureStorageProvider.overrideWithValue(InMemorySecureStorage()),
          appearanceProvider.overrideWithValue(appearance),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    final row = find.text("What's new");
    expect(find.text('Changes in each version'), findsOneWidget);
    if (!kStoreBuild) {
      expect(
        tester.getTopLeft(row).dy,
        lessThan(tester.getTopLeft(find.text('Check on open')).dy),
      );
    }

    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.byType(WhatsNewScreen), findsOneWidget);
    expect(find.text('Version 1.13.2'), findsOneWidget);
    expect(
        find.text(
            'Every dose shows on the days the clocks change, on the right day.'),
        findsOneWidget);
  });
}
