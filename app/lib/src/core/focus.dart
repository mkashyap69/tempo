import 'dart:convert';

import 'package:scoring/scoring.dart' as sc;
import 'package:store/store.dart' as st;

import 'block_service.dart' show loadBlock;
import 'coach_service.dart' show CoachService, dayOf, mondayOf;
import 'longevity_service.dart' show loadLabs;
import 'profile.dart';
import 'sleep_coach.dart' show endSleepPlan, startSleepPlan;
import 'today.dart' show loadToday;

/// Your focus for 90 days (0.15.0): which one, since when, and what
/// starting it changed, so ending it can put things back.
final class FocusPlan {
  const FocusPlan({
    required this.kind,
    required this.start,
    this.bedTarget,
    this.labKey,
    this.prevLiftDays,
    this.startedSleepPlan = false,
    this.extraDays = 0,
  });
  final sc.FocusKind kind;
  final DateTime start;

  /// Sleep focuses: the bedtime it keeps (minute of day).
  final int? bedTarget;
  final String? labKey;

  /// Strength: your lift days before the focus added some.
  final Set<int>? prevLiftDays;

  /// Whether starting it started the 21-day sleep plan.
  final bool startedSleepPlan;

  /// Days added at the review ("keep it 30 more days").
  final int extraDays;

  int get lengthDays => sc.focusDays + extraDays;

  Map<String, Object> toJson() => {
    'kind': kind.name,
    'start': st.dateKey(start),
    'bed': ?bedTarget,
    'lab': ?labKey,
    if (prevLiftDays != null) 'lifts': prevLiftDays!.toList(),
    'sleepPlan': startedSleepPlan,
    if (extraDays > 0) 'extra': extraDays,
  };

  static FocusPlan? fromJson(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final d = (j['start'] as String).split('-').map(int.parse).toList();
      return FocusPlan(
        kind: sc.FocusKind.values.byName(j['kind'] as String),
        start: DateTime(d[0], d[1], d[2]),
        bedTarget: j['bed'] as int?,
        labKey: j['lab'] as String?,
        prevLiftDays: (j['lifts'] as List?)?.cast<int>().toSet(),
        startedSleepPlan: j['sleepPlan'] == true,
        extraDays: (j['extra'] as int?) ?? 0,
      );
    } on Object {
      return null;
    }
  }
}

Future<FocusPlan?> loadFocusPlan(st.TempoDb db) async =>
    FocusPlan.fromJson(await db.setting(Keys.focus));

int _clock(DateTime t) => t.hour * 60 + t.minute;

List<st.DailyScore> _withSleep(List<st.DailyScore> s) => [
  for (final x in s)
    if (x.sleepStart != null && x.sleptHours != null && x.sleptHours! > 0) x,
];

double? _mean(Iterable<double?> xs) {
  final v = [for (final x in xs) ?x];
  return v.isEmpty ? null : v.reduce((a, b) => a + b) / v.length;
}

bool _isStrength(st.Workout w) => w.sport == sc.Sport.strength.name;

/// Minutes in zones 2–5 (moderate or harder).
double _moderate(st.Workout w) {
  try {
    final z = (jsonDecode(w.zones) as List).cast<num>();
    return [for (var i = 1; i < z.length; i++) z[i].toDouble()]
        .fold(0.0, (a, b) => a + b);
  } on Object {
    return 0;
  }
}

