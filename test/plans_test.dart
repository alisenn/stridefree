import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stride_free/plans.dart';
import 'package:stride_free/state.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  test('every plan has 28 days, unique ids and valid segments', () {
    for (final plan in builtInPlans) {
      expect(plan.days.length, 28, reason: plan.id);
      expect(plan.workoutDays, greaterThanOrEqualTo(18), reason: plan.id);
      final ids = <String>{};
      for (var d = 1; d <= 28; d++) {
        final p = plan.days[d - 1];
        if (p == null) continue;
        expect(p.id, planDayProgramId(plan.id, d));
        expect(ids.add(p.id), isTrue);
        expect(parsePlanDay(p.id), (plan.id, d));
        expect(p.totalSec, inInclusiveRange(15 * 60, 60 * 60), reason: p.name);
        for (final s in p.segments) {
          expect(s.speed, inInclusiveRange(1, 20));
          expect(s.incline, inInclusiveRange(0, 15));
        }
      }
      expect(planById(plan.id), isNotNull);
    }
  });

  test('walk to run ends with a 20-minute run on day 28', () {
    final last = planById('w2r')!.days[27]!;
    expect(
      last.segments.any((s) => s.durationSec == 1200 && s.speed >= 8),
      isTrue,
    );
  });

  test('finishing 80% of a plan day ticks it; less does not', () {
    final store = ProgramStore();
    final day1 = planById('w2r')!.days[0]!;
    store.onWorkoutFinished(day1, (day1.totalSec * 0.5).round());
    expect(store.doneDays('w2r'), isEmpty);
    store.onWorkoutFinished(day1, (day1.totalSec * 0.8).round());
    expect(store.doneDays('w2r'), {1});
    expect(store.nextDay('w2r'), 2);

    // Kayıt kalıcı olmalı
    final again = ProgramStore();
    expect(again.doneDays('w2r'), {1});
  });

  test('normal programs do not touch plans; reset clears', () {
    final store = ProgramStore();
    store.onWorkoutFinished(null, 9999);
    expect(store.planDone, isEmpty);
    for (var d = 1; d <= 28; d++) {
      store.setDayDone('incline', d, true);
    }
    expect(store.nextDay('incline'), isNull);
    store.resetPlan('incline');
    expect(store.nextDay('incline'), 1);
  });
}
