import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stride_free/l10n.dart';
import 'package:stride_free/main.dart';
import 'package:stride_free/screens/workout.dart';
import 'package:stride_free/state.dart';

/// Pumps the whole app in English on a [size] screen. If [wc] has a running
/// workout, its screen is opened.
Future<void> pumpApp(
  WidgetTester tester, {
  Size size = const Size(400, 900),
  required WorkoutController wc,
  ProgramStore? programs,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  // Static: a test that ended with the screen open leaves it set.
  WorkoutScreen.isOpen.value = false;
  applyLocale(const Locale('en'));
  addTearDown(() => applyLocale(const Locale('tr')));
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: wc.settings),
        ChangeNotifierProvider.value(value: wc.history),
        ChangeNotifierProvider.value(value: wc.dev),
        ChangeNotifierProvider.value(value: wc),
        ChangeNotifierProvider.value(value: programs ?? ProgramStore()),
      ],
      child: const StrideFreeApp(),
    ),
  );
  await tester.pump();
  if (!wc.active) return;
  await tester.tap(find.byTooltip(l10n.backToWorkout));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}