/// What Tempo knows for ranking, from the last 14 nights, 6 weeks of
/// workouts and your latest blood test.
Future<sc.FocusInputs> loadFocusInputs(
  st.TempoDb db, {
  DateTime? now,
  int? bedTarget,
}) async {
  final today = dayOf(now ?? DateTime.now());
  final nights = _withSleep(
    await db.scoresBetween(today.subtract(const Duration(days: 13)), today),
  );
  final beds = [for (final n in nights) _clock(st.fromTs(n.sleepStart!))];
  double? afterLate;
  final usual = sc.usualBedtime(beds);
  if (usual != null && nights.length >= 5) {
    final late = <double>[], onTime = <double>[];
    for (final n in nights) {
      final r = n.recovery;
      if (r == null) continue;
      final b = sc.nightClock(_clock(st.fromTs(n.sleepStart!)));
      (b - sc.nightClock(usual) > 45 ? late : onTime).add(r);
    }
    if (late.length >= 2 && onTime.length >= 2) {
      afterLate = _mean(late)! - _mean(onTime)!;
    }
  }
  final workouts = await db.workoutsBetween(
    today.subtract(const Duration(days: 42)),
    today.add(const Duration(days: 1)),
  );
  final recent = [
    for (final w in workouts)
      if (st.fromTs(w.start).isAfter(today.subtract(const Duration(days: 28))))
        w,
  ];
  final profile = await loadAppProfile(db) ?? const Profile();
  final labs = await loadLabs(db);
  return sc.FocusInputs(
    bedtimes: beds,
    recoveryAfterLate: afterLate,
    sleptHours: _mean([for (final n in nights) n.sleptHours]),
    needHours: _mean([for (final n in nights) n.needHours]),
    strengthSessions6w: workouts.isEmpty
        ? null
        : workouts.where(_isStrength).length,
    moderateMinutesWeek: workouts.isEmpty
        ? null
        : recent.map(_moderate).fold<double>(0, (a, b) => a + b) / 4,
    labsOut: labs.isEmpty
        ? const []
        : [
            for (final r in sc.readLabs(labs.first.labs, male: profile.male))
              if (r.bucket != sc.LabBucket.inRange) (r.key, r.name, r.note),
          ],
    goalIsStrength:
        (await loadBlock(db, now: now))?.goal == sc.BlockGoal.strength,
    bedTarget: bedTarget,
  );
}

/// The candidates for today, biggest first (three at most).
Future<List<sc.FocusCandidate>> focusCandidates(
  st.TempoDb db, {
  DateTime? now,
}) async {
  int? bed;
  try {
    bed = (await loadToday(db, at: now)).bedtimeMinute % 1440;
  } on Object {
    bed = null;
  }
  return sc.rankFocus(await loadFocusInputs(db, now: now, bedTarget: bed));
}

/// Starts [c]: stores it and makes the changes its actions promise.
Future<FocusPlan> startFocus(
  st.TempoDb db,
  sc.FocusCandidate c, {
  DateTime? now,
}) async {
  final today = dayOf(now ?? DateTime.now());
  final old = await loadFocusPlan(db);
  if (old != null) await endFocus(db, now: now);
  int? bed;
  var startedSleep = false;
  Set<int>? prevLifts;
  if (c.kind == sc.FocusKind.sleepTiming ||
      c.kind == sc.FocusKind.sleepLength) {
    final t = await loadToday(db, at: now);
    bed = t.bedtimeMinute % 1440;
    if (await db.setting(Keys.sleepPlan) == null) {
      await startSleepPlan(
        db,
        c.kind == sc.FocusKind.sleepTiming
            ? sc.SleepFocus.regularity
            : sc.SleepFocus.duration,
        wake: t.wakeMinute,
        bed: t.goalBedtimeMinute ?? t.bedtimeMinute,
        fromWake: t.usualWakeMinute,
        fromBed: t.usualBedMinute,
        now: now,
      );
      startedSleep = true;
    }
    if (await db.setting(Keys.bedtimeNudge) == 'off') {
      await db.putSetting(Keys.bedtimeNudge, '45');
    }
  }
  if (c.kind == sc.FocusKind.strength) {
    final p = await loadAppProfile(db) ?? const Profile();
    final lifts = focusLiftDays(p.days, p.liftDays, longDay: p.longDay);
    if (lifts.length != p.liftDays.length) {
      prevLifts = p.liftDays;
      await saveAppProfile(db, p.copyWith(liftDays: lifts));
      await _rebuildWeek(db, today);
    }
  }
  final plan = FocusPlan(
    kind: c.kind,
    start: today,
    bedTarget: bed,
    labKey: c.labKey,
    prevLiftDays: prevLifts,
    startedSleepPlan: startedSleep,
  );
  await db.putSetting(Keys.focus, jsonEncode(plan.toJson()));
  return plan;
}

