import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stride_free/l10n.dart';
import 'package:stride_free/models.dart';
import 'package:stride_free/state.dart';

import 'support.dart';

void main() {
  testWidgets('workout screen on a small phone, up to the summary', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    final settings = SettingsStore()..appCountdown = false;
    final dev = DeviceManager();
    await dev.connectDemo();
    final wc = WorkoutController(dev, settings, HistoryStore());
    await wc.begin(program: builtInPrograms.first);
    settings.appCountdown = null; // not asked yet
    await pumpApp(tester, wc: wc, size: const Size(360, 640));

    // hitTestable: on screen without scrolling.
    final target = wc.targetSpeed;
    final plus = find
        .bySemanticsLabel(l10n.increaseValue(l10n.speedMetric))
        .hitTestable();
    expect(plus, findsOneWidget);
    await tester.tap(plus);
    expect(wc.targetSpeed, target + settings.speedStep);

    // Secondary values are one tap away and the choice is remembered.
    expect(find.text(l10n.pace), findsNothing);
    settings.setWorkoutDetails(true);
    await tester.pump();
    expect(find.text(l10n.pace), findsOneWidget);
    expect(SettingsStore().workoutDetails, isTrue);

    // The countdown question doesn't interrupt the run; it is asked once,
    // in the summary.
    expect(find.text(l10n.countdownPrompt), findsNothing);
    wc.elapsed = 25;
    await wc.togglePause();
    wc.elapsed = 25;
    wc.finish();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.scrollUntilVisible(
      find.text(l10n.keep),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.ensureVisible(find.text(l10n.keep));
    await tester.pump();
    await tester.tap(find.text(l10n.keep));
    await tester.pump();
    expect(settings.appCountdown, isTrue);
    expect(find.text(l10n.countdownPrompt), findsNothing);

    await dev.disconnectTreadmill();
    await tester.pump(const Duration(seconds: 1));
  });
}
