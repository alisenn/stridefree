import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stride_free/devices.dart';
import 'package:stride_free/l10n.dart';
import 'package:stride_free/models.dart';
import 'package:stride_free/screens/workout.dart';
import 'package:stride_free/state.dart';

/// Fake treadmill that records every command in order.
class CommandTreadmill extends Treadmill {
  final commands = <String>[];

  @override
  String get name => 'Commands';
  @override
  Stream<TreadmillData> get data => const Stream.empty();
  @override
  Stream<bool> get connection => const Stream.empty();
  @override
  Future<void> start() async => commands.add('start');
  @override
  Future<void> pause() async => commands.add('pause');
  @override
  Future<void> stop() async => commands.add('stop');
  @override
  Future<void> setSpeed(double kmh) async => commands.add('speed $kmh');
  @override
  Future<void> setIncline(double pct) async => commands.add('incline $pct');
  @override
  Future<void> disconnect() async {}
}

void main() {
  late CommandTreadmill t;
  late DeviceManager dev;
  late WorkoutController wc;

  /// Opens the workout screen with a free run at 3 km/h.
  Future<void> run(
    WidgetTester tester, {
    bool? countdown,
    double limit = 16,
    WorkoutProgram? program,
  }) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    applyLocale(const Locale('en'));
    addTearDown(() => applyLocale(const Locale('tr')));
    SharedPreferences.setMockInitialValues({
      'countdown': false,
      'speedLimit': limit,
    });
    prefs = await SharedPreferences.getInstance();
    t = CommandTreadmill();
    dev = DeviceManager()..treadmill = t;
    final settings = SettingsStore();
    wc = WorkoutController(dev, settings, HistoryStore());
    await wc.begin(program: program);
    if (countdown != false) settings.setAppCountdown(true);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider.value(value: dev),
          ChangeNotifierProvider.value(value: wc),
        ],
        child: const MaterialApp(home: WorkoutScreen()),
      ),
    );
    await tester.pump();
    expect(wc.state, RunState.running);
    t.commands.clear();
  }

  /// Ends the workout so no timer outlives the test.
  Future<void> end(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    wc.finish();
    await tester.pump(const Duration(seconds: 1));
  }

  Finder preset(String label) => find.text(label);

  testWidgets('a big jump up waits for a confirming tap', (tester) async {
    await run(tester);
    await tester.tap(preset('12'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(t.commands, isEmpty);
    expect(wc.targetSpeed, 3.0);

    await tester.tap(find.text(l10n.speedUpConfirm));
    await tester.pump();
    expect(t.commands, ['speed 12.0']);
    await end(tester);
  });

  testWidgets('an unanswered jump goes away and changes nothing', (
    tester,
  ) async {
    await run(tester);
    await tester.tap(preset('12'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(l10n.speedUpConfirm), findsNothing);
    expect(t.commands, isEmpty);
    await end(tester);
  });

  testWidgets('a jump confirmed after pausing is ignored', (tester) async {
    await run(tester);
    await tester.tap(preset('12'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text(l10n.pause));
    await tester.pump();
    await tester.tap(find.text(l10n.speedUpConfirm));
    await tester.pump();
    expect(t.commands, ['pause']);
    expect(wc.targetSpeed, 3.0);
    await end(tester);
  });

  testWidgets('small steps up and any slow-down apply immediately', (
    tester,
  ) async {
    await run(tester);
    await tester.tap(preset('5'));
    await tester.pump();
    expect(t.commands, ['speed 5.0']);

    await wc.setSpeed(12);
    t.commands.clear();
    await tester.pump();
    await tester.tap(preset('3'));
    await tester.pump();
    expect(t.commands, ['speed 3.0']);
    await end(tester);
  });

  testWidgets('speeds above the safety limit are not offered', (tester) async {
    await run(
      tester,
      limit: 9,
      program: WorkoutProgram(
        id: 'p',
        name: 'P',
        segments: [
          Segment(durationSec: 60, speed: 5),
          Segment(durationSec: 60, speed: 12),
        ],
      ),
    );
    expect(preset('8'), findsOneWidget);
    expect(preset('10'), findsNothing);
    expect(preset('12'), findsNothing);
    // The preview shows the speed the belt will really go to.
    expect(find.textContaining('Next: 9.0 km/h'), findsOneWidget);
    await end(tester);
  });

  testWidgets('resume counts down before the belt moves', (tester) async {
    await run(tester);
    await wc.togglePause();
    await wc.togglePause();
    await tester.pump(const Duration(seconds: 2));
    expect(wc.resuming, isTrue);
    expect(t.commands, ['pause']);

    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(wc.state, RunState.running);
    expect(t.commands, ['pause', 'start', 'speed 3.0']);
    await end(tester);
  });

  testWidgets('cancelling the resume countdown keeps the workout paused', (
    tester,
  ) async {
    await run(tester);
    await wc.togglePause();
    await wc.togglePause();
    await tester.pump();
    await tester.tap(find.text(l10n.cancel));
    await tester.pump(const Duration(seconds: 5));
    expect(wc.state, RunState.paused);
    expect(t.commands, ['pause']);
    await end(tester);
  });

  testWidgets('finishing during the resume countdown never starts the belt', (
    tester,
  ) async {
    await run(tester);
    await wc.togglePause();
    await wc.togglePause();
    wc.finish();
    await tester.pump(const Duration(seconds: 5));
    expect(wc.state, RunState.idle);
    expect(t.commands, ['pause', 'stop']);
    await end(tester);
  });

  testWidgets('a disconnect during the resume countdown stays paused', (
    tester,
  ) async {
    await run(tester);
    await wc.togglePause();
    await wc.togglePause();
    dev.treadmill = null;
    await tester.pump(const Duration(seconds: 1));
    expect(wc.state, RunState.paused);
    expect(wc.pausedByDisconnect, isTrue);
    expect(t.commands, ['pause']);
    await end(tester);
  });

  testWidgets('resumes right away when the app countdown is off', (
    tester,
  ) async {
    await run(tester, countdown: false);
    await wc.togglePause();
    await wc.togglePause();
    expect(wc.state, RunState.running);
    expect(t.commands, ['pause', 'start', 'speed 3.0']);
    await end(tester);
  });

  testWidgets('changing the speed while paused is sent only on resume', (
    tester,
  ) async {
    await run(tester, countdown: false);
    await wc.togglePause();
    wc.nudgeSpeed(1);
    expect(wc.targetSpeed, 3.5);
    expect(t.commands, ['pause']);
    await wc.togglePause();
    expect(t.commands, ['pause', 'start', 'speed 3.5']);
    await end(tester);
  });

  testWidgets('the finish dialog says when a workout is too short to save', (
    tester,
  ) async {
    await run(tester);
    await tester.tap(find.text(l10n.finish).last);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(l10n.finishWorkoutTooShort(20)), findsOneWidget);
    await end(tester);
  });
}
