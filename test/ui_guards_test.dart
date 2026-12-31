import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stride_free/l10n.dart';
import 'package:stride_free/models.dart';
import 'package:stride_free/state.dart';
import 'package:stride_free/widgets.dart';

import 'support.dart';

void main() {
  late DeviceManager dev;
  late WorkoutController wc;
  late ProgramStore programs;

  Future<void> open(WidgetTester tester, {HistoryStore? history}) async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    dev = DeviceManager();
    wc = WorkoutController(dev, SettingsStore(), history ?? HistoryStore());
    programs = ProgramStore();
    await pumpApp(tester, wc: wc, programs: programs);
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  WorkoutProgram mine() => WorkoutProgram(
    id: 'mine',
    name: 'Mine',
    segments: [
      Segment(durationSec: 60, speed: 5),
      Segment(durationSec: 90, speed: 8),
    ],
  );

  testWidgets('connecting does not move the start controls', (tester) async {
    await open(tester);
    final before = tester.getTopLeft(find.text(l10n.quickStart));
    await dev.connectDemo();
    await settle(tester);
    expect(find.text(l10n.disconnect), findsOneWidget);
    expect(tester.getTopLeft(find.text(l10n.quickStart)), before);
    await dev.disconnectTreadmill();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('deleting a program asks first', (tester) async {
    await open(tester);
    programs.upsert(mine());
    await tester.tap(find.text(l10n.programs).last);
    await settle(tester);
    await tester.tap(find.text('Mine'));
    await settle(tester);

    await tester.tap(find.byTooltip(l10n.delete));
    await settle(tester);
    await tester.tap(find.text(l10n.cancel));
    await settle(tester);
    expect(programs.custom, hasLength(1));

    await tester.tap(find.byTooltip(l10n.delete));
    await settle(tester);
    await tester.tap(find.text(l10n.delete));
    await settle(tester);
    expect(programs.custom, isEmpty);
  });

  testWidgets('the editor asks before dropping changes and can undo', (
    tester,
  ) async {
    await open(tester);
    programs.upsert(mine());
    await tester.tap(find.text(l10n.programs).last);
    await settle(tester);
    await tester.tap(find.text('Mine'));
    await settle(tester);
    await tester.tap(find.text(l10n.edit));
    await settle(tester);

    // Segments are one-line summaries until tapped.
    expect(find.byType(AdjustControl), findsNothing);
    await tester.tap(find.text(l10n.segmentSummary(2, '01:30', '8.0', 0)));
    await settle(tester);
    expect(find.byType(AdjustControl), findsNWidgets(3));

    await tester.tap(find.byTooltip(l10n.delete));
    await settle(tester);
    expect(find.textContaining('2. '), findsNothing);
    await tester.tap(find.text(l10n.undo));
    await settle(tester);
    expect(find.text(l10n.segmentSummary(2, '01:30', '8.0', 0)), findsOne);

    // Undone: nothing to lose, so back would leave right away. Change it.
    await tester.tap(
      find.bySemanticsLabel(l10n.increaseValue(l10n.speedMetric)),
    );
    await settle(tester);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text(l10n.discardChanges), findsOneWidget);
    await tester.tap(find.text(l10n.cancel));
    await settle(tester);
    expect(find.text(l10n.editProgram), findsOneWidget);
    await tester.tap(find.text(l10n.save));
    await settle(tester);
    expect(programs.custom.single.segments[1].speed, 8.5);
  });

  testWidgets('history tiles choose what the chart shows', (tester) async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    final history = HistoryStore();
    await open(tester, history: history);
    await tester.tap(find.text(l10n.history));
    await settle(tester);
    expect(find.text(l10n.noWorkoutsTitle), findsOneWidget);
    expect(find.byType(MetricTile), findsNothing);

    history.add(
      WorkoutSession(
        id: '1',
        start: DateTime.now(),
        title: 'Run',
        durationSec: 600,
        distanceKm: 1.5,
        kcal: 60,
        maxSpeed: 9,
      ),
    );
    await settle(tester);
    MetricTile tile(String label) =>
        tester.widget<MetricTile>(find.widgetWithText(MetricTile, label));
    expect(tile(l10n.distance).selected, isTrue);
    await tester.tap(find.widgetWithText(MetricTile, l10n.calories));
    await settle(tester);
    expect(tile(l10n.distance).selected, isFalse);
    expect(tile(l10n.calories).selected, isTrue);
  });

  test('numbers use the decimal separator of the app language', () {
    applyLocale(const Locale('tr'));
    expect(6.4.localized(1), '6,4');
    expect(3315.localized(0), '3.315');
    applyLocale(const Locale('en'));
    expect(6.4.localized(1), '6.4');
    applyLocale(const Locale('tr'));
  });
}
