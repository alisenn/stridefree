import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:stride_free/l10n.dart';
import 'package:stride_free/models.dart';
import 'package:stride_free/stats.dart';

WorkoutSession run(DateTime t, double km, {int sec = 1800}) => WorkoutSession(
  id: '${t.millisecondsSinceEpoch}',
  start: t,
  title: 't',
  durationSec: sec,
  distanceKm: km,
  kcal: km * 60,
  maxSpeed: 10,
);

void main() {
  // Wednesday, 18 November 2026
  final now = DateTime(2026, 11, 18, 12);
  final data = [
    run(DateTime(2026, 11, 16, 7), 5), // Mon this week
    run(DateTime(2026, 11, 18, 7), 3), // Wed this week
    run(DateTime(2026, 11, 12, 7), 4), // last week
    run(DateTime(2026, 10, 31, 23, 30), 10), // last day of October
    run(DateTime(2025, 2, 1, 8), 2), // last year
  ];

  test('week', () {
    final w = computePeriod(data, Period.week, 0, now: now);
    expect(w.title, 'Bu hafta');
    expect(w.labels.length, 7);
    expect(w.values(Metric.distance), [5, 0, 3, 0, 0, 0, 0]);
    expect(w.todayIndex, 2);
    final prev = computePeriod(data, Period.week, -1, now: now);
    expect(prev.title, 'Geçen hafta');
    expect(prev.km(), 4);
    expect(prev.todayIndex, -1);
  });

  test('month', () {
    final m = computePeriod(data, Period.month, 0, now: now);
    expect(m.labels.length, 30);
    expect(m.km(), 12);
    expect(m.values(Metric.count)[15], 1); // 16 November
    final oct = computePeriod(data, Period.month, -1, now: now);
    expect(oct.title, 'Ekim');
    expect(oct.labels.length, 31);
    expect(oct.values(Metric.distance).last, 10);
  });

  test('year and all time', () {
    final y = computePeriod(data, Period.year, 0, now: now);
    expect(y.labels.length, 12);
    expect(y.values(Metric.distance)[10], 12); // November
    expect(y.values(Metric.distance)[9], 10); // October
    expect(computePeriod(data, Period.year, -1, now: now).title, '2025');
    final all = computePeriod(data, Period.all, 0, now: now);
    expect(all.labels, ['2025', '2026']);
    expect(all.values(Metric.distance), [2, 22]);
    expect(all.activeDays, 5);
  });

  test('going back from January gives the previous year\'s range', () {
    final m = computePeriod(data, Period.month, -10, now: DateTime(2026, 1, 5));
    expect(m.start, DateTime(2025, 3, 1));
    expect(m.title, 'Mart 2025');
  });

  test('English period titles and labels', () {
    applyLocale(const Locale('en'));
    addTearDown(() => applyLocale(const Locale('tr')));
    final w = computePeriod(data, Period.week, 0, now: now);
    expect(w.title, 'This week');
    expect(w.labels.first, 'Mo');
    final y = computePeriod(data, Period.year, 0, now: now);
    expect(y.labels.first, 'Jan');
    expect(builtInPrograms.first.name, 'Brisk Walk');
    expect(const Goal(GoalType.time, 30).label, '30 min');
  });

  test('Spanish period titles, labels and percent', () {
    applyLocale(const Locale('es'));
    addTearDown(() => applyLocale(const Locale('tr')));
    final w = computePeriod(data, Period.week, 0, now: now);
    expect(w.title, 'Esta semana');
    expect(w.labels.first, 'Lu');
    final y = computePeriod(data, Period.year, 0, now: now);
    expect(y.labels.first, 'ene');
    expect(builtInPrograms.first.name, 'Marcha rápida');
    expect(const Goal(GoalType.time, 30).label, '30 min');
    expect(l10n.percentValue('50'), '50%');
    applyLocale(const Locale('tr'));
    expect(l10n.percentValue('50'), '%50');
  });
}
