import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stride_free/l10n.dart';
import 'package:stride_free/main.dart';
import 'package:stride_free/screens/history.dart';
import 'package:stride_free/screens/workout.dart';
import 'package:stride_free/state.dart';

/// A running workout can be minimized: the app stays usable, a mini bar leads
/// back to it, risky settings are locked, and the summary still appears when
/// the workout ends while minimized.
void main() {
  testWidgets('minimize a workout, browse, come back and finish', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({'lang': 'en', 'countdown': false});
    prefs = await SharedPreferences.getInstance();
    final settings = SettingsStore()..applyLanguage();
    addTearDown(() => applyLocale(const Locale('tr')));
    final history = HistoryStore();
    final devices = DeviceManager();
    final workout = WorkoutController(devices, settings, history);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider.value(value: history),
          ChangeNotifierProvider.value(value: devices),
          ChangeNotifierProvider.value(value: workout),
          ChangeNotifierProvider(create: (_) => ProgramStore()),
        ],
        child: const StrideFreeApp(),
      ),
    );
    await tester.pump();

    await devices.connectDemo();
    await tester.pump();
    expect(find.text(l10n.disconnect), findsOneWidget);

    // Start a free run: the workout screen opens.
    await tester.tap(find.text(l10n.start));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(WorkoutScreen.isOpen.value, isTrue);
    expect(workout.active, isTrue);

    // Minimize: back on the tabs, workout still running, mini bar visible.
    await tester.tap(find.byTooltip(l10n.minimize));
    await tester.pump(const Duration(seconds: 1));
    expect(WorkoutScreen.isOpen.value, isFalse);
    expect(workout.active, isTrue);
    expect(find.byType(ActiveWorkoutBar), findsOneWidget);
    expect(find.byTooltip(l10n.backToWorkout), findsOneWidget);
    // Start turned into "Back to workout"; disconnect is hidden mid-workout.
    expect(find.text(l10n.backToWorkout), findsOneWidget);
    expect(find.text(l10n.disconnect), findsNothing);

    // Profile: language and import are locked while the workout runs.
    await tester.tap(find.text(l10n.profile));
    await tester.pump(const Duration(milliseconds: 500));
    ListTile tileOf(String title) => tester.widget<ListTile>(
      find.ancestor(of: find.text(title), matching: find.byType(ListTile)),
    );
    expect(find.text(l10n.notDuringWorkout), findsWidgets);
    expect(tileOf('English').enabled, isFalse);
    await tester.scrollUntilVisible(
      find.text(l10n.importBackUpData),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(tileOf(l10n.importBackUpData).enabled, isFalse);

    // The mini bar leads back to the running workout.
    await tester.tap(find.byTooltip(l10n.backToWorkout));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(WorkoutScreen.isOpen.value, isTrue);

    // Minimize again and let the workout end while minimized: the summary
    // is shown from the main screen.
    await tester.tap(find.byTooltip(l10n.minimize));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    // The controller measures time with the real clock and workouts under
    // 20 s are not saved: pause (which fixes the clock), then pretend it ran
    // long enough.
    await workout.togglePause();
    await tester.pump();
    workout.elapsed = 25;
    workout.finish();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(workout.active, isFalse);
    expect(find.byType(SessionDetailScreen), findsOneWidget);
    // The mini bar is gone (it would sit under the summary otherwise).
    expect(
      find.byTooltip(l10n.backToWorkout, skipOffstage: false),
      findsNothing,
    );

    await devices.disconnectTreadmill();
    await tester.pump(const Duration(seconds: 1));
  });
}
