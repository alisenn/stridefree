// 28 günlük planlar: her gün bir program ya da dinlenme günü.
// Plan ilerlemesi ProgramStore'da tutulur (bkz. state.dart).
import 'l10n.dart';
import 'models.dart';

class TrainingPlan {
  final String id;
  final String name;
  final String description;

  /// 28 eleman; null = dinlenme günü.
  final List<WorkoutProgram?> days;

  const TrainingPlan({
    required this.id,
    required this.name,
    required this.description,
    required this.days,
  });

  int get workoutDays => days.where((d) => d != null).length;
}

/// Plan gününün program kimliği: `plan_{planId}_d{gün}` (gün 1'den başlar).
String planDayProgramId(String planId, int day) => 'plan_${planId}_d$day';

/// Program bir plan gününe aitse (planId, gün) döndürür.
(String, int)? parsePlanDay(String programId) {
  final m = RegExp(r'^plan_(.+)_d(\d+)$').firstMatch(programId);
  if (m == null) return null;
  return (m.group(1)!, int.parse(m.group(2)!));
}

List<Segment> _rw(int reps, int runSec, double run, int walkSec, double walk) =>
    [
      for (var i = 0; i < reps; i++) ...[
        Segment(durationSec: runSec, speed: run),
        Segment(durationSec: walkSec, speed: walk),
      ],
    ];

WorkoutProgram _day(
  String planId,
  int day,
  String title,
  String desc,
  List<Segment> main, {
  double warm = 5.0,
  double cool = 4.5,
}) => WorkoutProgram(
  id: planDayProgramId(planId, day),
  name: tx('Gün $day · $title', 'Day $day · $title'),
  description: desc,
  builtIn: true,
  segments: [
    Segment(durationSec: 300, speed: warm),
    ...main,
    Segment(durationSec: 300, speed: cool),
  ],
);

/// Yürüyüşten koşuya: koşu aralıkları her hafta uzar, 28. gün 20 dk kesintisiz koşu.
TrainingPlan _walkToRun() {
  const id = 'w2r';
  final days = List<WorkoutProgram?>.filled(28, null);

  WorkoutProgram easyWalk(int d) => _day(
    id,
    d,
    tx('Rahat yürüyüş', 'Easy walk'),
    tx(
      '25 dk tempolu yürüyüş, hafif eğim. Toparlanma günü.',
      '25 min brisk walk with a slight incline. Recovery day.',
    ),
    [Segment(durationSec: 1500, speed: 5.8, incline: 2)],
  );

  // Hafta başına koşu bloğu: (tekrar, koşu sn, koşu hızı, yürüyüş sn)
  const weeks = [
    (6, 60, 7.5, 120),
    (7, 90, 8.0, 90),
    (5, 180, 8.0, 90),
    (4, 300, 8.5, 120),
  ];
  for (var w = 0; w < 4; w++) {
    final (reps, runSec, run, walkSec) = weeks[w];
    final runMin = runSec >= 60
        ? '${runSec ~/ 60}${runSec % 60 == 30 ? '.5' : ''}'
        : '$runSec';
    WorkoutProgram intervals(int d) => _day(
      id,
      d,
      tx('$runMin dk koşu × $reps', '$runMin min run × $reps'),
      tx(
        '$runMin dk koşu (${run.toStringAsFixed(1)} km/s) / ${walkSec ~/ 60}${walkSec % 60 == 30 ? '.5' : ''} dk yürüyüş, $reps tur.',
        '$runMin min run (${run.toStringAsFixed(1)} km/h) / ${walkSec ~/ 60}${walkSec % 60 == 30 ? '.5' : ''} min walk, $reps rounds.',
      ),
      _rw(reps, runSec, run, walkSec, 5.5),
    );
    final base = w * 7; // 0'dan
    days[base + 0] = intervals(base + 1);
    days[base + 1] = intervals(base + 2);
    // base+2: dinlenme
    days[base + 3] = intervals(base + 4);
    days[base + 4] = intervals(base + 5);
    if (w < 3) {
      days[base + 5] = easyWalk(base + 6);
      // base+6: dinlenme
    }
  }
  // Son hafta: 26. gün rahat yürüyüş, 27 dinlenme, 28 final
  days[25] = easyWalk(26);
  days[27] = _day(
    id,
    28,
    tx('Final: 20 dk koşu', 'Finale: 20 min run'),
    tx(
      '20 dakika durmadan koşu. Tebrikler, planı bitirdiniz!',
      '20 minutes of running without a break. Congratulations, you made it!',
    ),
    [Segment(durationSec: 1200, speed: 8.0)],
  );
  return TrainingPlan(
    id: id,
    name: tx('28 Gün: Yürüyüşten Koşuya', '28 Days: Walk to Run'),
    description: tx(
      'Kısa koşu aralıklarıyla başlar, 4 haftada 20 dk kesintisiz koşuya çıkarır.',
      'Starts with short run intervals and takes you to a 20-minute non-stop run in 4 weeks.',
    ),
    days: days,
  );
}