/// Ends the focus and puts back what it changed (lift days, the sleep
/// plan it started). The bedtime nudge stays on.
Future<void> endFocus(st.TempoDb db, {DateTime? now}) async {
  final plan = await loadFocusPlan(db);
  await db.deleteSetting(Keys.focus);
  if (plan == null) return;
  if (plan.prevLiftDays != null) {
    final p = await loadAppProfile(db) ?? const Profile();
    await saveAppProfile(db, p.copyWith(liftDays: plan.prevLiftDays));
    await _rebuildWeek(db, dayOf(now ?? DateTime.now()));
  }
  if (plan.startedSleepPlan) await endSleepPlan(db);
}

Future<void> _rebuildWeek(st.TempoDb db, DateTime today) async {
  try {
    await CoachService(db).ensureWeek(mondayOf(today), rebuild: true);
  } on Object {
    // No plan yet (onboarding): nothing to rebuild.
  }
}

/// Two lift days a day apart among [days], yours first, never the long
/// day. Returns [mine] unchanged when it already has two.
Set<int> focusLiftDays(Set<int> days, Set<int> mine, {int? longDay}) =>
    sc.spreadDays(days, mine, 2, longDay: longDay);

/// One week of the focus, for the chart.
final class FocusWeek {
  const FocusWeek(this.label, this.value, this.recovery);
  final String label;
  final double? value, recovery;
}

/// What the focus card and screen show.
final class FocusView {
  const FocusView({
    required this.plan,
    required this.day,
    required this.done,
    required this.title,
    required this.actions,
    required this.measure,
    required this.weeks,
    required this.line,
    required this.sub,
    this.nights = const [],
    this.progress,
  });
  final FocusPlan plan;
  final int day;
  final bool done;
  final String title;
  final List<String> actions;
  final sc.FocusMeasure? measure;

  /// "Before" (the 14 days before it started), then each week since.
  final List<FocusWeek> weeks;

  /// Today's line ("Same bedtime: in bed by 23:00 tonight") and the one
  /// under it.
  final String line, sub;

  /// Sleep focuses: the last 7 nights, oldest first, in the window or
  /// not (null: no sleep recorded).
  final List<bool?> nights;

  /// Others: this week's share of the target, 0–1.
  final double? progress;
}

String _hm(int m) {
  final x = ((m % 1440) + 1440) % 1440;
  return '${(x ~/ 60).toString().padLeft(2, '0')}:${(x % 60).toString().padLeft(2, '0')}';
}

String _fmt(sc.FocusKind k, double v) => switch (k) {
  sc.FocusKind.sleepTiming =>
    v >= 60 ? '${v ~/ 60} h ${(v % 60).round()}' : '${v.round()} m',
  sc.FocusKind.sleepLength => '${v.toStringAsFixed(1)} h',
  _ => '${v.round()}',
};

/// A value of the measure as the chart labels it.
String focusValue(sc.FocusKind k, double v) => _fmt(k, v);

/// The measure over [from, to) and the average recovery there.
Future<(double?, double?)> _measure(
  st.TempoDb db,
  sc.FocusKind k,
  DateTime from,
  DateTime to,
) async {
  final last = to.subtract(const Duration(days: 1));
  final scores = await db.scoresBetween(from, last);
  final rec = _mean([for (final s in scores) s.recovery]);
  final weeks = to.difference(from).inDays / 7;
  switch (k) {
    case sc.FocusKind.sleepTiming:
      final s = sc.bedtimeSpread([
        for (final n in _withSleep(scores)) _clock(st.fromTs(n.sleepStart!)),
      ]);
      return (s?.toDouble(), rec);
    case sc.FocusKind.sleepLength:
      return (_mean([for (final n in _withSleep(scores)) n.sleptHours]), rec);
    case sc.FocusKind.strength:
      final w = await db.workoutsBetween(from, to);
      return (w.where(_isStrength).length / weeks, rec);
    case sc.FocusKind.aerobic:
      final w = await db.workoutsBetween(from, to);
      return (w.map(_moderate).fold<double>(0, (a, b) => a + b) / weeks, rec);
    case sc.FocusKind.blood:
      return (null, rec);
  }
}