/// Eğimli yürüyüş: süre ve eğim her hafta artar; haftada bir eğim intervalı.
TrainingPlan _inclineWalk() {
  const id = 'incline';
  final days = List<WorkoutProgram?>.filled(28, null);
  // Hafta: (dakika, eğim, hız)
  const weeks = [
    (20, 5.0, 5.0),
    (25, 7.0, 5.0),
    (30, 9.0, 5.2),
    (35, 11.0, 5.3),
  ];
  for (var w = 0; w < 4; w++) {
    final (min, inc, spd) = weeks[w];
    final base = w * 7;
    WorkoutProgram steady(int d) => _day(
      id,
      d,
      tx(
        '$min dk · %${inc.toStringAsFixed(0)} eğim',
        '$min min · ${inc.toStringAsFixed(0)}% incline',
      ),
      tx(
        '$min dk sabit eğimli yürüyüş: %${inc.toStringAsFixed(0)} eğim, ${spd.toStringAsFixed(1)} km/s.',
        '$min min steady incline walk: ${inc.toStringAsFixed(0)}% incline, ${spd.toStringAsFixed(1)} km/h.',
      ),
      [Segment(durationSec: min * 60, speed: spd, incline: inc)],
      warm: 4.5,
      cool: 4.0,
    );
    final reps = 4 + w;
    WorkoutProgram hills(int d) => _day(
      id,
      d,
      tx('Eğim intervalı × $reps', 'Incline intervals × $reps'),
      tx(
        '2 dk %${(inc + 3).toStringAsFixed(0)} eğim / 2 dk %2 eğim, $reps tur.',
        '2 min at ${(inc + 3).toStringAsFixed(0)}% / 2 min at 2%, $reps rounds.',
      ),
      [
        for (var i = 0; i < reps; i++) ...[
          Segment(
            durationSec: 120,
            speed: spd,
            incline: (inc + 3).clamp(0, 15),
          ),
          Segment(durationSec: 120, speed: spd + 0.5, incline: 2),
        ],
      ],
      warm: 4.5,
      cool: 4.0,
    );
    days[base + 0] = steady(base + 1);
    days[base + 1] = hills(base + 2);
    // base+2: dinlenme
    days[base + 3] = steady(base + 4);
    days[base + 4] = hills(base + 5);
    days[base + 5] = steady(base + 6);
    // base+6: dinlenme
  }
  return TrainingPlan(
    id: id,
    name: tx('28 Gün: Eğimli Yürüyüş', '28 Days: Incline Walk'),
    description: tx(
      'Koşmadan yağ yakımı: eğim ve süre her hafta biraz artar.',
      'Burn fat without running: incline and duration go up a little every week.',
    ),
    days: days,
  );
}

/// Getter: dil değişince adlar da değişir.
List<TrainingPlan> get builtInPlans => [_walkToRun(), _inclineWalk()];

TrainingPlan? planById(String id) {
  for (final p in builtInPlans) {
    if (p.id == id) return p;
  }
  return null;
}