/// The focus as the card and screen show it, or null with none.
Future<FocusView?> loadFocusView(st.TempoDb db, {DateTime? now}) async {
  final plan = await loadFocusPlan(db);
  if (plan == null) return null;
  final at = now ?? DateTime.now();
  final today = dayOf(at);
  final (:day, :done) = sc.focusDay(
    plan.start,
    today,
    extraDays: plan.extraDays,
  );
  final p = await loadAppProfile(db) ?? const Profile();

  final weeks = <FocusWeek>[];
  final before = await _measure(
    db,
    plan.kind,
    plan.start.subtract(const Duration(days: 14)),
    plan.start,
  );
  weeks.add(FocusWeek('Before', before.$1, before.$2));
  final shown = (day ~/ 7) + 1;
  final maxWeeks = (plan.lengthDays / 7).ceil();
  for (var w = (shown - 5).clamp(0, 99); w < shown && w < maxWeeks; w++) {
    final from = plan.start.add(Duration(days: 7 * w));
    final to = from.add(const Duration(days: 7));
    final m = await _measure(
      db,
      plan.kind,
      from,
      to.isAfter(today) ? today.add(const Duration(days: 1)) : to,
    );
    weeks.add(FocusWeek('Wk ${w + 1}', m.$1, m.$2));
  }

  final nights7 = await db.scoresBetween(
    today.subtract(const Duration(days: 6)),
    today,
  );
  final byDate = {for (final n in nights7) n.date: n};
  final need = _mean([for (final n in nights7) n.needHours]);
  final measure = sc.focusMeasure(plan.kind, needHours: need);
  String title, line, sub;
  List<String> actions;
  var nights = <bool?>[];
  double? progress;
  final bed = plan.bedTarget ?? 23 * 60;
  switch (plan.kind) {
    case sc.FocusKind.sleepTiming:
    case sc.FocusKind.sleepLength:
      for (var i = 6; i >= 0; i--) {
        final n = byDate[st.dateKey(today.subtract(Duration(days: i)))];
        if (n == null || n.sleepStart == null) {
          nights.add(null);
        } else if (plan.kind == sc.FocusKind.sleepTiming) {
          nights.add(sc.inBedtimeWindow(_clock(st.fromTs(n.sleepStart!)), bed));
        } else {
          nights.add(
            n.sleptHours != null &&
                n.needHours != null &&
                n.sleptHours! >= n.needHours! - .25,
          );
        }
      }
      final hits = nights.where((x) => x == true).length;
      final seen = nights.where((x) => x != null).length;
      if (plan.kind == sc.FocusKind.sleepTiming) {
        title = 'Go to bed at the same time';
        line = 'Same bedtime: in bed by ${_hm(bed)} tonight';
        sub = seen == 0
            ? 'Nights in the window show here.'
            : '$hits of the last $seen nights within 30 minutes of ${_hm(bed)}.';
        actions = [
          'A bedtime target: in bed by ${_hm(bed)}, ±30 min',
          if (plan.startedSleepPlan)
            'The 21-day sleep plan for a steady rhythm: one habit a week',
          'A wind-down nudge before bed, every night',
          'A count of nights in the window on Today',
        ];
      } else {
        title = 'Sleep longer';
        line = 'In bed by ${_hm(bed)} tonight';
        sub = seen == 0
            ? 'Nights that meet your need show here.'
            : '$hits of the last $seen nights met your need.';
        actions = [
          if (plan.startedSleepPlan) 'The 21-day sleep plan for more sleep: bedtime steps earlier, 15 minutes a week',
          'A wind-down nudge before bed, every night',
          'Your average hours against your need, week by week',
        ];
      }
    case sc.FocusKind.strength:
      final w = await db.workoutsBetween(
        mondayOf(today),
        today.add(const Duration(days: 1)),
      );
      final n = w.where(_isStrength).length;
      progress = (n / 2).clamp(0.0, 1.0);
      title = 'Add strength twice a week';
      line = 'Strength this week: $n of 2';
      sub = n >= 2
          ? 'Done for the week.'
          : 'Your plan has ${p.liftDays.length} lift days this week.';
      actions = [
        'Two strength days in your week, a day apart',
        'A count of strength sessions on Today',
        if (plan.prevLiftDays != null)
          'Back to your own lift days when the focus ends',
      ];
    case sc.FocusKind.aerobic:
      final w = await db.workoutsBetween(
        mondayOf(today),
        today.add(const Duration(days: 1)),
      );
      final m = w.map(_moderate).fold<double>(0, (a, b) => a + b);
      progress = (m / 150).clamp(0.0, 1.0);
      title = 'Move more, a little harder';
      line = '${m.round()} of 150 moderate minutes this week';
      sub = m >= 150
          ? 'Done for the week.'
          : 'Brisk walks count, and so do your sessions.';
      actions = [
        'A weekly count toward 150 moderate minutes on Today',
        'Brisk walks count, and so do your sessions',
        'Your minutes week by week against the 150',
      ];
    case sc.FocusKind.blood:
      final name = sc.labNames[plan.labKey]?.$1 ?? 'Your blood marker';
      title = '$name: worth a doctor’s view';
      line = 'Show your last results to a doctor';
      sub = 'Then retest; add the new results in Blood markers.';
      actions = [
        'A reminder to show your results to a doctor',
        'A retest date in your check-ups',
        'Nothing in your plan changes until a doctor says so',
      ];
  }

  return FocusView(
    plan: plan,
    day: day,
    done: done,
    title: title,
    actions: actions,
    measure: measure,
    weeks: weeks,
    line: line,
    sub: sub,
    nights: nights,
    progress: progress,
  );
}

/// Keeps the running focus [days] longer (the review's "not yet").
Future<void> extendFocus(st.TempoDb db, int days) async {
  final p = await loadFocusPlan(db);
  if (p == null) return;
  final next = FocusPlan(
    kind: p.kind,
    start: p.start,
    bedTarget: p.bedTarget,
    labKey: p.labKey,
    prevLiftDays: p.prevLiftDays,
    startedSleepPlan: p.startedSleepPlan,
    extraDays: p.extraDays + days,
  );
  await db.putSetting(Keys.focus, jsonEncode(next.toJson()));
}

/// The review at the end: the measure and recovery, before against the
/// last two weeks, and the verdict.
final class FocusReview {
  const FocusReview(
    this.before,
    this.after,
    this.recBefore,
    this.recAfter,
    this.verdict,
  );
  final double? before, after, recBefore, recAfter;
  final sc.FocusVerdict verdict;
}

FocusReview focusReview(FocusView v) {
  double? lastTwo(Iterable<double?> xs) {
    final l = [for (final x in xs.skip(1)) ?x];
    if (l.isEmpty) return null;
    final t = l.length >= 2 ? l.sublist(l.length - 2) : l;
    return t.reduce((a, b) => a + b) / t.length;
  }

  final m = v.measure;
  final before = v.weeks.first.value;
  final after = lastTwo(v.weeks.map((w) => w.value));
  return FocusReview(
    before,
    after,
    v.weeks.first.recovery,
    lastTwo(v.weeks.map((w) => w.recovery)),
    m == null
        ? sc.FocusVerdict.noData
        : sc.focusVerdict(
            before: before,
            after: after,
            target: m.target,
            lower: m.lower,
          ),
  );
}
